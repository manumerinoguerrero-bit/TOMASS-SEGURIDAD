import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

/// Vibración breve cuando se marca un punto de la ronda.
///
/// Se usa el motor de vibración directo (no solo el "golpecito" del sistema,
/// que en muchos celulares es casi imperceptible o está apagado en Ajustes).
/// Un solo pulso corto (150 ms): se siente sin molestar.
Future<void> vibrarMarcaDePunto() async {
  try {
    if (await Vibration.hasVibrator()) {
      await Vibration.vibrate(duration: 150);
      return;
    }
  } catch (_) {
    // cae al golpecito del sistema
  }
  try {
    await HapticFeedback.mediumImpact();
  } catch (_) {
    // No es crítico.
  }
}
