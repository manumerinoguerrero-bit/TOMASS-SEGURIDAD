// ============================================================================
// Tomass Seguridad — Servicio del chat por instalación
// ============================================================================
// Habla con las funciones chat_leer / chat_enviar de la base (migración 52).
// El aviso en vivo se hace escuchando la tabla chat_mensajes: cuando llega un
// mensaje nuevo se vuelve a pedir la lista, así lo que se ve siempre es lo que
// el servidor entregó (con el nombre del autor ya resuelto).
// ============================================================================

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/entorno.dart';
import '../nucleo/errores.dart';

class MensajeChat {
  const MensajeChat({
    required this.id,
    required this.autorId,
    required this.autorNombre,
    required this.autorRol,
    required this.tipo,
    required this.creadoEn,
    this.texto,
    this.audioRuta,
    this.audioSeg,
    this.fotoRuta,
  });

  final String id;
  final String autorId;
  final String autorNombre;
  final String autorRol;
  final String tipo; // 'texto' | 'audio' | 'foto'
  final DateTime creadoEn;
  final String? texto;
  final String? audioRuta;
  final int? audioSeg;
  final String? fotoRuta;

  factory MensajeChat.desdeMapa(Map<String, dynamic> m) => MensajeChat(
        id: m['id'] as String,
        autorId: m['autor_id'] as String,
        autorNombre: (m['autor_nombre'] as String?) ?? '',
        autorRol: (m['autor_rol'] as String?) ?? '',
        tipo: (m['tipo'] as String?) ?? 'texto',
        creadoEn: DateTime.parse(m['creado_en'] as String),
        texto: m['texto'] as String?,
        audioRuta: m['audio_ruta'] as String?,
        audioSeg: m['audio_seg'] as int?,
        fotoRuta: m['foto_ruta'] as String?,
      );
}

class ServicioChat {
  ServicioChat(this._supabase);

  final SupabaseClient _supabase;

  /// Los últimos mensajes de la sala, del más viejo al más nuevo.
  Future<List<MensajeChat>> leer(String condominioId, {int limite = 80}) async {
    try {
      final filas = await _supabase.rpc('chat_leer', params: {
        'p_condominio_id': condominioId,
        'p_limite': limite,
      }).timeout(Entorno.esperaMaxima);
      final lista = (filas as List)
          .map((f) => MensajeChat.desdeMapa(Map<String, dynamic>.from(f)))
          .toList();
      return lista.reversed.toList();
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  Future<void> enviarTexto(String condominioId, String texto) async {
    try {
      await _supabase.rpc('chat_enviar', params: {
        'p_condominio_id': condominioId,
        'p_texto': texto,
      }).timeout(Entorno.esperaMaxima);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  Future<void> borrar(String mensajeId) async {
    try {
      await _supabase
          .rpc('chat_borrar', params: {'p_mensaje_id': mensajeId})
          .timeout(Entorno.esperaMaxima);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  /// La sala como un flujo: se vuelve a pedir cada vez que llega o se borra un
  /// mensaje, y cada 20 segundos como red de seguridad si se cae la conexión
  /// en vivo.
  Stream<List<MensajeChat>> sala(String condominioId) {
    final control = StreamController<List<MensajeChat>>();
    RealtimeChannel? canal;
    Timer? respaldo;

    Future<void> refrescar() async {
      try {
        final lista = await leer(condominioId);
        if (!control.isClosed) control.add(lista);
      } catch (falla) {
        if (!control.isClosed) control.addError(falla);
      }
    }

    control.onListen = () {
      refrescar();
      canal = _supabase
          .channel('chat_$condominioId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'chat_mensajes',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'condominio_id',
              value: condominioId,
            ),
            callback: (_) => refrescar(),
          )
          .subscribe();
      respaldo = Timer.periodic(const Duration(seconds: 20), (_) => refrescar());
    };

    control.onCancel = () async {
      respaldo?.cancel();
      if (canal != null) await _supabase.removeChannel(canal!);
      await control.close();
    };

    return control.stream;
  }
}
