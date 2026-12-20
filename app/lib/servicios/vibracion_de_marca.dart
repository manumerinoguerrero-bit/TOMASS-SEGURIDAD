import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

/// Vibración fuerte y clara cuando se marca un punto de la ronda.
///
/// Se usa el motor de vibración directo (no solo el "golpecito" del sistema,
/// que en muchos celulares es casi imperceptible o está apagado en Ajustes).
/// Dos pulsos cortos: distinto al de un acceso aprobado/rechazado.
Future<void> vibrarMarcaDePunto() async {
  try {
    if (await Vibration.hasVibrator()) {
      await Vibration.vibrate(pattern: [0, 250, 120, 250]);
      return;
    }
  } catch (_) {
    // cae al golpecito del sistema
  }
  try {
    await HapticFeedback.heavyImpact();
  } catch (_) {
    // No es crítico.
  }
}
