// ============================================================================
// Tomass Seguridad — Reúne lo necesario para el comprobante de un arriendo
// ============================================================================
// Solo LEE: las fotos registradas del arriendo (arriendo_fotos) y las imágenes
// del cajón privado `arriendos` (dinero y firma, achicadas para el PDF). El
// administrador las lee con la política de lectura que ya existe.
// ============================================================================

import 'dart:typed_data';

import 'comprobante_arriendo_pdf.dart';
import 'informe_arriendos_datos.dart';
import 'servicio_arriendos.dart';

class ServicioComprobanteArriendo {
  ServicioComprobanteArriendo(this._arriendos);

  final ServicioArriendos _arriendos;

  /// Arma el PDF del comprobante. Si alguna imagen no se puede bajar, sale
  /// el recuadro "sin foto" en su lugar: el comprobante se arma igual.
  Future<Uint8List> generar(FilaInformeArriendo fila) async {
    final fotos = await _arriendos.fotosDelArriendo(fila.id);
    final entradas = fotos.where((f) => f.esEntrada).toList();
    final salidas = fotos.where((f) => !f.esEntrada).toList();

    final dineroRecibido = _arriendos.bytesParaPdf(fila.garantiaFotoRuta);
    final dineroDevuelto = _arriendos.bytesParaPdf(fila.devolucionFotoRuta);
    final firma = _arriendos.bytesParaPdf(fila.devolucionFirmaRuta);
    final bytesEntradas = [
      for (final f in entradas) _arriendos.bytesParaPdf(f.ruta),
    ];
    final bytesSalidas = [
      for (final f in salidas) _arriendos.bytesParaPdf(f.ruta),
    ];

    return ComprobanteArriendoPdf.armar(
      arriendo: fila,
      fotoDineroRecibido: await dineroRecibido,
      fotoDineroDevuelto: await dineroDevuelto,
      firma: await firma,
      fotosEntrada: [
        for (var i = 0; i < entradas.length; i++)
          FotoComprobante(
              bytes: await bytesEntradas[i], comentario: entradas[i].comentario),
      ],
      fotosSalida: [
        for (var i = 0; i < salidas.length; i++)
          FotoComprobante(
              bytes: await bytesSalidas[i], comentario: salidas[i].comentario),
      ],
    );
  }
}
