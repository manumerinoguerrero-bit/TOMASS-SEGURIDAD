// ============================================================================
// Tomass Seguridad — Estilo común de los PDF "de Tomass" (informes del panel)
// ============================================================================
// Las piezas visuales del informe de encomiendas con foto y firma que sacan el
// panel y la app del administrador, reunidas para que otros PDF se vean IGUAL:
//
//   * Banda azul marino de punta a punta con el ESCUDO real, "TOMASS
//     SEGURIDAD" y "Panel de administración" (se repite en cada hoja).
//   * Título de la sección en azul y, a la derecha, el contexto en gris.
//   * Tablas con encabezado azul, filas cebra y fila TOTAL celeste.
//   * Tarjetas con borde fino y banda azul con el título.
//   * Pie "Generado el … · Tomass Seguridad Privada" y "Página x de y".
//
// Archivo NUEVO: no modifica el informe de encomiendas ni ningún otro informe
// (se copió el estilo, no se importó de ellos).
// ============================================================================

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../nucleo/formato.dart';

class TintaTomass {
  const TintaTomass._();
  static const azul = PdfColor.fromInt(0xFF0D2B5E);
  static const texto = PdfColor.fromInt(0xFF222222);
  static const gris = PdfColor.fromInt(0xFF6B7280);
  static const linea = PdfColor.fromInt(0xFFDCDFE6);
  static const cebra = PdfColor.fromInt(0xFFF5F5F5);
  static const total = PdfColor.fromInt(0xFFEBEDF5);
  static const fondoFoto = PdfColor.fromInt(0xFFF4F5F6);
  static const blanco = PdfColor.fromInt(0xFFFFFFFF);
  static const rojo = PdfColor.fromInt(0xFFC0392B);
  static const verde = PdfColor.fromInt(0xFF1E7B45);
}

/// Margen lateral del contenido (la banda azul sí llega de borde a borde).
const double margenTomass = 31;

class EstiloInformeTomass {
  const EstiloInformeTomass._();

  /// El escudo de la empresa. Si no está, el PDF sale igual sin él.
  static Future<Uint8List?> leerEscudo() async {
    try {
      final datos = await rootBundle.load('assets/imagenes/logo.png');
      return datos.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Formato de página de un informe: sin margen (la banda va de borde a borde;
  /// el contenido se separa con [margenTomass]).
  static pw.PageTheme paginaTema(PdfPageFormat formato) => pw.PageTheme(
        pageFormat: formato,
        margin: pw.EdgeInsets.zero,
      );

  /// Banda azul con el escudo (cada hoja).
  static pw.Widget banda(Uint8List? escudo,
      {String subtitulo = 'Panel de administración'}) {
    return pw.Container(
      width: double.infinity,
      height: 68,
      color: TintaTomass.azul,
      padding: const pw.EdgeInsets.symmetric(horizontal: margenTomass),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          if (escudo != null)
            pw.Container(
              width: 40,
              height: 46,
              margin: const pw.EdgeInsets.only(right: 14),
              child: pw.Image(pw.MemoryImage(escudo), fit: pw.BoxFit.contain),
            ),
          pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('TOMASS SEGURIDAD',
                  style: pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      color: TintaTomass.blanco)),
              pw.SizedBox(height: 2),
              pw.Text(subtitulo,
                  style: const pw.TextStyle(
                      fontSize: 8, color: TintaTomass.blanco)),
            ],
          ),
        ],
      ),
    );
  }

  /// Envuelve un widget con el margen lateral del contenido.
  static pw.Widget conMargen(pw.Widget hijo, {double abajo = 0}) => pw.Padding(
        padding: pw.EdgeInsets.fromLTRB(margenTomass, 0, margenTomass, abajo),
        child: hijo,
      );

  /// "Informe de arriendos" en azul a la izquierda y el contexto en gris a la
  /// derecha.
  static pw.Widget titulo(String texto, {String? contexto}) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(texto,
            style: pw.TextStyle(
                fontSize: 15,
                fontWeight: pw.FontWeight.bold,
                color: TintaTomass.azul)),
        if (contexto != null)
          pw.Flexible(
            child: pw.Padding(
              padding: const pw.EdgeInsets.only(left: 16),
              child: pw.Text(contexto,
                  textAlign: pw.TextAlign.right,
                  style: const pw.TextStyle(
                      fontSize: 8, color: TintaTomass.gris)),
            ),
          ),
      ],
    );
  }

  /// Texto chico en gris (notas explicativas bajo una tabla).
  static pw.Widget nota(String texto) => pw.Text(texto,
      style: const pw.TextStyle(
          fontSize: 8, color: TintaTomass.gris, lineSpacing: 2));

  /// Pie de cada hoja.
  static pw.Widget pie(pw.Context ctx) => pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(margenTomass, 8, margenTomass, 18),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
                'Generado el ${Formato.fechaYHora(DateTime.now())} · '
                'Tomass Seguridad Privada',
                style: const pw.TextStyle(
                    fontSize: 7, color: TintaTomass.gris)),
            pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}',
                style: const pw.TextStyle(
                    fontSize: 7, color: TintaTomass.gris)),
          ],
        ),
      );

  // ------------------------------------------------------------------ tablas
  /// Tabla de encabezado azul y filas cebra. [alinear] da la alineación de cada
  /// columna. [filaTotal] (opcional) va al final en celeste y negrita.
  static pw.Widget tabla({
    required List<String> encabezados,
    required List<List<pw.Widget>> filas,
    required Map<int, pw.TableColumnWidth> anchos,
    List<pw.TextAlign>? alinear,
    List<pw.Widget>? filaTotal,
    double fuente = 8,
  }) {
    pw.TextAlign al(int i) =>
        (alinear != null && i < alinear.length) ? alinear[i] : pw.TextAlign.left;

    pw.Widget pad(pw.Widget w) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: w);

    return pw.Table(
      columnWidths: anchos,
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: TintaTomass.azul),
          children: [
            for (var i = 0; i < encabezados.length; i++)
              pad(pw.Text(encabezados[i],
                  textAlign: al(i),
                  style: pw.TextStyle(
                      fontSize: fuente + 0.5,
                      fontWeight: pw.FontWeight.bold,
                      color: TintaTomass.blanco))),
          ],
        ),
        for (var r = 0; r < filas.length; r++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
                color: r.isOdd ? TintaTomass.blanco : TintaTomass.cebra),
            children: [for (final c in filas[r]) pad(c)],
          ),
        if (filaTotal != null)
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: TintaTomass.total),
            children: [for (final c in filaTotal) pad(c)],
          ),
      ],
    );
  }

  /// Texto de una celda.
  static pw.Widget celda(String t,
          {bool negrita = false,
          pw.TextAlign alinear = pw.TextAlign.left,
          PdfColor color = TintaTomass.texto,
          double fuente = 8}) =>
      pw.Text(t,
          textAlign: alinear,
          style: pw.TextStyle(
              fontSize: fuente,
              color: color,
              fontWeight: negrita ? pw.FontWeight.bold : pw.FontWeight.normal));

  // ---------------------------------------------------------------- tarjetas
  /// Tarjeta con banda azul de título (y una etiqueta a la derecha).
  static pw.Widget tarjeta({
    required String titulo,
    String? etiqueta,
    required pw.Widget hijo,
  }) {
    // Inseparable: la tarjeta entera pasa a la hoja siguiente si no cabe (no se
    // parte con el borde cortado).
    return pw.Inseparable(
        child: pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: TintaTomass.linea, width: 0.8),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: const pw.BoxDecoration(
              color: TintaTomass.azul,
              borderRadius: pw.BorderRadius.only(
                topLeft: pw.Radius.circular(4),
                topRight: pw.Radius.circular(4),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(titulo,
                      maxLines: 1,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(
                          fontSize: 10,
                          fontWeight: pw.FontWeight.bold,
                          color: TintaTomass.blanco)),
                ),
                if (etiqueta != null)
                  pw.Text(etiqueta.toUpperCase(),
                      style: const pw.TextStyle(
                          fontSize: 7.5, color: TintaTomass.blanco)),
              ],
            ),
          ),
          pw.Padding(padding: const pw.EdgeInsets.all(12), child: hijo),
        ],
      ),
    ));
  }

  /// "Residente:  Ana Rojas" (rótulo gris en negrita + valor).
  static pw.Widget dato(String rotulo, String valor,
      {bool fuerte = false, PdfColor color = TintaTomass.texto}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2.2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
              width: 92,
              child: pw.Text('$rotulo:',
                  style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: TintaTomass.gris))),
          pw.Expanded(
              child: pw.Text(valor,
                  style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight:
                          fuerte ? pw.FontWeight.bold : pw.FontWeight.normal,
                      color: color))),
        ],
      ),
    );
  }

  /// Una foto con su rótulo debajo (y un comentario en rojo si lo hay). Si no
  /// hay imagen, un recuadro gris con [textoVacio].
  static pw.Widget foto(Uint8List? bytes, String rotulo,
      {String? comentario,
      double ancho = 150,
      double alto = 100,
      String textoVacio = 'sin foto',
      pw.BoxFit ajuste = pw.BoxFit.cover}) {
    return pw.SizedBox(
      width: ancho,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: ancho,
            height: alto,
            alignment: pw.Alignment.center,
            decoration: const pw.BoxDecoration(color: TintaTomass.fondoFoto),
            child: bytes == null
                ? pw.Text(textoVacio,
                    style: const pw.TextStyle(
                        fontSize: 7, color: TintaTomass.gris))
                : pw.Image(pw.MemoryImage(bytes),
                    fit: ajuste, width: ancho, height: alto),
          ),
          pw.SizedBox(height: 2),
          pw.Text(rotulo,
              style: const pw.TextStyle(fontSize: 7, color: TintaTomass.gris)),
          if (comentario != null && comentario.trim().isNotEmpty)
            pw.Text(comentario.trim(),
                style: const pw.TextStyle(
                    fontSize: 7.5, color: TintaTomass.rojo)),
        ],
      ),
    );
  }
}
