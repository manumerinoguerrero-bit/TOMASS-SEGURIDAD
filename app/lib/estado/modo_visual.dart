// ============================================================================
// Tomass Seguridad — Modo visual DÍA / NOCHE
// ============================================================================
// Tres opciones que elige el guardia:
//
//   Automático → de noche entre las 19:00 y las 07:00 (hora del teléfono)
//   Día        → siempre claro
//   Noche      → siempre oscuro
//
// La elección se guarda en la zona segura del teléfono y no toca ningún dato
// del servidor ni ninguna función del turno: solo decide qué colores se ven.
// ============================================================================

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum ModoVisual { automatico, dia, noche }

/// Hora a la que empieza la noche y a la que termina (hora local).
const int horaInicioNoche = 19;
const int horaFinNoche = 7;

/// ¿Es de noche según el reloj? Se usa solo en modo automático.
bool esHoraDeNoche(DateTime ahora) =>
    ahora.hour >= horaInicioNoche || ahora.hour < horaFinNoche;

/// ¿Hay que mostrar el modo noche con esta elección y esta hora?
bool verEnNoche(ModoVisual modo, DateTime ahora) => switch (modo) {
      ModoVisual.noche => true,
      ModoVisual.dia => false,
      ModoVisual.automatico => esHoraDeNoche(ahora),
    };

class ControladorModoVisual extends Notifier<ModoVisual> {
  static const _clave = 'modo_visual';
  static const _almacen = FlutterSecureStorage();

  @override
  ModoVisual build() {
    unawaited(_cargar());
    return ModoVisual.automatico;
  }

  Future<void> _cargar() async {
    try {
      final guardado = await _almacen.read(key: _clave);
      final modo = ModoVisual.values.where((m) => m.name == guardado);
      if (modo.isNotEmpty) state = modo.first;
    } catch (_) {
      // Si no se puede leer, se queda en automático.
    }
  }

  Future<void> elegir(ModoVisual modo) async {
    state = modo;
    try {
      await _almacen.write(key: _clave, value: modo.name);
    } catch (_) {
      // Si no se puede guardar, igual rige hasta que se cierre la app.
    }
  }
}

final modoVisualProvider =
    NotifierProvider<ControladorModoVisual, ModoVisual>(
        ControladorModoVisual.new);

/// La hora actual, refrescada cada minuto, para que el modo automático cambie
/// solo a las 19:00 y a las 07:00 sin que el guardia haga nada.
final ahoraProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(minutes: 1), (_) => DateTime.now());
});

/// Verdadero cuando ahora corresponde mostrar el modo noche.
final esNocheProvider = Provider<bool>((ref) {
  final modo = ref.watch(modoVisualProvider);
  final ahora = ref.watch(ahoraProvider).valueOrNull ?? DateTime.now();
  return verEnNoche(modo, ahora);
});
