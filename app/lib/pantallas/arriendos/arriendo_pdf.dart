// ============================================================================
// Tomass Seguridad — Arriendos: PDF de entrega / devolución
// ============================================================================
// Un solo documento por momento, para guardar o mandar por WhatsApp:
//   * ENTREGA: datos del arriendo, fotos de entrada con sus comentarios,
//     garantía recibida (monto + foto del dinero) y firma del residente.
//   * DEVOLUCIÓN: fotos de entrada y de salida lado a lado, descuento con su
//     motivo, garantía devuelta (monto + foto del dinero) y firma de recibido.
//
// Mismo estilo y librerías (pdf / printing) del informe de encomiendas.
// ============================================================================

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../modelos/arriendo.dart';
import '../../nucleo/formato.dart';

class FotoParaPdf {
  const FotoParaPdf({this.bytes, this.comentario});
  final Uint8List? bytes;
  final String? comentario;
}

class _Tinta {
  static const texto = PdfColor.fromInt(0xFF1C1E24);
  static const gris = PdfColor.fromInt(0xFF6B6F78);
  static const linea = PdfColor.fromInt(0xFFE2E4E8);
  static const azul = PdfColor.fromInt(0xFF0D2B5E);
  static const rojo = PdfColor.fromInt(0xFFC0392B);
  static const fondo = PdfColor.fromInt(0xFFF4F5F6);
}

class ArriendoPdf {
  const ArriendoPdf._();

  static Future<Uint8List> armar({
    required bool esDevolucion,
    required String instalacion,
    required EspacioComun espacio,
    required Arriendo arriendo,
    required String guardia,
    required List<FotoParaPdf> fotosEntrada,
    List<FotoParaPdf> fotosSalida = const [],
    required num garantiaMonto,
    Uint8List? fotoDinero,
    Uint8List? firma,
    num descuentoMonto = 0,
    String? descuentoMotivo,
    num? reintegro,
    String? nota,
    String? ocupante,
    DateTime? llavesEn,
  }) async {
    final doc = pw.Document(
      title: '${esDevolucion ? 'Devolución' : 'Entrega'} de ${espacio.nombre}',
      author: 'Tomass Seguridad Privada',
    );

    pw.Widget fila(String k, String v, {bool fuerte = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                  width: 120,
                  child: pw.Text(k,
                      style: const pw.TextStyle(
                          fontSize: 10, color: _Tinta.gris))),
              pw.Expanded(
                  child: pw.Text(v,
                      style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight:
                              fuerte ? pw.FontWeight.bold : pw.FontWeight.normal,
                          color: _Tinta.texto))),
            ],
          ),
        );

    pw.Widget titulo(String t) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
          child: pw.Text(t,
              style: pw.TextStyle(
                  fontSize: 12.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _Tinta.azul)),
        );

    pw.Widget foto(FotoParaPdf f, String etiqueta, {double ancho = 165}) {
      return pw.Container(
        width: ancho,
        margin: const pw.EdgeInsets.only(right: 8, bottom: 8),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              width: ancho,
              height: ancho * 0.75,
              decoration: pw.BoxDecoration(
                color: _Tinta.fondo,
                border: pw.Border.all(color: _Tinta.linea),
              ),
              child: f.bytes == null
                  ? pw.Center(
                      child: pw.Text('sin foto',
                          style: const pw.TextStyle(
                              fontSize: 9, color: _Tinta.gris)))
                  : pw.Image(pw.MemoryImage(f.bytes!), fit: pw.BoxFit.cover),
            ),
            pw.SizedBox(height: 2),
            pw.Text(etiqueta,
                style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    color: _Tinta.gris)),
            if (f.comentario != null && f.comentario!.trim().isNotEmpty)
              pw.Text(f.comentario!.trim(),
                  style: const pw.TextStyle(fontSize: 9, color: _Tinta.rojo)),
          ],
        ),
      );
    }

    pw.Widget cuadro(Uint8List? bytes, String etiqueta,
        {double ancho = 200, double alto = 110}) {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(etiqueta,
              style: const pw.TextStyle(fontSize: 9, color: _Tinta.gris)),
          pw.SizedBox(height: 3),
          pw.Container(
            width: ancho,
            height: alto,
            decoration: pw.BoxDecoration(
              color: _Tinta.fondo,
              border: pw.Border.all(color: _Tinta.linea),
            ),
            child: bytes == null
                ? pw.Center(
                    child: pw.Text('sin imagen',
                        style: const pw.TextStyle(
                            fontSize: 9, color: _Tinta.gris)))
                : pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
          ),
        ],
      );
    }

    final conGarantia = espacio.requiereGarantia;
    final devuelto = reintegro ?? (garantiaMonto - descuentoMonto);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (_) => [
          pw.Text(
              '${esDevolucion ? 'Devolución' : 'Entrega'} de ${espacio.nombre}',
              style: pw.TextStyle(
                  fontSize: 20,
                  fontWeight: pw.FontWeight.bold,
                  color: _Tinta.azul)),
          pw.Text('$instalacion · Tomass Seguridad',
              style: const pw.TextStyle(fontSize: 10, color: _Tinta.gris)),
          pw.Divider(color: _Tinta.linea),
          fila('Residente', arriendo.residenteNombre, fuerte: true),
          if (arriendo.depto != null && arriendo.depto!.isNotEmpty)
            fila('Departamento', arriendo.depto!),
          fila('Reserva',
              '${Formato.fecha(arriendo.inicio)} · ${Formato.hora(arriendo.inicio)} a ${Formato.hora(arriendo.termino)}'),
          fila(esDevolucion ? 'Recibido por' : 'Entregado por', guardia),
          fila(esDevolucion ? 'Recibido el' : 'Entregado el',
              Formato.fechaYHora(DateTime.now())),
          fila(
              'Ocupante',
              (ocupante != null && ocupante.trim().isNotEmpty)
                  ? ocupante.trim()
                  : (arriendo.ocupanteNombre ?? '').trim().isNotEmpty
                      ? arriendo.ocupanteNombre!.trim()
                      : arriendo.residenteNombre,
              fuerte: true),
          if (esDevolucion && arriendo.llavesEntregadasEn != null)
            fila('Llaves entregadas',
                Formato.fechaYHora(arriendo.llavesEntregadasEn!)),
          fila(esDevolucion ? 'Llaves devueltas' : 'Llaves entregadas',
              Formato.fechaYHora(llavesEn ?? DateTime.now())),
          if (nota != null && nota.trim().isNotEmpty)
            fila('Observación', nota.trim()),
          if (conGarantia) ...[
            titulo('Garantía en efectivo'),
            fila('Garantía recibida', pesos(garantiaMonto)),
            if (esDevolucion) ...[
              fila('Descuento', pesos(descuentoMonto)),
              if (descuentoMotivo != null && descuentoMotivo.trim().isNotEmpty)
                fila('Motivo', descuentoMotivo.trim()),
              fila('Garantía devuelta', pesos(devuelto), fuerte: true),
            ],
          ],
          titulo(esDevolucion
              ? 'Fotos de entrada y de salida'
              : 'Fotos del lugar (opcionales)'),
          if (!esDevolucion && fotosEntrada.isEmpty)
            pw.Text('Sin fotos del lugar: el residente fue solo al espacio.',
                style: const pw.TextStyle(fontSize: 9, color: _Tinta.gris))
          else if (!esDevolucion)
            pw.Wrap(children: [
              for (var i = 0; i < fotosEntrada.length; i++)
                foto(fotosEntrada[i], 'Foto ${i + 1}'),
            ])
          else
            pw.Column(children: [
              for (var i = 0; i < fotosEntrada.length; i++)
                pw.Row(children: [
                  foto(fotosEntrada[i], 'Entrada ${i + 1}', ancho: 150),
                  if (i < fotosSalida.length)
                    foto(fotosSalida[i], 'Salida ${i + 1}', ancho: 150),
                ]),
              if (fotosSalida.length > fotosEntrada.length)
                pw.Wrap(children: [
                  for (var i = fotosEntrada.length;
                      i < fotosSalida.length;
                      i++)
                    foto(fotosSalida[i], 'Salida ${i + 1}', ancho: 150),
                ]),
            ]),
          titulo(esDevolucion
              ? 'Dinero y firma de recibido'
              : 'Garantía y firma del residente'),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (conGarantia) ...[
                cuadro(fotoDinero,
                    esDevolucion ? 'Dinero entregado' : 'Dinero recibido'),
                pw.SizedBox(width: 14),
              ],
              cuadro(firma,
                  esDevolucion ? 'Firma de recibido' : 'Firma del residente'),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            esDevolucion
                ? 'Se revisó el espacio junto al residente. El residente firma haber '
                    'devuelto las llaves${conGarantia ? ' y recibido su garantía' : ''}.'
                : 'El residente firma haber recibido el espacio en el estado '
                    'indicado, haber recibido las llaves'
                    '${conGarantia ? ' y haber entregado la garantía en efectivo' : ''}.',
            style: const pw.TextStyle(fontSize: 9, color: _Tinta.gris),
          ),
        ],
      ),
    );

    return doc.save();
  }
}
