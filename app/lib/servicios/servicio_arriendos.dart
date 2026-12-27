// ============================================================================
// Tomass Seguridad — Servicio de arriendos de espacios comunes
// ============================================================================
// Habla con la base de datos para el flujo del guardia:
//
//   1. Ver los espacios y qué pasa hoy en cada uno.
//   2. ENTREGAR el espacio: fotos del lugar (opcionales), garantía en efectivo
//      (solo la foto del dinero, SIN firma) y llaves  →  RPC arriendo_entregar_v2.
//   3. RECIBIRLO: fotos de salida, descuento por daños, garantía devuelta (con
//      foto del dinero) y la ÚNICA firma, la del residente en conformidad con
//      la devolución de su dinero  →  RPC arriendo_devolver_v2.
//
// Al guardia no se le entrega ningún PDF: todo queda guardado en el sistema y
// el administrador saca el comprobante desde su app o la web.
//
// El guardia NO crea reservas: las crea la administración en el panel web.
//
// SIN CONEXIÓN: este flujo NO funciona sin internet. Entregar o recibir un
// espacio sube fotos, una firma y mueve dinero; si quedara "encolado" el
// guardia y el residente se irían creyendo que quedó registrado cuando no lo
// está. Con mala señal se muestra el error y se puede reintentar sin perder
// lo ya sacado (la pantalla conserva las fotos y la firma).
//
// Archivo nuevo y aditivo. Las fotos y firmas van al cajón privado `arriendos`
// que crea la migración 58 (ruta <instalación>/<arriendo>/<archivo>); no se
// toca ServicioFotos ni sus cajones.
// ============================================================================

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/entorno.dart';
import '../estado/proveedores.dart';
import '../modelos/arriendo.dart';
import '../modelos/residente_buscable.dart';
import '../nucleo/errores.dart';

class ServicioArriendos {
  ServicioArriendos(this._supabase);

  final SupabaseClient _supabase;

  /// Cajón privado creado por la migración 58.
  static const cajon = 'arriendos';

  Future<String?> _condominioActivo() async {
    final id =
        await _supabase.rpc('mi_condominio').timeout(Entorno.esperaMaxima);
    return id as String?;
  }

  // --------------------------------------------------------------------------
  // Lista de espacios con su estado de hoy
  // --------------------------------------------------------------------------
  Future<List<EspacioConEstado>> espaciosConEstado({int diasAdelante = 14}) async {
    try {
      final condominioId = await _condominioActivo();
      if (condominioId == null) return const [];

      final filasEspacios = await _supabase
          .from('espacios_comunes')
          .select()
          .eq('instalacion_id', condominioId)
          .eq('activo', true)
          .order('nombre')
          .timeout(Entorno.esperaMaxima);
      final espacios = (filasEspacios as List)
          .map((f) => EspacioComun.desdeMapa(Map<String, dynamic>.from(f)))
          .toList();

      // Entregados (sin importar la fecha: siguen ocupando el espacio) y los
      // registros sin entregar de hoy hasta dentro de [diasAdelante] días.
      final ahora = DateTime.now();
      final inicioDeHoy = DateTime(ahora.year, ahora.month, ahora.day);
      final finDeHoy = DateTime(ahora.year, ahora.month, ahora.day + 1);
      final limite = DateTime(ahora.year, ahora.month, ahora.day + diasAdelante + 1);
      final filasArriendos = await _supabase
          .from('arriendos')
          .select()
          .eq('instalacion_id', condominioId)
          .or('estado.eq.entregado,and(estado.eq.reservado,'
              'termino.gte.${inicioDeHoy.toUtc().toIso8601String()},'
              'inicio.lt.${limite.toUtc().toIso8601String()})')
          .order('inicio')
          .limit(300)
          .timeout(Entorno.esperaMaxima);
      final arriendos = (filasArriendos as List)
          .map((f) => Arriendo.desdeMapa(Map<String, dynamic>.from(f)))
          .toList();

      return [
        for (final e in espacios)
          EspacioConEstado(
            espacio: e,
            enUso: _primero(arriendos.where(
                (a) => a.espacioId == e.id && a.estado == EstadoArriendo.entregado)),
            reservaDeHoy: _primero(arriendos.where((a) =>
                a.espacioId == e.id &&
                a.estado == EstadoArriendo.reservado &&
                a.inicio.isBefore(finDeHoy) &&
                a.termino.isAfter(ahora.subtract(const Duration(hours: 12))))),
            proximos: arriendos
                .where((a) =>
                    a.espacioId == e.id && a.estado == EstadoArriendo.reservado)
                .toList(),
          ),
      ];
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  Arriendo? _primero(Iterable<Arriendo> lista) =>
      lista.isEmpty ? null : lista.first;

  Future<Arriendo> arriendo(String id) async {
    try {
      final fila = await _supabase
          .from('arriendos')
          .select()
          .eq('id', id)
          .single()
          .timeout(Entorno.esperaMaxima);
      return Arriendo.desdeMapa(Map<String, dynamic>.from(fila));
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  Future<List<ArriendoFoto>> fotosDelArriendo(String arriendoId) async {
    try {
      final filas = await _supabase
          .from('arriendo_fotos')
          .select()
          .eq('arriendo_id', arriendoId)
          .order('momento')
          .timeout(Entorno.esperaMaxima);
      return (filas as List)
          .map((f) => ArriendoFoto.desdeMapa(Map<String, dynamic>.from(f)))
          .toList();
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  // --------------------------------------------------------------------------
  // Subidas al cajón privado "arriendos" (migración 58)
  // --------------------------------------------------------------------------
  // La ruta TIENE que ser  <instalación>/<arriendo>/<archivo>: la base de datos
  // rechaza cualquier otra (arriendo_ruta_valida). Por eso no se usa
  // ServicioFotos.subir, que arma rutas con <condominio>/<usuario>/…
  Future<String> subirArchivo({
    required File archivo,
    required String instalacionId,
    required String arriendoId,
    required String etiqueta,
  }) async {
    final extension = archivo.path.split('.').last.toLowerCase();
    final marca = DateTime.now().millisecondsSinceEpoch;
    final ruta = '$instalacionId/$arriendoId/$etiqueta-$marca.$extension';
    try {
      await _supabase.storage
          .from(cajon)
          .upload(ruta, archivo, fileOptions: const FileOptions(upsert: false));
      return ruta;
    } on StorageException catch (falla) {
      if (falla.statusCode == '413') {
        throw const ErrorAmigable('La foto es demasiado grande.',
            sePuedeReintentar: false);
      }
      throw Traductor.traducir(falla);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  /// Anota una foto ya subida del arriendo (entrada o salida).
  Future<void> registrarFoto({
    required String arriendoId,
    required String momento,
    required String ruta,
    String? comentario,
  }) async {
    try {
      await _supabase.rpc('arriendo_agregar_foto', params: {
        'p_arriendo': arriendoId,
        'p_momento': momento,
        'p_ruta': ruta,
        'p_comentario': (comentario == null || comentario.trim().isEmpty)
            ? null
            : comentario.trim(),
      }).timeout(Entorno.esperaMaxima);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  /// Enlace temporal (1 hora) para mostrar una foto del cajón.
  Future<String?> enlaceTemporal(String? ruta) async {
    if (ruta == null || ruta.isEmpty) return null;
    final guardado = _enlaces[ruta];
    if (guardado != null && guardado.$2.isAfter(DateTime.now())) {
      return guardado.$1;
    }
    try {
      final enlace =
          await _supabase.storage.from(cajon).createSignedUrl(ruta, 3600);
      _enlaces[ruta] = (
        enlace,
        DateTime.now().add(const Duration(minutes: 50)),
      );
      return enlace;
    } catch (_) {
      return null;
    }
  }

  final Map<String, (String, DateTime)> _enlaces = {};

  /// Bytes achicados de una foto del cajón, para meterla en el PDF.
  Future<Uint8List?> bytesParaPdf(String? ruta) async {
    if (ruta == null || ruta.isEmpty) return null;
    try {
      final original = await _supabase.storage.from(cajon).download(ruta);
      return await compute(_achicar, original);
    } catch (_) {
      return null;
    }
  }

  // --------------------------------------------------------------------------
  // Entrega directa (migración 62): sin reserva previa de la administración
  // --------------------------------------------------------------------------
  /// Registra un arriendo desde el teléfono del guardia (hoy o con fecha
  /// futura, avisado por la administración) y devuelve el arriendo recién
  /// creado, en estado "reservado". Si es para entregar ahora, la app sigue con
  /// la entrega de siempre; si es anticipado, queda guardado hasta su día.
  Future<Arriendo> registrarDirecto({
    required String espacioId,
    required String residente,
    String? depto,
    required DateTime inicio,
    required DateTime termino,
  }) async {
    try {
      final id = await _supabase.rpc('arriendo_registrar_directo', params: {
        'p_espacio': espacioId,
        'p_residente': residente.trim(),
        'p_depto': (depto == null || depto.trim().isEmpty) ? null : depto.trim(),
        'p_inicio': inicio.toUtc().toIso8601String(),
        'p_termino': termino.toUtc().toIso8601String(),
      }).timeout(Entorno.esperaMaxima);
      return await arriendo(id as String);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  /// Anula un registro directo que el mismo guardia creó y todavía no entregó
  /// (RPC arriendo_anular_directo, migración 62): lo pasa a "cancelado" y libera
  /// el horario. Las fotos ya subidas quedan como respaldo.
  Future<void> anularDirecto(String arriendoId) async {
    try {
      await _supabase
          .rpc('arriendo_anular_directo', params: {'p_id': arriendoId})
          .timeout(Entorno.esperaMaxima);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  // --------------------------------------------------------------------------
  // Entregar y devolver
  // --------------------------------------------------------------------------
  Future<void> entregar({
    required String arriendoId,
    required int garantiaMonto,
    required String? garantiaFotoRuta,
    String? nota,
    String? ocupante,
    bool llaves = true,
  }) async {
    try {
      await _supabase.rpc('arriendo_entregar_v2', params: {
        'p_id': arriendoId,
        'p_ocupante': (ocupante == null || ocupante.trim().isEmpty)
            ? null
            : ocupante.trim(),
        'p_llaves': llaves,
        'p_garantia_monto': garantiaMonto,
        'p_garantia_foto_ruta': garantiaFotoRuta,
        'p_firma_ruta': null, // al entregar no se firma (solo foto del dinero)
        'p_nota': (nota == null || nota.trim().isEmpty) ? null : nota.trim(),
      }).timeout(Entorno.esperaMaxima);
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }

  /// Devuelve lo que el servidor calculó como garantía a reintegrar.
  Future<int> devolver({
    required String arriendoId,
    required int descuentoMonto,
    required String? descuentoMotivo,
    required String? devolucionFotoRuta,
    required String? firmaRuta,
    bool llaves = true,
  }) async {
    try {
      final r = await _supabase.rpc('arriendo_devolver_v2', params: {
        'p_llaves': llaves,
        'p_id': arriendoId,
        'p_descuento_monto': descuentoMonto,
        'p_descuento_motivo':
            (descuentoMotivo == null || descuentoMotivo.trim().isEmpty)
                ? null
                : descuentoMotivo.trim(),
        'p_devolucion_foto_ruta': devolucionFotoRuta,
        'p_firma_ruta': firmaRuta,
      }).timeout(Entorno.esperaMaxima);
      return (r is num) ? r.toInt() : 0;
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }
  // --------------------------------------------------------------------------
  // Lupa de residentes (solo LEE lo que la portería ya registró)
  // --------------------------------------------------------------------------
  /// Residentes/propietarios de la instalación del guardia, para buscarlos al
  /// registrar un arriendo. Junta, sin escribir nada:
  ///   · residentes dados de alta (usuarios + unidades),
  ///   · destinatarios de encomiendas (paquetes.destinatario_texto + unidad),
  ///   · quién autorizó cada ingreso de visita (movimientos_acceso).
  /// NO usa el nombre de las visitas ni del personal de servicio.
  /// Con mala señal o sin permisos devuelve lo que alcanzó a leer (o vacío):
  /// el guardia siempre puede escribir a mano.
  Future<List<ResidenteBuscable>> residentesParaBuscar() async {
    final condominioId = await _condominioActivo();
    if (condominioId == null) return const [];

    final registrados = <ResidenteBuscable>[];
    final aMano = <ResidenteBuscable>[];

    try {
      final filas = await _supabase
          .from('usuarios')
          .select('nombre_completo, unidades!usuarios_unidad_id_fkey ( numero, torre )')
          .eq('condominio_id', condominioId)
          .eq('rol', 'residente')
          .eq('estado', 'activo')
          .limit(1000)
          .timeout(Entorno.esperaMaxima);
      for (final f in (filas as List)) {
        final nombre = (f['nombre_completo'] as String?)?.trim();
        if (!pareceNombre(nombre)) continue;
        final u = f['unidades'];
        final numero = (u is Map ? u['numero'] : null)?.toString().trim() ?? '';
        final torre = (u is Map ? u['torre'] : null)?.toString().trim() ?? '';
        registrados.add(ResidenteBuscable(
            nombre: nombre!,
            depto: torre.isEmpty ? numero : '$torre $numero',
            registrado: true));
      }
    } catch (_) {}

    try {
      final filas = await _supabase
          .from('paquetes')
          .select('destinatario_texto, unidad_texto')
          .eq('condominio_id', condominioId)
          .not('destinatario_texto', 'is', null)
          .order('recibido_en', ascending: false)
          .limit(3000)
          .timeout(Entorno.esperaMaxima);
      for (final f in (filas as List)) {
        final nombre = (f['destinatario_texto'] as String?)?.trim();
        if (!pareceNombre(nombre)) continue;
        final depto = (f['unidad_texto'] as String?)?.trim() ?? '';
        aMano.add(ResidenteBuscable(nombre: nombre!, depto: depto));
      }
    } catch (_) {}

    try {
      final filas = await _supabase
          .from('movimientos_acceso')
          .select('autorizado_por_texto, a_donde_va')
          .eq('condominio_id', condominioId)
          .not('autorizado_por_texto', 'is', null)
          .order('ocurrido_en', ascending: false)
          .limit(3000)
          .timeout(Entorno.esperaMaxima);
      for (final f in (filas as List)) {
        final nombre = (f['autorizado_por_texto'] as String?)?.trim();
        final depto = (f['a_donde_va'] as String?)?.trim();
        // Solo si el destino es un depto/casa: así se sabe de quién es.
        if (!pareceNombre(nombre) || !pareceDepto(depto)) continue;
        aMano.add(ResidenteBuscable(nombre: nombre!, depto: depto!));
      }
    } catch (_) {}

    return unirResidentes(registrados: registrados, aMano: aMano);
  }
}

/// Achica la foto para el PDF (función de nivel superior: la pide compute()).
Uint8List _achicar(Uint8List original) {
  try {
    final d = img.decodeImage(original);
    if (d == null) return original;
    final chica = d.width > 720 ? img.copyResize(d, width: 720) : d;
    return Uint8List.fromList(img.encodeJpg(chica, quality: 70));
  } catch (_) {
    return original;
  }
}

// ============================================================================
// Providers (viven acá para no tocar los archivos de estado existentes)
// ============================================================================

final servicioArriendosProvider = Provider<ServicioArriendos>((ref) {
  return ServicioArriendos(ref.watch(supabaseProvider));
});

final espaciosConEstadoProvider =
    FutureProvider.autoDispose<List<EspacioConEstado>>((ref) {
  return ref.watch(servicioArriendosProvider).espaciosConEstado();
});

/// Residentes para la lupa de Arriendos (se carga al abrirla y se descarta).
final residentesParaBuscarProvider =
    FutureProvider.autoDispose<List<ResidenteBuscable>>((ref) {
  return ref.watch(servicioArriendosProvider).residentesParaBuscar();
});
