// lib/api/api.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class Api {
  static const _base = 'https://etnya.onrender.com';
  static const _kToken = 'jwt';
  static const _kSede = 'sede';
  static const _kSocia = 'socia_numero'; // número de la socia logueada
  static const _kLoginAt = 'login_at'; // momento del login (ms desde epoch)

  /// Duración máxima de la sesión en la app: pasado este tiempo desde el
  /// login, la socia tiene que volver a iniciar sesión.
  static const duracionSesion = Duration(hours: 24);

  static Map<String, String> _headers([String? t]) => {
        'Content-Type': 'application/json',
        if (t != null && t.isNotEmpty) 'Authorization': 'Bearer $t',
      };

  // ======== TOKEN ========
  static Future<void> _saveToken(String t) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kToken, t);
    await sp.setInt(_kLoginAt, DateTime.now().millisecondsSinceEpoch);
  }

  /// Devuelve el token guardado, o null si no hay sesión o si ya pasaron
  /// 24 hs desde el login (en ese caso además borra la sesión).
  static Future<String?> get token async {
    final sp = await SharedPreferences.getInstance();
    final t = sp.getString(_kToken);
    if (t == null || t.isEmpty) return null;

    final loginAt = sp.getInt(_kLoginAt);
    if (loginAt == null) {
      // Sesiones abiertas antes de esta versión: empiezan a contar desde
      // ahora (así no se desloguea a todas de golpe al actualizar).
      await sp.setInt(_kLoginAt, DateTime.now().millisecondsSinceEpoch);
      return t;
    }

    final inicio = DateTime.fromMillisecondsSinceEpoch(loginAt);
    if (DateTime.now().difference(inicio) >= duracionSesion) {
      await logout();
      return null;
    }
    return t;
  }

  /// Tiempo que le queda a la sesión actual (Duration.zero si no hay sesión
  /// o ya venció). Se usa para programar el deslogueo automático.
  static Future<Duration> tiempoRestanteSesion() async {
    final sp = await SharedPreferences.getInstance();
    final loginAt = sp.getInt(_kLoginAt);
    if (sp.getString(_kToken) == null || loginAt == null) return Duration.zero;
    final vence = DateTime.fromMillisecondsSinceEpoch(loginAt).add(duracionSesion);
    final resta = vence.difference(DateTime.now());
    return resta.isNegative ? Duration.zero : resta;
  }

  /// Se pone en true cuando el servidor rechaza el token (401): la sesión
  /// venció o la clave cambió. main.dart escucha esto y vuelve al login.
  static final ValueNotifier<bool> sesionExpirada = ValueNotifier(false);

  static Future<void> _revisar401(http.Response res) async {
    if (res.statusCode == 401) {
      await logout();
      sesionExpirada.value = true;
    }
  }

  /// Identifica a la socia logueada en este celular (sede + número), para
  /// guardar cosas locales por socia, como la foto de perfil.
  static Future<String> claveSocia() async {
    final sp = await SharedPreferences.getInstance();
    final sede = sp.getString(_kSede) ?? '';
    final numero = sp.getString(_kSocia) ?? '';
    final clave = '$sede-$numero'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return clave.isEmpty || clave == '-' ? 'sin_socia' : clave;
  }

  static Future<void> logout() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_kToken);
    await sp.remove(_kSede);
    await sp.remove(_kSocia);
    await sp.remove(_kLoginAt);
  }

  // ======== LOGIN ========
  static Future<void> login({
    required String numero,
    required String apellido,
  }) async {
    final res = await http.post(
      Uri.parse('$_base/auth/login'),
      headers: _headers(),
      body: jsonEncode({'numero': numero, 'apellido': apellido}),
    );
    if (res.statusCode == 200) {
      final j = jsonDecode(res.body);
      final token = j['token'] ?? '';
      if (token.isEmpty) throw Exception('Token vacío');
      await _saveToken(token);
      final spSocia = await SharedPreferences.getInstance();
      await spSocia.setString(_kSocia, numero.trim());

      // guardar la sede del socio si viene en la respuesta
      if (j['socio'] != null && j['socio']['sede'] != null) {
        final sede = j['socio']['sede'].toString().toLowerCase();
        final sp = await SharedPreferences.getInstance();
        await sp.setString(_kSede, sede);
        print('✅ Sede guardada en SharedPreferences: $sede');
      } else {
        print('⚠️ No se recibió sede en la respuesta del login.');
      }
      return;
    }
    throw Exception('Login inválido (${res.statusCode})');
  }

  // ======== PERFIL ========
  static Future<Map<String, dynamic>> getPerfil() async {
    final t = await token;
    final res = await http.get(
      Uri.parse('$_base/app/perfil'),
      headers: _headers(t),
    );
    await _revisar401(res);
    if (res.statusCode == 200) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    throw Exception('Error perfil (${res.statusCode})');
  }

  // ======== PAGOS PROPIOS + RECIBO PDF ========
  static Future<List<dynamic>> getPagosPropios() async {
    final t = await token;
    final res = await http.get(
      Uri.parse('$_base/app/pagos'),
      headers: _headers(t),
    );
    await _revisar401(res);
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body);
      return (data is List) ? data : <dynamic>[];
    }
    throw Exception('Error pagos (${res.statusCode})');
  }

  /// URL del comprobante en PDF de un pago propio. Lleva el token como
  /// query param porque se abre como link normal (url_launcher), no como
  /// un fetch con headers.
  static Future<String> reciboPdfUrl(int pagoId) async {
    final t = await token ?? '';
    return '$_base/app/pagos/$pagoId/recibo.pdf?token=${Uri.encodeQueryComponent(t)}';
  }

  // ======== CLASES (mensual) ========
  static Future<Map<String, dynamic>> getClases(String ym) async {
    final t = await token;
    final url = Uri.parse('$_base/app/clases?mes=$ym');
    final res = await http.get(url, headers: _headers(t));
    await _revisar401(res);
    if (res.statusCode == 200) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    throw Exception('Error clases (${res.statusCode})');
  }

  // ======== AVISAR NO ASISTENCIA (clase futura) ========
  static Future<void> avisarNoAsistencia(int claseId, {String? comentario}) async {
    final t = await token;
    final res = await http.post(
      Uri.parse('$_base/app/clases/$claseId/no-asistira'),
      headers: _headers(t),
      body: jsonEncode({
        if (comentario != null && comentario.isNotEmpty) 'comentario': comentario,
      }),
    );
    await _revisar401(res);
    if (res.statusCode != 200) {
      String msg = 'Error al avisar (${res.statusCode})';
      try {
        final j = jsonDecode(res.body);
        if (j is Map && j['error'] != null) msg = j['error'].toString();
      } catch (_) {}
      throw Exception(msg);
    }
  }

  // ======== TÉRMINOS Y CONDICIONES ========
  static Future<void> aceptarTerminos() async {
    final t = await token;
    final res = await http.post(
      Uri.parse('$_base/app/terminos/aceptar'),
      headers: _headers(t),
    );
    await _revisar401(res);
    if (res.statusCode != 200) {
      throw Exception('Error al aceptar términos (${res.statusCode})');
    }
  }

  // ======== MI RECORRIDO ========
  static Future<Map<String, dynamic>> getRecorrido() async {
    final t = await token;
    final res = await http.get(
      Uri.parse('$_base/app/recorrido'),
      headers: _headers(t),
    );
    await _revisar401(res);
    if (res.statusCode == 200) {
      return jsonDecode(res.body) as Map<String, dynamic>;
    }
    throw Exception('Error recorrido (${res.statusCode})');
  }

  // ======== TOKEN FCM (notificaciones push) ========
  static Future<void> saveFcmToken(String fcmToken) async {
    final t = await token;
    if (t == null || t.isEmpty) return; // sin sesión, no hay a quién asociarlo
    final res = await http.post(
      Uri.parse('$_base/app/fcm-token'),
      headers: _headers(t),
      body: jsonEncode({'token': fcmToken}),
    );
    await _revisar401(res);
    if (res.statusCode != 200) {
      print('⚠️ No se pudo guardar el token FCM (${res.statusCode})');
    }
  }

  /// Al cerrar sesión: el servidor deja de mandar avisos a este celular.
  /// Si falla (sin conexión), se sigue igual con el cierre de sesión.
  static Future<void> desvincularDispositivo() async {
    try {
      final t = await token;
      if (t == null || t.isEmpty) return;
      await http.delete(Uri.parse('$_base/app/fcm-token'), headers: _headers(t));
    } catch (_) {}
  }

  // ======== NOVEDADES (NOTICIAS) ========
  static Future<List<dynamic>> getNovedades() async {
    final sp = await SharedPreferences.getInstance();
    final sede = sp.getString(_kSede) ?? '';
    final uri = (sede.isEmpty)
        ? Uri.parse('$_base/noticias/para-app')
        : Uri.parse(
            '$_base/noticias/para-app?sede=${Uri.encodeQueryComponent(sede)}');
    print('📰 Cargando novedades para sede: ${sede.isEmpty ? "todas" : sede}');
    // Con el token de la socia el backend filtra por su sede real y le
    // muestra también las noticias de "falta de pago" si le corresponden.
    final t = await token;
    final res = await http.get(uri, headers: _headers(t));
    await _revisar401(res);
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body);
      return (data is List) ? data : <dynamic>[];
    }
    // fallback viejo
    if (res.statusCode == 404) {
      final fb = await http.get(Uri.parse('$_base/app/novedades'));
      if (fb.statusCode == 200) {
        final data = jsonDecode(fb.body);
        return (data is List) ? data : <dynamic>[];
      }
    }
    throw Exception('Error novedades (${res.statusCode})');
  }

  // ======== NOTIFICACIONES ========
  static Future<List<dynamic>> getNotificaciones() async {
    final t = await token;
    final res = await http.get(
      Uri.parse('$_base/app/notificaciones'),
      headers: _headers(t),
    );
    await _revisar401(res);
    if (res.statusCode == 200) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    throw Exception('Error notificaciones (${res.statusCode})');
  }

  // ======== FERIADOS ========
  static Future<List<dynamic>> getFeriados() async {
    final res = await http.get(Uri.parse('$_base/feriados'));
    if (res.statusCode == 200) {
      final data = jsonDecode(res.body);
      return (data is List) ? data : <dynamic>[];
    }
    throw Exception('Error feriados (${res.statusCode})');
  }
}