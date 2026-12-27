// ============================================================================
// Tomass Seguridad — Arriendo de espacios comunes (modelos)
// ============================================================================
// Quincho, piscina, sala multiuso y sala cowork. La administración crea las
// reservas en el panel web; el guardia solo ENTREGA el espacio (con fotos,
// garantía en efectivo y firma) y lo RECIBE de vuelta (fotos de salida,
// descuento por daños, devolución de la garantía y firma de recibido).
//
// Archivo nuevo y aditivo: no toca ningún modelo existente.
// ============================================================================

import 'package:flutter/material.dart';

/// "$50.000" — pesos chilenos, con punto de miles.
String pesos(num monto) {
  final negativo = monto < 0;
  final digitos = monto.abs().round().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digitos.length; i++) {
    if (i > 0 && (digitos.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digitos[i]);
  }
  return '${negativo ? '-' : ''}\$$buffer';
}

num _aNumero(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v;
  return num.tryParse(v.toString()) ?? 0;
}

String? _aHora(dynamic v) {
  if (v == null) return null;
  final t = v.toString();
  return t.length >= 5 ? t.substring(0, 5) : t;
}

enum TipoEspacio {
  quincho('quincho', 'Quincho', Icons.outdoor_grill_outlined),
  piscina('piscina', 'Piscina', Icons.pool_outlined),
  salaMultiuso('sala_multiuso', 'Sala multiuso', Icons.groups_outlined),
  salaCowork('sala_cowork', 'Sala cowork', Icons.laptop_mac_outlined);

  const TipoEspacio(this.codigo, this.nombre, this.icono);
  final String codigo;
  final String nombre;
  final IconData icono;

  static TipoEspacio desdeCodigo(String? c) => TipoEspacio.values
      .firstWhere((t) => t.codigo == c, orElse: () => TipoEspacio.salaMultiuso);
}

class EspacioComun {
  const EspacioComun({
    required this.id,
    required this.instalacionId,
    required this.nombre,
    required this.tipo,
    required this.requiereGarantia,
    required this.montoGarantia,
    this.horaDesde,
    this.horaHasta,
    this.activo = true,
  });

  final String id;
  final String instalacionId;
  final String nombre;
  final TipoEspacio tipo;
  final bool requiereGarantia;
  final num montoGarantia;

  /// "10:00" (ya sin segundos). Puede faltar.
  final String? horaDesde;
  final String? horaHasta;
  final bool activo;

  String? get horario =>
      (horaDesde != null && horaHasta != null)
          ? '$horaDesde a $horaHasta'
          : null;

  factory EspacioComun.desdeMapa(Map<String, dynamic> m) => EspacioComun(
        id: m['id'] as String,
        instalacionId: (m['instalacion_id'] ?? '') as String,
        nombre: (m['nombre'] ?? '') as String,
        tipo: TipoEspacio.desdeCodigo(m['tipo'] as String?),
        requiereGarantia: m['requiere_garantia'] == true,
        montoGarantia: _aNumero(m['monto_garantia']),
        horaDesde: _aHora(m['hora_desde']),
        horaHasta: _aHora(m['hora_hasta']),
        activo: m['activo'] != false,
      );
}

enum EstadoArriendo {
  reservado,
  entregado,
  devuelto,
  cancelado;

  static EstadoArriendo desdeCodigo(String? c) => EstadoArriendo.values
      .firstWhere((e) => e.name == c, orElse: () => EstadoArriendo.reservado);
}

class Arriendo {
  const Arriendo({
    required this.id,
    required this.espacioId,
    required this.instalacionId,
    required this.residenteNombre,
    required this.inicio,
    required this.termino,
    required this.estado,
    this.depto,
    this.garantiaMonto = 0,
    this.garantiaFotoRuta,
    this.entregaFirmaRuta,
    this.descuentoMonto = 0,
    this.descuentoMotivo,
    this.devolucionMonto = 0,
    this.devolucionFotoRuta,
    this.devolucionFirmaRuta,
    this.nota,
    this.creadoPor,
    this.ocupanteNombre,
    this.llavesEntregadasEn,
    this.llavesDevueltasEn,
  });

  final String id;
  final String espacioId;
  final String instalacionId;
  final String residenteNombre;
  final String? depto;
  final DateTime inicio;
  final DateTime termino;
  final EstadoArriendo estado;
  final num garantiaMonto;
  final String? garantiaFotoRuta;
  final String? entregaFirmaRuta;
  final num descuentoMonto;
  final String? descuentoMotivo;
  final num devolucionMonto;
  final String? devolucionFotoRuta;
  final String? devolucionFirmaRuta;
  final String? nota;

  /// Usuario que creó el registro (para saber si el guardia puede anularlo).
  final String? creadoPor;

  /// Persona que ocupa el espacio (puede no ser el residente). Null en
  /// arriendos anteriores a la migración 64.
  final String? ocupanteNombre;
  final DateTime? llavesEntregadasEn;
  final DateTime? llavesDevueltasEn;

  /// "Ana Rojas · Depto 304"
  String get residenteYDepto => (depto == null || depto!.trim().isEmpty)
      ? residenteNombre
      : '$residenteNombre · Depto ${depto!.trim()}';

  factory Arriendo.desdeMapa(Map<String, dynamic> m) => Arriendo(
        id: m['id'] as String,
        espacioId: m['espacio_id'] as String,
        instalacionId: (m['instalacion_id'] ?? '') as String,
        residenteNombre: (m['residente_nombre'] ?? '') as String,
        depto: m['depto']?.toString(),
        inicio: DateTime.parse(m['inicio'] as String).toLocal(),
        termino: DateTime.parse(m['termino'] as String).toLocal(),
        estado: EstadoArriendo.desdeCodigo(m['estado'] as String?),
        garantiaMonto: _aNumero(m['garantia_monto']),
        garantiaFotoRuta: m['garantia_foto_ruta'] as String?,
        entregaFirmaRuta: m['entrega_firma_ruta'] as String?,
        descuentoMonto: _aNumero(m['descuento_monto']),
        descuentoMotivo: m['descuento_motivo'] as String?,
        devolucionMonto: _aNumero(m['devolucion_monto']),
        devolucionFotoRuta: m['devolucion_foto_ruta'] as String?,
        devolucionFirmaRuta: m['devolucion_firma_ruta'] as String?,
        nota: m['entrega_nota'] as String?,
        creadoPor: m['creado_por'] as String?,
        ocupanteNombre: m['ocupante_nombre'] as String?,
        llavesEntregadasEn: _aFecha(m['llaves_entregadas_en']),
        llavesDevueltasEn: _aFecha(m['llaves_devueltas_en']),
      );
}

class ArriendoFoto {
  const ArriendoFoto({
    required this.arriendoId,
    required this.momento,
    required this.ruta,
    this.comentario,
  });

  final String arriendoId;

  /// 'entrada' | 'salida'
  final String momento;
  final String ruta;
  final String? comentario;

  bool get esEntrada => momento == 'entrada';

  factory ArriendoFoto.desdeMapa(Map<String, dynamic> m) => ArriendoFoto(
        arriendoId: m['arriendo_id'] as String,
        momento: (m['momento'] ?? 'entrada') as String,
        ruta: m['ruta'] as String,
        comentario: m['comentario'] as String?,
      );
}

/// Un espacio junto con lo que pasa hoy en él (para la lista del guardia).
class EspacioConEstado {
  const EspacioConEstado({
    required this.espacio,
    this.enUso,
    this.reservaDeHoy,
    this.proximos = const [],
  });

  final EspacioComun espacio;

  /// El arriendo ya entregado y todavía no devuelto (espacio OCUPADO).
  final Arriendo? enUso;

  /// La próxima reserva de hoy que aún no se entrega.
  final Arriendo? reservaDeHoy;

  /// Registros todavía sin entregar, de hoy en adelante (ordenados por inicio).
  final List<Arriendo> proximos;

  bool get ocupado => enUso != null;
}

DateTime? _aFecha(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
