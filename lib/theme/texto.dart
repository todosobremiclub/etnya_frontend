import 'package:flutter/widgets.dart';

/// Agrandado general de las letras de la app (15% más que el tamaño del
/// sistema). Se aplica en main.dart, en el builder del MaterialApp.
const double kEscalaTexto = 1.15;

/// Para fechas y horas: mantienen su tamaño original, sin el agrandado
/// general (pero respetando la configuración de letra del celular).
TextScaler escalaFechas(BuildContext context) {
  final actual = MediaQuery.textScalerOf(context).scale(1.0);
  return TextScaler.linear(actual / kEscalaTexto);
}
