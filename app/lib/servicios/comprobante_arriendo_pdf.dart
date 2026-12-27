// ============================================================================
// Tomass Seguridad — Comprobante de un arriendo (PDF)
// ============================================================================
// Lo saca el ADMINISTRADOR (desde la app, en el detalle de un arriendo del
// informe de arriendos). Al guardia no se le entrega ningún PDF: todo queda
// guardado en el sistema.
//
// Reúne, en el mismo diseño de los informes de Tomass Seguridad:
//   * datos: instalación, espacio, residente, depto, ocupante y horario;
//   * guardia que entregó y que recibió, con las llaves (fecha y hora);
//   * garantía recibida con la FOTO DEL DINERO, descuento y su motivo, monto
//     devuelto con la FOTO DEL DINERO devuelto;
//   * fotos de la revisión de entrada (si hay) y de salida;
//   * la FIRMA del residente en conformidad con la devolución de su dinero.
//
// No deja recuadros de firma vacíos: si no hay firma (piscina y cowork no
// llevan garantía, o arriendos anteriores al procedimiento) esa parte no sale.
// ============================================================================

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'estilo_informe_tomass.dart';
import 'informe_arriendos_datos.dart';

/// Una foto de la revisión con su comentario (daños, suciedad…).
class FotoComprobante {
  const FotoComprobante({this.bytes, this.comentario});
  final Uint8List? bytes;
  final String? comentario;
}

class ComprobanteArriendoPdf {
  const ComprobanteArriendoPdf._();

  static Future<Uint8List> armar({
    required FilaInformeArriendo arriendo,
    Uint8List? fotoDineroRecibido,
    Uint8List? fotoDineroDevuelto,
    Uint8List? firma,
    List<FotoComprobante> fotosEntrada = const [],
    List<FotoComprobante> fotosSalida = const [],
  }) async {
    final a = arriendo;
    final doc = pw.Document(
      title: 'Comprobante de arriendo - ${a.espacioNombre} - ${a.residente}',
      author: 'Tomass Seguridad Privada',
    );
    final escudo = await EstiloInformeTomass.leerEscudo();
    String s(String t) => t.replaceAll('—', '-');
    String pesos(num n) => FormatoInformeArriendos.pesos(n);

    final conGarantia = a.garantia > 0;
    final devuelto = a.estado == 'devuelto';
    final ocupante = (a.ocupante ?? '').trim();

    // --- 1. Datos del arriendo
    final datos = EstiloInformeTomass.tarjeta(
      titulo: '${a.espacioNombre} · ${FormatoInformeArriendos.residenteYDepto(a)}',
      etiqueta: a.estadoTexto,
      hijo: pw.Column(children: [
        EstiloInformeTomass.dato('Instalación', a.instalacionNombre),
        EstiloInformeTomass.dato('Espacio', a.espacioNombre),
        EstiloInformeTomass.dato('Residente', a.residente, fuerte: true),
        if ((a.depto ?? '').trim().isNotEmpty)
          EstiloInformeTomass.dato('Departamento', a.depto!.trim()),
        EstiloInformeTomass.dato(
            'Ocupante', ocupante.isEmpty ? s('—') : ocupante,
            fuerte: ocupante.isNotEmpty),
        EstiloInformeTomass.dato('Horario',
            FormatoInformeArriendos.horario(a.inicio, a.termino)),
        if ((a.entregaNota ?? '').trim().isNotEmpty)
          EstiloInformeTomass.dato('Observación', a.entregaNota!.trim()),
      ]),
    );

    // --- 2. Entrega, recepción y llaves
    String guardiaYCuando(String? guardia, DateTime? cuando) {
      if ((guardia ?? '').trim().isEmpty && cuando == null) return '-';
      return [
        if ((guardia ?? '').trim().isNotEmpty) guardia!.trim(),
        if (cuando != null) FormatoInformeArriendos.fechaHoraOGuion(cuando),
      ].join(' · ');
    }

    final entrega = EstiloInformeTomass.tarjeta(
      titulo: 'Entrega y recepción del espacio',
      hijo: pw.Column(children: [
        EstiloInformeTomass.dato(
            'Entregó', guardiaYCuando(a.entregoGuardia, a.entregaEn)),
        EstiloInformeTomass.dato('Llaves entregadas',
            s(FormatoInformeArriendos.fechaHoraOGuion(a.llavesEntregadas))),
        EstiloInformeTomass.dato(
            'Recibió', guardiaYCuando(a.recibioGuardia, a.devolucionEn)),
        EstiloInformeTomass.dato('Llaves devueltas',
            s(FormatoInformeArriendos.fechaHoraOGuion(a.llavesDevueltas))),
      ]),
    );

    // --- 3. Garantía y dinero
    final garantia = !conGarantia
        ? null
        : EstiloInformeTomass.tarjeta(
            titulo: 'Garantía en efectivo',
            hijo: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(children: [
                    EstiloInformeTomass.dato('Garantía recibida', pesos(a.garantia),
                        fuerte: true),
                    if (devuelto) ...[
                      EstiloInformeTomass.dato(
                          'Descuento',
                          a.descuento > 0 ? pesos(a.descuento) : s('—'),
                          color: a.descuento > 0
                              ? TintaTomass.rojo
                              : TintaTomass.texto),
                      if ((a.descuentoMotivo ?? '').trim().isNotEmpty)
                        EstiloInformeTomass.dato(
                            'Motivo', a.descuentoMotivo!.trim()),
                      EstiloInformeTomass.dato(
                          'Monto devuelto', pesos(a.devolucion),
                          fuerte: true, color: TintaTomass.verde),
                    ] else
                      EstiloInformeTomass.dato('Devolución', 'Pendiente'),
                  ]),
                ),
                pw.SizedBox(width: 12),
                EstiloInformeTomass.foto(fotoDineroRecibido, 'Dinero recibido',
                    ancho: 130,
                    alto: 84,
                    textoVacio: 'sin foto'),
                if (devuelto && a.devolucion > 0) ...[
                  pw.SizedBox(width: 10),
                  EstiloInformeTomass.foto(
                      fotoDineroDevuelto, 'Dinero devuelto',
                      ancho: 130, alto: 84, textoVacio: 'sin foto'),
                ],
              ],
            ),
          );

    // --- 4. Fotos de la revisión
    final hayFotos = fotosEntrada.isNotEmpty || fotosSalida.isNotEmpty;
    final fotos = !hayFotos
        ? null
        : EstiloInformeTomass.tarjeta(
            titulo: 'Revisión del espacio',
            etiqueta:
                '${fotosEntrada.length} de entrada · ${fotosSalida.length} de salida',
            hijo: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (fotosEntrada.isEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 8),
                    child: EstiloInformeTomass.nota(
                        'Sin fotos de entrada: el residente fue solo al espacio.'),
                  ),
                pw.Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < fotosEntrada.length; i++)
                    EstiloInformeTomass.foto(
                        fotosEntrada[i].bytes, 'Entrada ${i + 1}',
                        comentario: fotosEntrada[i].comentario,
                        ancho: 120,
                        alto: 82),
                  for (var i = 0; i < fotosSalida.length; i++)
                    EstiloInformeTomass.foto(
                        fotosSalida[i].bytes, 'Salida ${i + 1}',
                        comentario: fotosSalida[i].comentario,
                        ancho: 120,
                        alto: 82),
                ]),
              ],
            ),
          );

    // --- 5. Conformidad del residente (la única firma)
    pw.Widget? conformidad;
    if (devuelto && conGarantia && firma != null) {
      conformidad = EstiloInformeTomass.tarjeta(
        titulo: 'Conformidad del residente',
        hijo: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
                'Recibí conforme el monto devuelto de ${pesos(a.devolucion)} '
                'por concepto de garantía.',
                style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: TintaTomass.texto)),
            pw.SizedBox(height: 8),
            pw.Container(
              width: 230,
              height: 64,
              alignment: pw.Alignment.center,
              color: TintaTomass.blanco,
              child: pw.Image(pw.MemoryImage(firma), fit: pw.BoxFit.contain),
            ),
            pw.Container(width: 230, height: 0.8, color: TintaTomass.gris),
            pw.SizedBox(height: 3),
            pw.Text(
                '${a.residente}'
                '${a.devolucionEn == null ? '' : ' · ${FormatoInformeArriendos.fechaHoraOGuion(a.devolucionEn)}'}',
                style:
                    const pw.TextStyle(fontSize: 7.5, color: TintaTomass.gris)),
          ],
        ),
      );
    } else if (devuelto && conGarantia) {
      conformidad = EstiloInformeTomass.tarjeta(
        titulo: 'Conformidad del residente',
        hijo: EstiloInformeTomass.nota(
            'Este arriendo no tiene firma de conformidad registrada.'),
      );
    }

    final cuerpo = <pw.Widget>[
      datos,
      entrega,
      ?garantia,
      ?fotos,
      ?conformidad,
    ];

    doc.addPage(
      pw.MultiPage(
        pageTheme: EstiloInformeTomass.paginaTema(PdfPageFormat.a4),
        header: (ctx) => pw.Column(children: [
          EstiloInformeTomass.banda(escudo),
          pw.SizedBox(height: 14),
        ]),
        footer: EstiloInformeTomass.pie,
        build: (ctx) => [
          EstiloInformeTomass.conMargen(EstiloInformeTomass.titulo(
              'Comprobante de arriendo',
              contexto: '${a.instalacionNombre} · ${a.espacioNombre}')),
          pw.SizedBox(height: 12),
          for (final w in cuerpo)
            EstiloInformeTomass.conMargen(w, abajo: 10),
        ],
      ),
    );

    return doc.save();
  }
}
