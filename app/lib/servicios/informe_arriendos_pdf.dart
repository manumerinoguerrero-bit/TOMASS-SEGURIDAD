// ============================================================================
// Tomass Seguridad — Informe de arriendos (PDF, hoja horizontal)
// ============================================================================
// Para el administrador: los arriendos de espacios comunes (quincho, sala
// multiuso, piscina, cowork) de un día, una semana o un mes, con la garantía
// recibida, los descuentos y lo devuelto, y qué guardia entregó y recibió.
//
// DISEÑO: el mismo de los demás informes de Tomass Seguridad (el de encomiendas
// con foto y firma): banda azul con el escudo, título en azul, resumen en
// tabla, tabla con encabezado azul y filas cebra, y pie con hoja x de y. Las
// piezas están en estilo_informe_tomass.dart.
//
// Con muchos arriendos va solo la TABLA; las fotos, el dinero y la firma de
// cada arriendo están en su comprobante (comprobante_arriendo_pdf.dart).
// ============================================================================

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'estilo_informe_tomass.dart';
import 'informe_arriendos_datos.dart';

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
    final escudo = await EstiloInformeTomass.leerEscudo();
    final variasInstalaciones =
        filas.map((f) => f.instalacionId).toSet().length > 1;

    // La fuente base del PDF no dibuja la raya larga: se usa '-'.
    String s(String t) => t.replaceAll('—', '-');
    pw.Widget c(String t,
            {bool negrita = false,
            pw.TextAlign alinear = pw.TextAlign.left,
            PdfColor color = TintaTomass.texto}) =>
        EstiloInformeTomass.celda(t,
            negrita: negrita, alinear: alinear, color: color);

    final columnas = <(String, pw.TableColumnWidth, pw.TextAlign)>[
      ('Horario', const pw.FlexColumnWidth(2.3), pw.TextAlign.left),
      if (variasInstalaciones)
        ('Instalación', const pw.FlexColumnWidth(2), pw.TextAlign.left),
      ('Espacio', const pw.FlexColumnWidth(1.7), pw.TextAlign.left),
      ('Residente', const pw.FlexColumnWidth(2.6), pw.TextAlign.left),
      ('Ocupante', const pw.FlexColumnWidth(2.2), pw.TextAlign.left),
      ('Llaves entr.', const pw.FlexColumnWidth(1.7), pw.TextAlign.left),
      ('Llaves dev.', const pw.FlexColumnWidth(1.7), pw.TextAlign.left),
      ('Entregó', const pw.FlexColumnWidth(2), pw.TextAlign.left),
      ('Recibió', const pw.FlexColumnWidth(2), pw.TextAlign.left),
      ('Garantía', const pw.FlexColumnWidth(1.5), pw.TextAlign.right),
      ('Descuento', const pw.FlexColumnWidth(1.7), pw.TextAlign.right),
      ('Devuelto', const pw.FlexColumnWidth(1.7), pw.TextAlign.right),
      ('Estado', const pw.FlexColumnWidth(2.0), pw.TextAlign.left),
    ];

    final filasTabla = <List<pw.Widget>>[
      for (final f in filas)
        [
          c(FormatoInformeArriendos.horario(f.inicio, f.termino)),
          if (variasInstalaciones) c(f.instalacionNombre),
          c(f.espacioNombre),
          c(FormatoInformeArriendos.residenteYDepto(f)),
          c(s(FormatoInformeArriendos.ocupanteOGuion(f))),
          c(s(FormatoInformeArriendos.fechaHoraOGuion(f.llavesEntregadas))),
          c(s(FormatoInformeArriendos.fechaHoraOGuion(f.llavesDevueltas))),
          c(f.entregoGuardia ?? '-'),
          c(f.recibioGuardia ?? '-'),
          c(FormatoInformeArriendos.pesos(f.garantia, guionSiCero: true),
              alinear: pw.TextAlign.right),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              c(FormatoInformeArriendos.pesos(f.descuento, guionSiCero: true),
                  alinear: pw.TextAlign.right,
                  color: f.descuento > 0 ? TintaTomass.rojo : TintaTomass.texto),
              if ((f.descuentoMotivo ?? '').trim().isNotEmpty)
                pw.Text(f.descuentoMotivo!.trim(),
                    textAlign: pw.TextAlign.right,
                    style: const pw.TextStyle(
                        fontSize: 6.5, color: TintaTomass.gris)),
            ],
          ),
          c(FormatoInformeArriendos.pesos(f.devolucion, guionSiCero: true),
              alinear: pw.TextAlign.right),
          c(f.estadoTexto,
              negrita: true,
              color: f.cancelado ? TintaTomass.gris : TintaTomass.texto),
        ],
    ];

    final contexto = [
      espacio == null ? instalacion : '$instalacion · $espacio',
      periodo.rangoExacto,
    ].join(' · ');

    doc.addPage(
      pw.MultiPage(
        pageTheme: EstiloInformeTomass.paginaTema(PdfPageFormat.a4.landscape),
        header: (ctx) => pw.Column(children: [
          EstiloInformeTomass.banda(escudo),
          pw.SizedBox(height: 14),
        ]),
        footer: EstiloInformeTomass.pie,
        build: (ctx) => [
          EstiloInformeTomass.conMargen(EstiloInformeTomass.titulo(
              'Informe ${periodo.etiquetaTipo.toLowerCase()} de arriendos',
              contexto: contexto)),
          pw.SizedBox(height: 4),
          EstiloInformeTomass.conMargen(pw.Text(periodo.titulo,
              style: const pw.TextStyle(
                  fontSize: 9.5, color: TintaTomass.gris))),
          pw.SizedBox(height: 10),

          // ---- Resumen
          EstiloInformeTomass.conMargen(EstiloInformeTomass.tabla(
            encabezados: const [
              'Arriendos',
              'Garantías recibidas',
              'Descuentos por daños',
              'Total devuelto a residentes',
            ],
            alinear: const [
              pw.TextAlign.left,
              pw.TextAlign.right,
              pw.TextAlign.right,
              pw.TextAlign.right,
            ],
            anchos: const {
              0: pw.FlexColumnWidth(2),
              1: pw.FlexColumnWidth(2),
              2: pw.FlexColumnWidth(2),
              3: pw.FlexColumnWidth(2.4),
            },
            filas: [
              [
                c('${totales.cantidad}'
                    '${totales.cancelados > 0 ? '  (+${totales.cancelados} cancelados, no se suman)' : ''}',
                    negrita: true),
                c(FormatoInformeArriendos.pesos(totales.garantias),
                    negrita: true, alinear: pw.TextAlign.right),
                c(FormatoInformeArriendos.pesos(totales.descuentos),
                    negrita: true,
                    alinear: pw.TextAlign.right,
                    color: totales.descuentos > 0
                        ? TintaTomass.rojo
                        : TintaTomass.texto),
                c(FormatoInformeArriendos.pesos(totales.devuelto),
                    negrita: true, alinear: pw.TextAlign.right),
              ],
            ],
          )),
          pw.SizedBox(height: 8),
          EstiloInformeTomass.conMargen(EstiloInformeTomass.nota(
              'Montos en pesos chilenos. Las fotos del dinero y del espacio y la '
              'firma del residente de cada arriendo están en su comprobante '
              '(informe de arriendos, tocar el arriendo, "Sacar comprobante").')),
          pw.SizedBox(height: 16),

          // ---- Detalle
          EstiloInformeTomass.conMargen(pw.Text('Arriendos del período',
              style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                  color: TintaTomass.azul))),
          pw.SizedBox(height: 6),
          if (filas.isEmpty)
            EstiloInformeTomass.conMargen(pw.Text(
                'No hay arriendos en este período.',
                style:
                    const pw.TextStyle(fontSize: 10, color: TintaTomass.gris)))
          else
            EstiloInformeTomass.conMargen(EstiloInformeTomass.tabla(
              encabezados: [for (final k in columnas) k.$1],
              alinear: [for (final k in columnas) k.$3],
              anchos: {
                for (var i = 0; i < columnas.length; i++) i: columnas[i].$2,
              },
              filas: filasTabla,
            )),
        ],
      ),
    );

    return doc.save();
  }
}
