// ============================================================================
// Tomass Seguridad — Informe de arriendos (administrador): datos y CSV
// ============================================================================
// Todo lo que el informe necesita ANTES de dibujarse:
//
//   * Períodos Día / Semana / Mes en hora de Chile (America/Santiago):
//       día    00:00 a 24:00
//       semana lunes a domingo
//       mes    calendario
//     Las horas de Chile se calculan acá mismo (sin paquete extra) con la regla
//     vigente del horario de verano: -03:00 desde el primer domingo desde el
//     3 de septiembre hasta el primer domingo desde el 3 de abril; -04:00 el
//     resto del año.
//   * La lista del período, pedida con la RPC arriendos_listar (migración 58).
//     Solo se LEE: no escribe nada.
//   * Totales y exportación a CSV (UTF-8 con BOM y punto y coma, para que
//     Excel en español lo abra en columnas y con acentos bien).
//
// Archivo nuevo y aditivo: no toca ningún servicio ni modelo existente.
// ============================================================================

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/entorno.dart';
import '../estado/proveedores.dart';
import '../nucleo/errores.dart';

// ----------------------------------------------------------------------------
// Hora de Chile
// ----------------------------------------------------------------------------
class ZonaChile {
  const ZonaChile._();

  /// Primer domingo con día >= [desde] del mes [mes] de [anio].
  static int _primerDomingoDesde(int anio, int mes, int desde) {
    final d = DateTime.utc(anio, mes, desde);
    return desde + (DateTime.sunday - d.weekday) % 7;
  }

  /// Desfase (horas) de Chile continental en el instante UTC [utc]: -3 o -4.
  static int desfase(DateTime utc) {
    final u = utc.toUtc();
    final anio = u.year;
    // Termina el horario de verano: domingo >= 3 de abril, 03:00 UTC.
    final fin = DateTime.utc(anio, 4, _primerDomingoDesde(anio, 4, 3), 3);
    // Empieza: domingo >= 3 de septiembre, 04:00 UTC.
    final inicio = DateTime.utc(anio, 9, _primerDomingoDesde(anio, 9, 3), 4);
    return (u.isBefore(fin) || !u.isBefore(inicio)) ? -3 : -4;
  }

  /// El instante (UTC) en que son las 00:00 de Chile del día [anio]-[mes]-[dia].
  static DateTime medianoche(int anio, int mes, int dia) {
    final a = DateTime.utc(anio, mes, dia, 3);
    if (desfase(a) == -3) return a;
    return DateTime.utc(anio, mes, dia, 4);
  }

  /// Reloj de Chile de un instante: devuelve un DateTime "de pared" (marcado
  /// UTC solo para que nadie le sume el huso del teléfono). Úsalo SOLO para
  /// mostrar o formatear.
  static DateTime reloj(DateTime instante) {
    final u = instante.toUtc();
    return u.add(Duration(hours: desfase(u)));
  }

  /// La fecha de hoy en Chile (solo año, mes y día; marcada UTC).
  static DateTime hoy() {
    final r = reloj(DateTime.now());
    return DateTime.utc(r.year, r.month, r.day);
  }
}

// ----------------------------------------------------------------------------
// Períodos
// ----------------------------------------------------------------------------
enum TipoPeriodo { dia, semana, mes }

class PeriodoInforme {
  const PeriodoInforme._(this.tipo, this.referencia);

  /// [referencia] es una fecha de Chile (se usa solo año-mes-día).
  factory PeriodoInforme.de(TipoPeriodo tipo, DateTime referencia) =>
      PeriodoInforme._(
          tipo, DateTime.utc(referencia.year, referencia.month, referencia.day));

  final TipoPeriodo tipo;
  final DateTime referencia;

  /// Primer día del período (fecha de Chile, marcada UTC).
  DateTime get primerDia => switch (tipo) {
        TipoPeriodo.dia => referencia,
        TipoPeriodo.semana => DateTime.utc(referencia.year, referencia.month,
            referencia.day - (referencia.weekday - DateTime.monday)),
        TipoPeriodo.mes => DateTime.utc(referencia.year, referencia.month, 1),
      };

  /// Último día del período, inclusive.
  DateTime get ultimoDia => switch (tipo) {
        TipoPeriodo.dia => referencia,
        TipoPeriodo.semana => DateTime.utc(
            primerDia.year, primerDia.month, primerDia.day + 6),
        TipoPeriodo.mes =>
          DateTime.utc(referencia.year, referencia.month + 1, 0),
      };

  /// Instante UTC de las 00:00 de Chile del primer día.
  DateTime get desde =>
      ZonaChile.medianoche(primerDia.year, primerDia.month, primerDia.day);

  /// Instante UTC de las 24:00 de Chile del último día (= 00:00 del siguiente).
  DateTime get hasta {
    final s = DateTime.utc(ultimoDia.year, ultimoDia.month, ultimoDia.day + 1);
    return ZonaChile.medianoche(s.year, s.month, s.day);
  }

  PeriodoInforme _mover(int pasos) => switch (tipo) {
        TipoPeriodo.dia => PeriodoInforme.de(
            tipo,
            DateTime.utc(referencia.year, referencia.month,
                referencia.day + pasos)),
        TipoPeriodo.semana => PeriodoInforme.de(
            tipo,
            DateTime.utc(referencia.year, referencia.month,
                referencia.day + 7 * pasos)),
        // Se pasa por el día 1 para no saltarse meses cortos.
        TipoPeriodo.mes => PeriodoInforme.de(
            tipo, DateTime.utc(referencia.year, referencia.month + pasos, 1)),
      };

  PeriodoInforme get anterior => _mover(-1);
  PeriodoInforme get siguiente => _mover(1);

  bool get esElDeHoy {
    final h = ZonaChile.hoy();
    return !h.isBefore(primerDia) && !h.isAfter(ultimoDia);
  }

  static final _dmy = DateFormat('dd/MM/yyyy');

  /// "Lunes 21 de diciembre de 2026", "21/12/2026 al 27/12/2026" o
  /// "Diciembre de 2026".
  String get titulo {
    switch (tipo) {
      case TipoPeriodo.dia:
        final t = DateFormat("EEEE d 'de' MMMM 'de' yyyy", 'es')
            .format(primerDia);
        return t[0].toUpperCase() + t.substring(1);
      case TipoPeriodo.semana:
        return 'Semana del ${_dmy.format(primerDia)} al ${_dmy.format(ultimoDia)}';
      case TipoPeriodo.mes:
        final t = DateFormat("MMMM 'de' yyyy", 'es').format(primerDia);
        return t[0].toUpperCase() + t.substring(1);
    }
  }

  /// "Del 00:00 del 21/12/2026 al 24:00 del 27/12/2026 (hora de Chile)".
  String get rangoExacto => tipo == TipoPeriodo.dia
      ? '${_dmy.format(primerDia)}, de 00:00 a 24:00 (hora de Chile)'
      : 'Del ${_dmy.format(primerDia)} 00:00 al ${_dmy.format(ultimoDia)} '
          '24:00 (hora de Chile)';

  String get etiquetaTipo => switch (tipo) {
        TipoPeriodo.dia => 'Diario',
        TipoPeriodo.semana => 'Semanal',
        TipoPeriodo.mes => 'Mensual',
      };

  /// Para nombres de archivo: 2026-12-21, 2026-12-21_a_2026-12-27, 2026-12.
  String get codigoArchivo {
    final f = DateFormat('yyyy-MM-dd');
    return switch (tipo) {
      TipoPeriodo.dia => f.format(primerDia),
      TipoPeriodo.semana =>
        '${f.format(primerDia)}_a_${f.format(ultimoDia)}',
      TipoPeriodo.mes => DateFormat('yyyy-MM').format(primerDia),
    };
  }
}

// ----------------------------------------------------------------------------
// Una fila del informe (lo que devuelve arriendos_listar)
// ----------------------------------------------------------------------------
DateTime? _aInstante(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toUtc();

num _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v;
  return num.tryParse(v.toString()) ?? 0;
}

class FilaInformeArriendo {
  const FilaInformeArriendo({
    required this.id,
    required this.instalacionId,
    required this.instalacionNombre,
    required this.espacioId,
    required this.espacioNombre,
    required this.residente,
    required this.depto,
    required this.inicio,
    required this.termino,
    required this.estado,
    required this.garantia,
    required this.descuento,
    required this.devolucion,
    this.descuentoMotivo,
    this.entregoGuardia,
    this.recibioGuardia,
    this.ocupante,
    this.llavesEntregadas,
    this.llavesDevueltas,
    this.entregaEn,
    this.devolucionEn,
    this.entregaNota,
    this.garantiaFotoRuta,
    this.entregaFirmaRuta,
    this.devolucionFotoRuta,
    this.devolucionFirmaRuta,
  });

  final String id;
  final String instalacionId;
  final String instalacionNombre;
  final String espacioId;
  final String espacioNombre;
  final String residente;
  final String? depto;
  final DateTime inicio;
  final DateTime termino;

  /// reservado | entregado | devuelto | cancelado
  final String estado;
  final num garantia;
  final num descuento;
  final num devolucion;
  final String? descuentoMotivo;
  final String? entregoGuardia;
  final String? recibioGuardia;

  /// Persona que ocupó el espacio y constancia de llaves (null en arriendos
  /// anteriores a la migración 64).
  final String? ocupante;
  final DateTime? llavesEntregadas;
  final DateTime? llavesDevueltas;

  /// Cuándo se entregó / se recibió el espacio y la observación de la entrega.
  final DateTime? entregaEn;
  final DateTime? devolucionEn;
  final String? entregaNota;

  /// Rutas en el cajón privado `arriendos` (para el comprobante).
  final String? garantiaFotoRuta;
  final String? entregaFirmaRuta;
  final String? devolucionFotoRuta;
  final String? devolucionFirmaRuta;

  bool get cancelado => estado == 'cancelado';

  String get estadoTexto => switch (estado) {
        'reservado' => 'Reservado',
        'entregado' => 'Entregado (en uso)',
        'devuelto' => 'Devuelto',
        'cancelado' => 'Cancelado',
        _ => estado,
      };

  factory FilaInformeArriendo.desdeMapa(Map<String, dynamic> m) =>
      FilaInformeArriendo(
        id: m['id'] as String,
        instalacionId: (m['instalacion_id'] ?? '') as String,
        instalacionNombre: (m['instalacion_nombre'] ?? '') as String,
        espacioId: (m['espacio_id'] ?? '') as String,
        espacioNombre: (m['espacio_nombre'] ?? '') as String,
        residente: (m['residente_nombre'] ?? '') as String,
        depto: m['depto']?.toString(),
        inicio: DateTime.parse(m['inicio'] as String).toUtc(),
        termino: DateTime.parse(m['termino'] as String).toUtc(),
        estado: (m['estado'] ?? 'reservado') as String,
        garantia: _num(m['garantia_monto']),
        descuento: _num(m['descuento_monto']),
        devolucion: _num(m['devolucion_monto']),
        descuentoMotivo: m['descuento_motivo'] as String?,
        entregoGuardia: m['entrega_guardia'] as String?,
        recibioGuardia: m['devolucion_guardia'] as String?,
        ocupante: m['ocupante_nombre'] as String?,
        llavesEntregadas: _aInstante(m['llaves_entregadas_en']),
        llavesDevueltas: _aInstante(m['llaves_devueltas_en']),
        entregaEn: _aInstante(m['entrega_en']),
        devolucionEn: _aInstante(m['devolucion_en']),
        entregaNota: m['entrega_nota'] as String?,
        garantiaFotoRuta: m['garantia_foto_ruta'] as String?,
        entregaFirmaRuta: m['entrega_firma_ruta'] as String?,
        devolucionFotoRuta: m['devolucion_foto_ruta'] as String?,
        devolucionFirmaRuta: m['devolucion_firma_ruta'] as String?,
      );
}

class TotalesInforme {
  const TotalesInforme({
    required this.cantidad,
    required this.cancelados,
    required this.garantias,
    required this.descuentos,
    required this.devuelto,
  });

  /// Arriendos del período sin contar los cancelados.
  final int cantidad;
  final int cancelados;
  final num garantias;
  final num descuentos;
  final num devuelto;

  factory TotalesInforme.de(List<FilaInformeArriendo> filas) {
    final validas = filas.where((f) => !f.cancelado);
    return TotalesInforme(
      cantidad: validas.length,
      cancelados: filas.where((f) => f.cancelado).length,
      garantias: validas.fold<num>(0, (a, f) => a + f.garantia),
      descuentos: validas.fold<num>(0, (a, f) => a + f.descuento),
      devuelto: validas.fold<num>(0, (a, f) => a + f.devolucion),
    );
  }
}

// ----------------------------------------------------------------------------
// Consulta (solo lectura)
// ----------------------------------------------------------------------------
class ServicioInformeArriendos {
  ServicioInformeArriendos(this._supabase);

  final SupabaseClient _supabase;

  /// [instalacionId] null = todas las del administrador. Los arriendos
  /// cancelados vienen en la lista (la pantalla los marca y no los suma).
  Future<List<FilaInformeArriendo>> listar({
    String? instalacionId,
    required PeriodoInforme periodo,
  }) async {
    try {
      final r = await _supabase.rpc('arriendos_listar', params: {
        'p_instalacion': instalacionId,
        'p_desde': periodo.desde.toIso8601String(),
        'p_hasta': periodo.hasta.toIso8601String(),
        'p_espacio': null,
      }).timeout(Entorno.esperaMaxima);
      final filas = (r as List)
          .map((f) =>
              FilaInformeArriendo.desdeMapa(Map<String, dynamic>.from(f)))
          .toList();
      // La RPC los entrega del más nuevo al más antiguo; un informe se lee en
      // orden cronológico.
      filas.sort((a, b) => a.inicio.compareTo(b.inicio));
      return filas;
    } catch (falla) {
      throw Traductor.traducir(falla);
    }
  }
}

final servicioInformeArriendosProvider =
    Provider<ServicioInformeArriendos>((ref) {
  return ServicioInformeArriendos(ref.watch(supabaseProvider));
});

// ----------------------------------------------------------------------------
// Formato compartido entre pantalla, PDF y CSV
// ----------------------------------------------------------------------------
class FormatoInformeArriendos {
  const FormatoInformeArriendos._();

  static final _fecha = DateFormat('dd/MM/yyyy');
  static final _hora = DateFormat('HH:mm');

  static String fecha(DateTime instante) =>
      _fecha.format(ZonaChile.reloj(instante));
  static String hora(DateTime instante) =>
      _hora.format(ZonaChile.reloj(instante));

  /// "27/12/2026 15:30" o "—" si no hay constancia (arriendos antiguos).
  static String fechaHoraOGuion(DateTime? instante) => instante == null
      ? '—'
      : '${fecha(instante)} ${hora(instante)}';

  static String ocupanteOGuion(FilaInformeArriendo f) =>
      (f.ocupante ?? '').trim().isEmpty ? '—' : f.ocupante!.trim();

  /// "21/12/2026 10:00 a 15:00"; si cruza de día, "21/12/2026 22:00 a
  /// 22/12/2026 01:00".
  static String horario(DateTime inicio, DateTime termino) {
    final a = ZonaChile.reloj(inicio);
    final b = ZonaChile.reloj(termino);
    final mismoDia = a.year == b.year && a.month == b.month && a.day == b.day;
    // Un término exacto a las 24:00 se muestra como 24:00 del mismo día.
    if (!mismoDia && b.hour == 0 && b.minute == 0 &&
        b.difference(a) < const Duration(days: 1)) {
      return '${fecha(inicio)} ${hora(inicio)} a 24:00';
    }
    return mismoDia
        ? '${fecha(inicio)} ${hora(inicio)} a ${hora(termino)}'
        : '${fecha(inicio)} ${hora(inicio)} a ${fecha(termino)} ${hora(termino)}';
  }

  /// "$15.000", o "-" si es cero y [guionSiCero].
  static String pesos(num monto, {bool guionSiCero = false}) {
    if (monto == 0 && guionSiCero) return '-';
    final digitos = monto.abs().round().toString();
    final b = StringBuffer();
    for (var i = 0; i < digitos.length; i++) {
      if (i > 0 && (digitos.length - i) % 3 == 0) b.write('.');
      b.write(digitos[i]);
    }
    return '${monto < 0 ? '-' : ''}\$$b';
  }

  static String residenteYDepto(FilaInformeArriendo f) =>
      (f.depto == null || f.depto!.trim().isEmpty)
          ? f.residente
          : '${f.residente} (Depto ${f.depto!.trim()})';
}

// ----------------------------------------------------------------------------
// CSV para Excel
// ----------------------------------------------------------------------------
class CsvInformeArriendos {
  const CsvInformeArriendos._();

  /// UTF-8 con BOM (para los acentos) y PUNTO Y COMA como separador: es lo que
  /// Excel en español de Chile usa para separar columnas al hacer doble clic.
  /// Los montos van como números simples (sin $ ni puntos) para poder sumarlos.
  static Uint8List armar({
    required String titulo,
    required String instalacion,
    required List<FilaInformeArriendo> filas,
    required TotalesInforme totales,
  }) {
    final sb = StringBuffer()..writeCharCode(0xFEFF);
    sb.writeln(_fila(['Informe de arriendos', titulo]));
    sb.writeln(_fila(['Instalación', instalacion]));
    sb.writeln('');
    sb.writeln(_fila(const [
      'Fecha',
      'Hora inicio',
      'Hora término',
      'Instalación',
      'Espacio',
      'Residente',
      'Ocupante',
      'Depto',
      'Llaves entregadas',
      'Llaves devueltas',
      'Guardia que entregó',
      'Guardia que recibió',
      'Garantía recibida',
      'Descuento',
      'Motivo del descuento',
      'Monto devuelto',
      'Estado',
    ]));
    for (final f in filas) {
      sb.writeln(_fila([
        FormatoInformeArriendos.fecha(f.inicio),
        FormatoInformeArriendos.hora(f.inicio),
        FormatoInformeArriendos.hora(f.termino),
        f.instalacionNombre,
        f.espacioNombre,
        f.residente,
        FormatoInformeArriendos.ocupanteOGuion(f),
        f.depto ?? '',
        FormatoInformeArriendos.fechaHoraOGuion(f.llavesEntregadas),
        FormatoInformeArriendos.fechaHoraOGuion(f.llavesDevueltas),
        f.entregoGuardia ?? '',
        f.recibioGuardia ?? '',
        f.garantia.round().toString(),
        f.descuento.round().toString(),
        f.descuentoMotivo ?? '',
        f.devolucion.round().toString(),
        f.estadoTexto,
      ]));
    }
    sb.writeln('');
    sb.writeln(_fila([
      'TOTALES (sin cancelados)',
      '',
      '',
      '',
      '',
      '${totales.cantidad} arriendos',
      '',
      '',
      '',
      '',
      '',
      totales.garantias.round().toString(),
      totales.descuentos.round().toString(),
      '',
      totales.devuelto.round().toString(),
      '',
    ]));
    return Uint8List.fromList(utf8.encode(sb.toString()));
  }

  static String _fila(List<String> campos) => campos.map(_escapar).join(';');

  static String _escapar(String campo) {
    final c = campo.replaceAll('\r\n', '\n');
    // Evita que Excel tome un texto como fórmula.
    final seguro = (c.startsWith('=') || c.startsWith('+') ||
            c.startsWith('@') || (c.startsWith('-') && c.length > 1 &&
                !RegExp(r'^-?\d+$').hasMatch(c)))
        ? "'$c"
        : c;
    final necesita = seguro.contains(';') ||
        seguro.contains(',') ||
        seguro.contains('"') ||
        seguro.contains('\n');
    return necesita ? '"${seguro.replaceAll('"', '""')}"' : seguro;
  }
}
