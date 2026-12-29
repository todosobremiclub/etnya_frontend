import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/texto.dart';
import '../api/api.dart';
import '../widgets/social_footer.dart';

// Paleta (los mismos colores que ya usa la app: violetas de Novedades /
// Notificaciones, verde agua del logo y fondo general).
const _kFondo = Color(0xFFF2F7F5);
const _kVioleta = Color(0xFF9D84D0);
const _kVioletaOscuro = Color(0xFF7A5AA4);
const _kLila = Color(0xFFE5D4F9);
const _kLilaSuave = Color(0xFFF3EDFC);
const _kVerdeAgua = Color(0xFF00A69B);
const _kVerdeAguaSuave = Color(0xFFD9EFEF);
const _kGrisAnillo = Color(0xFFE6E6E6);

const _meses = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];
const _mesesCortos = ['E', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];

/// Desde cuándo se cuenta el progreso: 1/1/2027, o la fecha de ingreso de
/// la socia si es posterior.
final DateTime _kInicioConteo = DateTime(2027, 1, 1);

/// Metas de clases tomadas (en total, desde el inicio del conteo).
const _kMetas = [10, 25, 50, 100, 150, 200, 300, 400, 500];

/// Un logro (insignia) de la socia.
class _Logro {
  final String titulo;
  final IconData icono;
  final bool conseguido;
  const _Logro(this.titulo, this.icono, this.conseguido);
}

/// "Mi progreso": clases del mes (anillo), asistencia del año, clases por
/// mes, racha de semanas, total con próxima meta, tiempo en Etnya y logros.
/// Las clases se cuentan desde el 1/1/2027 (o desde la fecha de ingreso si
/// es posterior).
class MiRecorridoPage extends StatefulWidget {
  const MiRecorridoPage({super.key});

  @override
  State<MiRecorridoPage> createState() => _MiRecorridoPageState();
}

class _MiRecorridoPageState extends State<MiRecorridoPage> {
  bool _loading = true;
  String? _error;

  DateTime? _ingreso;          // fecha de ingreso real (para "Tiempo en Etnya")
  DateTime _desde = _kInicioConteo; // desde cuándo se cuentan las clases
  int _anio = DateTime.now().year;  // año que se muestra en asistencia y gráfico

  // Mes actual
  int _clasesMes = 0;
  int _objetivoMes = 0;
  int _pendientesMes = 0;

  // Año
  int? _asistenciaPct;
  List<int> _clasesPorMes = List.filled(12, 0);

  // Totales y rachas
  int _total = 0;
  int _racha = 0;
  int _mejorRacha = 0;
  List<bool> _ultimasSemanas = const [];
  bool _mesPerfecto = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  static String _ym(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  static DateTime _lunes(DateTime d) {
    final dia = DateTime(d.year, d.month, d.day);
    return dia.subtract(Duration(days: dia.weekday - 1));
  }

  static DateTime? _fechaClase(Map<String, dynamic> c) {
    final iso = DateTime.tryParse((c['fecha_hora'] ?? '').toString());
    if (iso != null) return iso.toLocal();
    return DateTime.tryParse((c['fecha'] ?? '').toString());
  }

  Future<void> _cargar() async {
    try {
      final ahora = DateTime.now();
      final perfil = await Api.getPerfil().catchError((_) => <String, dynamic>{});
      _ingreso = DateTime.tryParse((perfil['inicio_clases'] ?? '').toString())?.toLocal();

      // Inicio del conteo: 1/1/2027 o la fecha de ingreso, la que sea posterior.
      var desde = _kInicioConteo;
      if (_ingreso != null) {
        final ing = DateTime(_ingreso!.year, _ingreso!.month, _ingreso!.day);
        if (ing.isAfter(desde)) desde = ing;
      }
      _desde = desde;
      _anio = ahora.isBefore(desde) ? desde.year : ahora.year;

      // Meses a consultar: desde el inicio del conteo hasta el mes actual
      // (máximo 36 meses), en paralelo.
      final meses = <DateTime>[];
      final ultimoMes = DateTime(ahora.year, ahora.month, 1);
      var m = DateTime(desde.year, desde.month, 1);
      final tope = DateTime(ultimoMes.year, ultimoMes.month - 35, 1);
      if (m.isBefore(tope)) m = tope;
      for (; !m.isAfter(ultimoMes); m = DateTime(m.year, m.month + 1, 1)) {
        meses.add(m);
      }

      final respuestas = await Future.wait(meses.map((mm) =>
          Api.getClases(_ym(mm)).catchError((_) => <String, dynamic>{})));

      int clasesMes = 0, objetivoMes = 0, pendientesMes = 0;
      int asistidasAnio = 0, marcadasAnio = 0, total = 0;
      final porMes = List<int>.filled(12, 0);
      final semanas = <DateTime>{};
      final faltasPorMes = <String, int>{};
      final asistPorMes = <String, int>{};

      for (var i = 0; i < meses.length; i++) {
        final mes = meses[i];
        final items = (respuestas[i]['items'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map));
        final esMesActual = mes.year == ahora.year && mes.month == ahora.month;
        final claveMes = _ym(mes);

        for (final c in items) {
          final estado = (c['estado'] ?? '').toString().toLowerCase();
          final tipo = (c['tipo'] ?? '').toString().toLowerCase();
          if (estado.contains('cancel') || estado.contains('feriado') || tipo == 'prueba') continue;

          final fecha = _fechaClase(c);
          if (fecha == null || fecha.isBefore(desde)) continue; // antes del inicio del conteo

          final asistio = estado == 'asistio';
          final falta = estado == 'con_aviso' || estado == 'sin_aviso' || estado == 'sobre_hora';

          if (esMesActual) {
            objetivoMes++;
            if (asistio) clasesMes++;
            if (!asistio && !fecha.isBefore(ahora)) pendientesMes++;
          }
          if (asistio) {
            total++;
            semanas.add(_lunes(fecha));
            asistPorMes[claveMes] = (asistPorMes[claveMes] ?? 0) + 1;
            if (fecha.year == _anio) porMes[fecha.month - 1]++;
          }
          if (falta) faltasPorMes[claveMes] = (faltasPorMes[claveMes] ?? 0) + 1;
          if (fecha.year == _anio && fecha.isBefore(ahora) && (asistio || falta)) {
            marcadasAnio++;
            if (asistio) asistidasAnio++;
          }
        }
      }

      // Racha actual: semanas seguidas con al menos una clase (si esta
      // semana todavía no vino, se cuenta desde la semana pasada).
      final semanaActual = _lunes(ahora);
      var cursor = semanas.contains(semanaActual)
          ? semanaActual
          : semanaActual.subtract(const Duration(days: 7));
      int racha = 0;
      while (semanas.contains(cursor)) {
        racha++;
        cursor = cursor.subtract(const Duration(days: 7));
      }

      // Mejor racha de todo el período
      final ordenadas = semanas.toList()..sort();
      int mejor = 0, actual = 0;
      DateTime? anterior;
      for (final s in ordenadas) {
        actual = (anterior != null && s.difference(anterior).inDays == 7) ? actual + 1 : 1;
        if (actual > mejor) mejor = actual;
        anterior = s;
      }

      // Mes perfecto: un mes ya terminado con 4 o más clases y ninguna falta.
      bool mesPerfecto = false;
      for (final mm in meses) {
        final terminado = DateTime(mm.year, mm.month + 1, 1).isBefore(ahora) ||
            DateTime(mm.year, mm.month + 1, 1).isAtSameMomentAs(DateTime(ahora.year, ahora.month, 1));
        final k = _ym(mm);
        if (terminado && (asistPorMes[k] ?? 0) >= 4 && (faltasPorMes[k] ?? 0) == 0) {
          mesPerfecto = true;
          break;
        }
      }

      final ultimas = List.generate(5, (i) {
        final s = semanaActual.subtract(Duration(days: 7 * (4 - i)));
        return semanas.contains(s);
      });

      if (!mounted) return;
      setState(() {
        _clasesMes = clasesMes;
        _objetivoMes = objetivoMes;
        _pendientesMes = pendientesMes;
        _asistenciaPct = marcadasAnio == 0 ? null : ((asistidasAnio * 100) / marcadasAnio).round();
        _clasesPorMes = porMes;
        _total = total;
        _racha = racha;
        _mejorRacha = mejor;
        _ultimasSemanas = ultimas;
        _mesPerfecto = mesPerfecto;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No pudimos cargar tu progreso. Probá de nuevo en un rato.';
        _loading = false;
      });
    }
  }

  // ───────────────────────── Cálculos para mostrar ─────────────────────────

  int get _proximaMeta => _kMetas.firstWhere((m) => m > _total, orElse: () => ((_total ~/ 100) + 1) * 100);

  String get _tiempoEnEtnya {
    final ing = _ingreso;
    if (ing == null) return '-';
    final hoy = DateTime.now();
    var meses = (hoy.year - ing.year) * 12 + (hoy.month - ing.month);
    if (hoy.day < ing.day) meses--;
    if (meses < 1) return 'Recién empezás';
    final anios = meses ~/ 12;
    final resto = meses % 12;
    final a = anios == 0 ? '' : (anios == 1 ? '1 año' : '$anios años');
    final m = resto == 0 ? '' : (resto == 1 ? '1 mes' : '$resto meses');
    return [a, m].where((x) => x.isNotEmpty).join(' y ');
  }

  List<_Logro> get _logros => [
        _Logro('Primera clase', Icons.flag_rounded, _total >= 1),
        _Logro('10 clases', Icons.looks_one_rounded, _total >= 10),
        _Logro('25 clases', Icons.star_rounded, _total >= 25),
        _Logro('50 clases', Icons.workspace_premium_rounded, _total >= 50),
        _Logro('100 clases', Icons.emoji_events_rounded, _total >= 100),
        _Logro('Mes perfecto', Icons.verified_rounded, _mesPerfecto),
        _Logro('4 semanas seguidas', Icons.local_fire_department_rounded, _mejorRacha >= 4),
        _Logro('12 semanas seguidas', Icons.whatshot_rounded, _mejorRacha >= 12),
      ];

  bool get _antesDelInicio => DateTime.now().isBefore(_desde);

  // ───────────────────────── Pantalla ─────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kFondo,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 8),
            _header(context),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontFamily: 'Georgia', color: Colors.black54),
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _cargar,
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                            children: [
                              if (_antesDelInicio) ...[
                                _avisoInicio(context),
                                const SizedBox(height: 12),
                              ],
                              _cardMes(context),
                              const SizedBox(height: 12),
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: _cardAsistencia()),
                                    const SizedBox(width: 10),
                                    Expanded(child: _cardRecord(context)),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              _cardGrafico(context),
                              const SizedBox(height: 12),
                              _cardRacha(),
                              const SizedBox(height: 12),
                              _cardLogros(),
                            ],
                          ),
                        ),
            ),
            const SocialFooter(),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
        Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(color: _kLila, shape: BoxShape.circle),
          child: const Icon(Icons.bar_chart_rounded, color: _kVioletaOscuro, size: 22),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'Mi progreso',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, fontFamily: 'Georgia'),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.asset('assets/logo.jpeg', width: 40, height: 40, fit: BoxFit.cover),
        ),
        const SizedBox(width: 12),
      ],
    );
  }

  Widget _avisoInicio(BuildContext context) {
    final d = _desde;
    return _Card(
      color: _kVerdeAguaSuave,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Icons.event_available_rounded, color: _kVerdeAgua),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Tu progreso empieza a contarse el ${d.day} de ${_meses[d.month - 1].toLowerCase()} de ${d.year}. ¡Te esperamos!',
              style: const TextStyle(fontFamily: 'Georgia', fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────── Clases del mes (anillo) + próxima meta ───────────────
  Widget _cardMes(BuildContext context) {
    final progreso = _objetivoMes == 0 ? 0.0 : (_clasesMes / _objetivoMes).clamp(0.0, 1.0);
    final mes = _meses[DateTime.now().month - 1].toLowerCase();
    final perdidas = _objetivoMes - _clasesMes - _pendientesMes;
    final faltanMeta = _proximaMeta - _total;

    String titulo;
    String detalle;
    if (_objetivoMes == 0) {
      titulo = '¡Te esperamos!';
      detalle = 'Todavía no tenés clases programadas en $mes.';
    } else if (_pendientesMes == 0 && perdidas <= 0) {
      titulo = '¡Mes completo!';
      detalle = 'Viniste a todas tus clases de $mes.';
    } else if (perdidas <= 0) {
      titulo = '¡Vas muy bien!';
      detalle = _pendientesMes == 1
          ? 'No faltaste a ninguna. Te queda 1 clase este mes.'
          : 'No faltaste a ninguna. Te quedan $_pendientesMes clases este mes.';
    } else {
      titulo = '¡Seguí sumando!';
      detalle = _pendientesMes == 1 ? 'Te queda 1 clase este mes.' : 'Te quedan $_pendientesMes clases este mes.';
    }

    return _Card(
      color: _kLilaSuave,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            height: 120,
            child: CustomPaint(
              painter: _AnilloPainter(progreso: progreso, color: _kVioleta, fondo: _kGrisAnillo, grosor: 9),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$_clasesMes',
                        style: const TextStyle(fontFamily: 'Georgia', fontWeight: FontWeight.w800, fontSize: 34, height: 1)),
                    Text('de $_objetivoMes clases',
                        style: const TextStyle(fontFamily: 'Georgia', fontWeight: FontWeight.w600, fontSize: 12)),
                    const SizedBox(height: 2),
                    Text('en $mes',
                        textScaler: escalaFechas(context),
                        style: const TextStyle(fontFamily: 'Georgia', fontSize: 10, color: Colors.black54)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo,
                    style: const TextStyle(
                        fontFamily: 'Georgia', fontWeight: FontWeight.w700, fontSize: 17, color: _kVioletaOscuro)),
                const SizedBox(height: 4),
                Text(detalle, style: const TextStyle(fontFamily: 'Georgia', fontSize: 13, color: Colors.black87)),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: _kLila.withOpacity(0.7), borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      const Icon(Icons.trending_up, color: _kVioletaOscuro, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('PRÓXIMA META',
                                style: TextStyle(
                                    fontFamily: 'Georgia', fontSize: 9, fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5, color: _kVioletaOscuro)),
                            Text('$_proximaMeta clases',
                                style: const TextStyle(
                                    fontFamily: 'Georgia', fontSize: 16, fontWeight: FontWeight.w700, color: _kVioletaOscuro)),
                            Text(faltanMeta == 1 ? 'Te falta 1 clase' : 'Te faltan $faltanMeta clases',
                                style: const TextStyle(fontFamily: 'Georgia', fontSize: 11, color: _kVioletaOscuro)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────── Asistencia del año ───────────────
  Widget _cardAsistencia() {
    final pct = _asistenciaPct;
    String titulo;
    String detalle;
    if (pct == null) {
      titulo = '¡Arrancamos!';
      detalle = 'Tu asistencia aparece después de tus primeras clases.';
    } else if (pct >= 80) {
      titulo = '¡Excelente!';
      detalle = 'Sos muy constante.\nSeguí así 💪';
    } else if (pct >= 50) {
      titulo = '¡Muy bien!';
      detalle = 'Cada clase suma.\nSeguí así 💪';
    } else {
      titulo = '¡Vamos!';
      detalle = 'Retomá tu ritmo,\nte esperamos 💜';
    }

    return _Card(
      color: _kVerdeAguaSuave,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Etiqueta('ASISTENCIA'),
          Text('Año $_anio',
              textScaler: escalaFechas(context),
              style: const TextStyle(fontFamily: 'Georgia', fontSize: 10, color: Colors.black54)),
          const SizedBox(height: 10),
          Center(
            child: SizedBox(
              width: 104,
              height: 104,
              child: CustomPaint(
                painter: _AnilloPainter(progreso: (pct ?? 0) / 100, color: _kVerdeAgua, fondo: _kGrisAnillo, grosor: 7),
                child: Center(
                  child: Text(pct == null ? '-' : '$pct%',
                      style: const TextStyle(fontFamily: 'Georgia', fontWeight: FontWeight.w800, fontSize: 24)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(titulo,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Georgia', fontWeight: FontWeight.w700, fontSize: 14, color: _kVerdeAgua)),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(detalle,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Georgia', fontSize: 12, color: Colors.black87)),
          ),
        ],
      ),
    );
  }

  // ─────────────── Récord: tiempo en Etnya, total, rachas ───────────────
  Widget _cardRecord(BuildContext context) {
    return _Card(
      color: _kLilaSuave,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Etiqueta('TU RÉCORD'),
          const SizedBox(height: 10),
          _FilaRecord(icon: Icons.favorite_rounded, titulo: 'Tiempo en Etnya', valor: _tiempoEnEtnya),
          _FilaRecord(icon: Icons.fitness_center_rounded, titulo: 'Clases tomadas', valor: '$_total'),
          _FilaRecord(
            icon: Icons.local_fire_department,
            iconColor: Colors.deepOrange,
            titulo: 'Semanas seguidas',
            valor: _racha == 1 ? '1 semana' : '$_racha semanas',
          ),
          _FilaRecord(
            icon: Icons.emoji_events_outlined,
            titulo: 'Mejor racha',
            valor: _mejorRacha == 1 ? '1 semana' : '$_mejorRacha semanas',
          ),
        ],
      ),
    );
  }

  // ─────────────── Gráfico: clases por mes ───────────────
  Widget _cardGrafico(BuildContext context) {
    final hoy = DateTime.now();
    final maximo = math.max(4, _clasesPorMes.reduce(math.max));
    return _Card(
      color: _kLilaSuave,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _Etiqueta('CLASES POR MES', color: _kVioletaOscuro),
              const Spacer(),
              Text('$_anio',
                  textScaler: escalaFechas(context),
                  style: const TextStyle(fontFamily: 'Georgia', fontSize: 11, color: Colors.black54)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 130,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(12, (i) {
                final valor = _clasesPorMes[i];
                final futuro = _anio > hoy.year || (_anio == hoy.year && i > hoy.month - 1);
                final alto = futuro ? 0.0 : 90.0 * valor / maximo;
                return Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (!futuro && valor > 0)
                        Text('$valor',
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _kVioletaOscuro)),
                      const SizedBox(height: 2),
                      Container(
                        height: math.max(alto, futuro ? 0 : 3),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: (i == hoy.month - 1 && _anio == hoy.year) ? _kVerdeAgua : _kVioleta,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(_mesesCortos[i],
                          textScaler: escalaFechas(context),
                          style: TextStyle(fontSize: 10, color: futuro ? Colors.black26 : Colors.black54)),
                    ],
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────── Racha: últimas 5 semanas ───────────────
  Widget _cardRacha() {
    return _Card(
      color: _kLilaSuave,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: const Icon(Icons.local_fire_department, color: Colors.deepOrange),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Etiqueta('TU RACHA', color: _kVioletaOscuro),
                const SizedBox(height: 2),
                Text(_racha == 1 ? '1 semana seguida' : '$_racha semanas seguidas',
                    style: const TextStyle(fontFamily: 'Georgia', fontWeight: FontWeight.w700, fontSize: 17)),
                const Text('✓ = viniste al menos a 1 clase esa semana',
                    style: TextStyle(fontFamily: 'Georgia', fontSize: 10, color: Colors.black54)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: _ultimasSemanas
                    .map((ok) => Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(color: ok ? _kVioleta : _kGrisAnillo, shape: BoxShape.circle),
                            child: const Icon(Icons.check, size: 14, color: Colors.white),
                          ),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 6),
              const Text('antes  →  esta semana',
                  style: TextStyle(fontFamily: 'Georgia', fontSize: 10, color: Colors.black54)),
            ],
          ),
        ],
      ),
    );
  }

  // ─────────────── Logros (insignias) ───────────────
  Widget _cardLogros() {
    final logros = _logros;
    final conseguidos = logros.where((l) => l.conseguido).length;
    return _Card(
      color: _kLilaSuave,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _Etiqueta('TUS LOGROS', color: _kVioletaOscuro),
              const Spacer(),
              Text('$conseguidos de ${logros.length}',
                  style: const TextStyle(fontFamily: 'Georgia', fontSize: 11, color: Colors.black54)),
            ],
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 6,
            childAspectRatio: 0.78,
            children: logros.map((l) {
              return Column(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: l.conseguido ? _kVioleta : _kGrisAnillo,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(l.icono, color: l.conseguido ? Colors.white : Colors.black26, size: 24),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l.titulo,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Georgia',
                      fontSize: 10,
                      fontWeight: l.conseguido ? FontWeight.w700 : FontWeight.w400,
                      color: l.conseguido ? _kVioletaOscuro : Colors.black45,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Widgets auxiliares ─────────────────────────

class _Card extends StatelessWidget {
  final Color color;
  final EdgeInsets padding;
  final Widget child;

  const _Card({
    required this.color,
    required this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _Etiqueta extends StatelessWidget {
  final String text;
  final Color color;
  const _Etiqueta(this.text, {this.color = Colors.black87});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: 'Georgia',
        fontWeight: FontWeight.w700,
        fontSize: 11,
        letterSpacing: 0.6,
        color: color,
      ),
    );
  }
}

class _FilaRecord extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String titulo;
  final String valor;
  final bool esFecha;

  const _FilaRecord({
    required this.icon,
    required this.titulo,
    required this.valor,
    this.esFecha = false,
    this.iconColor = _kVioletaOscuro,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _kLila.withOpacity(0.8),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: const TextStyle(
                    fontFamily: 'Georgia',
                    fontSize: 10,
                    color: Colors.black54,
                  ),
                ),
                Text(
                  valor,
                  textScaler: esFecha ? escalaFechas(context) : null,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Georgia',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Anillo de progreso con puntas redondeadas (como en el diseño).
class _AnilloPainter extends CustomPainter {
  final double progreso; // 0..1
  final Color color;
  final Color fondo;
  final double grosor;

  _AnilloPainter({
    required this.progreso,
    required this.color,
    required this.fondo,
    required this.grosor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centro = size.center(Offset.zero);
    final radio = (math.min(size.width, size.height) - grosor) / 2;
    final rect = Rect.fromCircle(center: centro, radius: radio);

    final pFondo = Paint()
      ..color = fondo
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor;
    canvas.drawCircle(centro, radio, pFondo);

    if (progreso <= 0) return;
    final pArco = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = grosor;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * progreso, false, pArco);
  }

  @override
  bool shouldRepaint(covariant _AnilloPainter old) =>
      old.progreso != progreso || old.color != color;
}
