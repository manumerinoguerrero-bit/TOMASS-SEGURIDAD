// ============================================================================
// Tomass Seguridad — Servicio del chat por instalación
// ============================================================================
// Habla con las funciones chat_leer / chat_enviar de la base (migración 52).
// El aviso en vivo se hace escuchando la tabla chat_mensajes: cuando llega un
// mensaje nuevo se vuelve a pedir la lista, así lo que se ve siempre es lo que
// el servidor entregó (con el nombre del autor ya resuelto).
// ============================================================================

import 'dart:async';
import 'dart:io';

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
    this.reacciones = const {},
    this.misReacciones = const {},
  });

  /// emoji -> cuántas personas reaccionaron
  final Map<String, int> reacciones;

  /// los emojis con los que reaccioné yo
  final Set<String> misReacciones;

  MensajeChat conReacciones(Map<String, int> r, Set<String> mias) => MensajeChat(
        id: id,
        autorId: autorId,
        autorNombre: autorNombre,
        autorRol: autorRol,
        tipo: tipo,
        creadoEn: creadoEn,
        texto: texto,
        audioRuta: audioRuta,
        audioSeg: audioSeg,
        fotoRuta: fotoRuta,
        reacciones: r,
        misReacciones: mias,
      );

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
      final ordenada = lista.reversed.toList();

      // Las reacciones se piden aparte: si todavía no existen en la base, el
      // chat sigue funcionando igual, solo sin reacciones.
      try {
        final rs = await _supabase
            .rpc('chat_reacciones_de', params: {'p_condominio_id': condominioId})
            .timeout(Entorno.esperaMaxima);
        final yo = _supabase.auth.currentUser?.id;
        final cuentas = <String, Map<String, int>>{};
        final mias = <String, Set<String>>{};
        for (final f in (rs as List)) {
          final m = f['mensaje_id'] as String;
          final e = f['emoji'] as String;
          cuentas.putIfAbsent(m, () => {})[e] = (cuentas[m]?[e] ?? 0) + 1;
          if (f['usuario_id'] == yo) mias.putIfAbsent(m, () => {}).add(e);
        }
        return [
          for (final m in ordenada)
            cuentas.containsKey(m.id)
                ? m.conReacciones(cuentas[m.id]!, mias[m.id] ?? {})
                : m
        ];
      } catch (_) {
        return ordenada;
      }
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

  /// Sube una foto o un audio al cajón "chat" y lo registra como mensaje.
  Future<void> enviarArchivo({
    required String condominioId,
    required File archivo,
    required String tipo, // 'foto' | 'audio'
    int? segundos,
  }) async {
    final usuario = _supabase.auth.currentUser;
    if (usuario == null) {
      throw const ErrorAmigable('Se cerró tu sesión.',
          hayQueIniciarSesion: true, sePuedeReintentar: false);
    }
    final extension = archivo.path.split('.').last.toLowerCase();
    final ruta = '$condominioId/${usuario.id}/'
        '${DateTime.now().millisecondsSinceEpoch}.$extension';
    try {
      await _supabase.storage.from('chat').upload(
            ruta,
            archivo,
            fileOptions: FileOptions(
              upsert: false,
              contentType: tipo == 'audio'
                  ? 'audio/mp4'
                  : (extension == 'png' ? 'image/png' : 'image/jpeg'),
            ),
          );
      await _supabase.rpc('chat_enviar_adjunto', params: {
        'p_condominio_id': condominioId,
        'p_tipo': tipo,
        'p_ruta': ruta,
        'p_seg': segundos,
      }).timeout(Entorno.esperaMaxima);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  /// Enlace temporal (1 hora) para ver una foto o escuchar un audio.
  Future<String?> enlace(String? ruta) async {
    if (ruta == null || ruta.isEmpty) return null;
    try {
      return await _supabase.storage.from('chat').createSignedUrl(ruta, 3600);
    } catch (_) {
      return null;
    }
  }

  Future<void> reaccionar(String mensajeId, String emoji) async {
    try {
      await _supabase.rpc('chat_reaccionar',
          params: {'p_mensaje_id': mensajeId, 'p_emoji': emoji}).timeout(
          Entorno.esperaMaxima);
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
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'chat_reacciones',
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
