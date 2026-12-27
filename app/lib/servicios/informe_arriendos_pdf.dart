// ============================================================================
// Tomass Seguridad — Informe de arriendos (PDF, hoja horizontal)
// ============================================================================
// Para el administrador: los arriendos de espacios comunes (quincho, sala
// multiuso, piscina, cowork) de un día, una semana o un mes, con la garantía
// recibida, los descuentos y lo devuelto, y qué guardia entregó y recibió.
//
// Mismo estilo que los otros informes (encabezado grafito con el escudo).
// Archivo nuevo y aditivo.
// ============================================================================

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'informe_arriendos_datos.dart';

class _Tinta {
  static const grafito = PdfColor.fromInt(0xFF1C1E24);
  static const gris = PdfColor.fromInt(0xFF6B6F78);
  static const grisClaro = PdfColor.fromInt(0xFFE2E4E8);
  static const fondoFila = PdfColor.fromInt(0xFFF4F5F6);
  static const naranja = PdfColor.fromInt(0xFFEF6C00);
  static const rojo = PdfColor.fromInt(0xFFC0392B);
  static const blanco = PdfColor.fromInt(0xFFFFFFFF);
}

class InformeArriendosPdf {
  const InformeArriendosPdf._();

  static Future<Uint8List> armar({
    required PeriodoInforme periodo,
    required String instalacion,
    required List<FilaInformeArriendo> filas,
    required TotalesInforme totales,
    String? espacio,
  }) async {
    final doc = pw.Document(
      title: 'Informe de arriendos - ${periodo.titulo}',
      author: 'Tomass Seguridad Privada',
    );
    final escudo = await _leerEscudo();
    final variasInstalaciones =
        filas.map((f) => f.instalacionId).toSet().length > 1;

    pw.Widget celda(String t,
            {bool negrita = false,
            pw.TextAlign alinear = pw.TextAlign.left,
            PdfColor color = _Tinta.grafito}) =>
        pw.Text(t,
            textAlign: alinear,
            style: pw.TextStyle(
                fontSize: 8,
                color: color,
                fontWeight: negrita ? pw.FontWeight.bold : pw.FontWeight.normal));

    final encabezados = <String>[
      'Horario',
      if (variasInstalaciones) 'Instalación',
      'Espacio',
      'Residente',
      'Ocupante',
      'Llaves entr.',
      'Llaves dev.',
      'Entregó',
      'Recibió',
      'Garantía',
      'Descuento',
      'Devuelto',
      'Estado',
    ];

    final anchos = <int, pw.TableColumnWidth>{};
    var c = 0;
    anchos[c++] = const pw.FlexColumnWidth(2.6);
    if (variasInstalaciones) anchos[c++] = const pw.FlexColumnWidth(2);
    anchos[c++] = const pw.FlexColumnWidth(1.7);
    anchos[c++] = const pw.FlexColumnWidth(2.6);
    anchos[c++] = const pw.FlexColumnWidth(2.2);
    anchos[c++] = const pw.FlexColumnWidth(1.9);
    anchos[c++] = const pw.FlexColumnWidth(1.9);
    anchos[c++] = const pw.FlexColumnWidth(2);
    anchos[c++] = const pw.FlexColumnWidth(2);
    anchos[c++] = const pw.FlexColumnWidth(1.3);
    anchos[c++] = const pw.FlexColumnWidth(1.7);
    anchos[c++] = const pw.FlexColumnWidth(1.3);
    anchos[c++] = const pw.FlexColumnWidth(1.5);

    final filasTabla = <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _Tinta.grafito),
        children: [
          for (var i = 0; i < encabezados.length; i++)
            pw.Padding(
              padding: const pw.EdgeInsets.all(5),
              child: celda(encabezados[i],
                  negrita: true,
                  color: _Tinta.blanco,
                  alinear: _esMonto(encabezados[i])
                      ? pw.TextAlign.right
                      : pw.TextAlign.left),
            ),
        ],
      ),
      for (var i = 0; i < filas.length; i++)
        pw.TableRow(
          decoration: pw.BoxDecoration(
              color: i.isOdd ? _Tinta.fondoFila : _Tinta.blanco),
          children: [
            _pad(celda(FormatoInformeArriendos.horario(
                filas[i].inicio, filas[i].termino))),
            if (variasInstalaciones) _pad(celda(filas[i].instalacionNombre)),
            _pad(celda(filas[i].espacioNombre)),
            _pad(celda(FormatoInformeArriendos.residenteYDepto(filas[i]))),
            // La fuente base del PDF no dibuja la raya larga: se usa '-'.
            _pad(celda(FormatoInformeArriendos.ocupanteOGuion(filas[i])
                .replaceAll('—', '-'))),
            _pad(celda(FormatoInformeArriendos.fechaHoraOGuion(
                    filas[i].llavesEntregadas)
                .replaceAll('—', '-'))),
            _pad(celda(FormatoInformeArriendos.fechaHoraOGuion(
                    filas[i].llavesDevueltas)
                .replaceAll('—', '-'))),
            _pad(celda(filas[i].entregoGuardia ?? '-')),
            _pad(celda(filas[i].recibioGuardia ?? '-')),
            _pad(celda(
                FormatoInformeArriendos.pesos(filas[i].garantia,
                    guionSiCero: true),
                alinear: pw.TextAlign.right)),
            _pad(pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                celda(
                    FormatoInformeArriendos.pesos(filas[i].descuento,
                        guionSiCero: true),
                    alinear: pw.TextAlign.right,
                    color: filas[i].descuento > 0 ? _Tinta.rojo : _Tinta.grafito),
                if ((filas[i].descuentoMotivo ?? '').trim().isNotEmpty)
                  pw.Text(filas[i].descuentoMotivo!.trim(),
                      textAlign: pw.TextAlign.right,
                      style: const pw.TextStyle(
                          fontSize: 6.5, color: _Tinta.gris)),
              ],
            )),
            _pad(celda(
                FormatoInformeArriendos.pesos(filas[i].devolucion,
                    guionSiCero: true),
                alinear: pw.TextAlign.right)),
            _pad(celda(filas[i].estadoTexto,
                negrita: true,
                color: filas[i].cancelado ? _Tinta.gris : _Tinta.grafito)),
          ],
        ),
    ];

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        header: (ctx) => ctx.pageNumber == 1
            ? _encabezado(escudo, periodo, instalacion, espacio)
            : pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Text(
                    'Informe de arriendos - ${periodo.titulo} - $instalacion',
                    style: const pw.TextStyle(fontSize: 9, color: _Tinta.gris)),
              ),
        footer: (ctx) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 8),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                  'Tomass Seguridad Privada · Montos en pesos chilenos · '
                  'Cancelados no se suman',
                  style: const pw.TextStyle(fontSize: 7.5, color: _Tinta.gris)),
              pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}',
                  style: const pw.TextStyle(fontSize: 7.5, color: _Tinta.gris)),
            ],
          ),
        ),
        build: (ctx) => [
          pw.SizedBox(height: 10),
          pw.Row(children: [
            _cuadro('${totales.cantidad}', 'arriendos'
                '${totales.cancelados > 0 ? '\n(+${totales.cancelados} cancelados)' : ''}'),
            pw.SizedBox(width: 8),
            _cuadro(FormatoInformeArriendos.pesos(totales.garantias),
                'garantías recibidas'),
            pw.SizedBox(width: 8),
            _cuadro(FormatoInformeArriendos.pesos(totales.descuentos),
                'descuentos por daños',
                tinta: totales.descuentos > 0 ? _Tinta.rojo : _Tinta.grafito),
            pw.SizedBox(width: 8),
            _cuadro(FormatoInformeArriendos.pesos(totales.devuelto),
                'total devuelto a residentes'),
          ]),
          pw.SizedBox(height: 12),
          if (filas.isEmpty)
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(18),
              decoration:
                  pw.BoxDecoration(border: pw.Border.all(color: _Tinta.grisClaro)),
              child: pw.Text('No hay arriendos en este período.',
                  style: const pw.TextStyle(fontSize: 10, color: _Tinta.gris)),
            )
          else
            pw.Table(
              columnWidths: anchos,
              border: const pw.TableBorder(
                bottom: pw.BorderSide(color: _Tinta.grisClaro),
                horizontalInside: pw.BorderSide(color: _Tinta.grisClaro),
              ),
              children: filasTabla,
            ),
        ],
      ),
    );

    return doc.save();
  }

  static bool _esMonto(String t) =>
      t == 'Garantía' || t == 'Descuento' || t == 'Devuelto';

  static pw.Widget _pad(pw.Widget w) =>
      pw.Padding(padding: const pw.EdgeInsets.all(5), child: w);

  static pw.Widget _encabezado(Uint8List? escudo, PeriodoInforme periodo,
      String instalacion, String? espacio) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: const pw.BoxDecoration(color: _Tinta.grafito),
      child: pw.Row(children: [
        if (escudo != null)
          pw.Container(
            width: 38,
            height: 44,
            margin: const pw.EdgeInsets.only(right: 14),
            child: pw.Image(pw.MemoryImage(escudo), fit: pw.BoxFit.contain),
          ),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('TOMASS SEGURIDAD',
                  style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                      color: _Tinta.blanco,
                      letterSpacing: 1.2)),
              pw.SizedBox(height: 2),
              pw.Text('INFORME ${periodo.etiquetaTipo.toUpperCase()} DE ARRIENDOS',
                  style: const pw.TextStyle(
                      fontSize: 8, color: _Tinta.grisClaro, letterSpacing: 1.6)),
              pw.SizedBox(height: 7),
              pw.Text(
                  espacio == null ? instalacion : '$instalacion · $espacio',
                  style: pw.TextStyle(
                      fontSize: 12.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _Tinta.blanco)),
              pw.Text(periodo.titulo,
                  style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: _Tinta.naranja)),
              pw.Text(periodo.rangoExacto,
                  style: const pw.TextStyle(
                      fontSize: 8.5, color: _Tinta.grisClaro)),
            ],
          ),
        ),
      ]),
    );
  }

  static pw.Widget _cuadro(String numero, String etiqueta,
      {PdfColor tinta = _Tinta.grafito}) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        decoration:
            pw.BoxDecoration(border: pw.Border.all(color: _Tinta.grisClaro)),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(numero,
                style: pw.TextStyle(
                    fontSize: 18, fontWeight: pw.FontWeight.bold, color: tinta)),
            pw.Text(etiqueta,
                style: const pw.TextStyle(
                    fontSize: 7.5, color: _Tinta.gris, lineSpacing: 1.5)),
          ],
        ),
      ),
    );
  }

  static Future<Uint8List?> _leerEscudo() async {
    try {
      final datos = await rootBundle.load('assets/imagenes/logo.png');
      return datos.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}
