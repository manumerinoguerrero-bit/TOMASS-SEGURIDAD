// ============================================================================
// Tomass Seguridad — Administrador · Detalle de un arriendo
// ============================================================================
// Se abre al tocar un arriendo del informe de arriendos. Muestra lo que quedó
// guardado en el sistema (quién, cuándo, llaves, garantía con la foto del
// dinero, fotos de la revisión y la firma de conformidad) y tiene el botón
// "Sacar comprobante (PDF)".
//
// Solo LEE. El guardia nunca recibe este PDF: lo saca el administrador.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../config/tema.dart';
import '../../modelos/arriendo.dart';
import '../../nucleo/errores.dart';
import '../../servicios/informe_arriendos_datos.dart';
import '../../servicios/servicio_arriendos.dart';
import '../../servicios/servicio_comprobante_arriendo.dart';
import '../arriendos/arriendos_comunes.dart';

final _fotosDetalleProvider = FutureProvider.autoDispose
    .family<List<ArriendoFoto>, String>((ref, id) {
  return ref.watch(servicioArriendosProvider).fotosDelArriendo(id);
});

final servicioComprobanteArriendoProvider =
    Provider<ServicioComprobanteArriendo>((ref) {
  return ServicioComprobanteArriendo(ref.watch(servicioArriendosProvider));
});

class PantallaDetalleArriendoAdmin extends ConsumerStatefulWidget {
  const PantallaDetalleArriendoAdmin({super.key, required this.fila});

  final FilaInformeArriendo fila;

  static Route<void> ruta(FilaInformeArriendo fila) => MaterialPageRoute<void>(
        builder: (_) => ConTemaArriendos(
            hijo: PantallaDetalleArriendoAdmin(fila: fila)),
      );

  @override
  ConsumerState<PantallaDetalleArriendoAdmin> createState() =>
      _EstadoDetalle();
}

class _EstadoDetalle extends ConsumerState<PantallaDetalleArriendoAdmin> {
  bool _armando = false;

  FilaInformeArriendo get _f => widget.fila;

  String _archivo() {
    final limpio = '${_f.espacioNombre}-${_f.residente}'
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    final dia = FormatoInformeArriendos.fecha(_f.inicio).split('/').reversed.join('-');
    return 'comprobante-arriendo-$limpio-$dia.pdf';
  }

  Future<void> _sacarComprobante() async {
    setState(() => _armando = true);
    try {
      final bytes =
          await ref.read(servicioComprobanteArriendoProvider).generar(_f);
      await Printing.sharePdf(bytes: bytes, filename: _archivo());
    } catch (falla) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'No se pudo sacar el comprobante: ${Traductor.traducir(falla).mensaje}'),
        backgroundColor: Colores.rojo,
      ));
    } finally {
      if (mounted) setState(() => _armando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final f = _f;
    final fotos = ref.watch(_fotosDetalleProvider(f.id));
    final tono = switch (f.estado) {
      'devuelto' => TonoInsignia.verde,
      'entregado' => TonoInsignia.dorado,
      'cancelado' => TonoInsignia.rojo,
      _ => TonoInsignia.neutro,
    };

    Widget dato(String k, String v, {Color? color, bool fuerte = false}) =>
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 112,
                  child: Text(k,
                      style: TextStyle(fontSize: 13.5, color: p.textoSuave))),
              Expanded(
                  child: Text(v,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: fuerte ? FontWeight.w800 : FontWeight.w600,
                          color: color ?? p.texto))),
            ],
          ),
        );

    String cuando(String? guardia, DateTime? t) {
      final g = (guardia ?? '').trim();
      final h = t == null ? '' : FormatoInformeArriendos.fechaHoraOGuion(t);
      if (g.isEmpty && h.isEmpty) return '—';
      return [if (g.isNotEmpty) g, if (h.isNotEmpty) h].join(' · ');
    }

    final conFirma = (f.devolucionFirmaRuta ?? '').isNotEmpty;
    final puedeComprobante = f.estado != 'cancelado';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle:
            p.noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        title: Text('Arriendo · ${f.espacioNombre}',
            style: TextStyle(
                fontSize: 21, fontWeight: FontWeight.w800, color: p.texto)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TarjetaArriendo(
            hijo: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(FormatoInformeArriendos.residenteYDepto(f),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: p.texto)),
                  ),
                  InsigniaArriendo(f.estadoTexto, tono: tono),
                ]),
                const SizedBox(height: 4),
                dato('Instalación', f.instalacionNombre),
                dato('Espacio', f.espacioNombre),
                dato('Ocupante', FormatoInformeArriendos.ocupanteOGuion(f)),
                dato('Horario',
                    FormatoInformeArriendos.horario(f.inicio, f.termino)),
              ],
            ),
          ),
          const Rotulo('Entrega y llaves'),
          TarjetaArriendo(
            hijo: Column(children: [
              dato('Entregó', cuando(f.entregoGuardia, f.entregaEn)),
              dato('Llaves entregadas',
                  FormatoInformeArriendos.fechaHoraOGuion(f.llavesEntregadas)),
              dato('Recibió', cuando(f.recibioGuardia, f.devolucionEn)),
              dato('Llaves devueltas',
                  FormatoInformeArriendos.fechaHoraOGuion(f.llavesDevueltas)),
            ]),
          ),
          if (f.garantia > 0) ...[
            const Rotulo('Garantía'),
            TarjetaArriendo(
              hijo: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  dato('Recibida', FormatoInformeArriendos.pesos(f.garantia),
                      fuerte: true),
                  if (f.estado == 'devuelto') ...[
                    dato(
                        'Descuento',
                        FormatoInformeArriendos.pesos(f.descuento,
                                guionSiCero: true) +
                            ((f.descuentoMotivo ?? '').trim().isEmpty
                                ? ''
                                : ' (${f.descuentoMotivo!.trim()})'),
                        color: f.descuento > 0 ? p.rojo : null),
                    dato('Devuelto', FormatoInformeArriendos.pesos(f.devolucion),
                        fuerte: true, color: p.verde),
                  ],
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: _Imagen(
                          etiqueta: 'Dinero recibido',
                          ruta: f.garantiaFotoRuta),
                    ),
                    if (f.estado == 'devuelto' && f.devolucion > 0) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Imagen(
                            etiqueta: 'Dinero devuelto',
                            ruta: f.devolucionFotoRuta),
                      ),
                    ],
                  ]),
                ],
              ),
            ),
          ],
          if (conFirma) ...[
            const Rotulo('Firma de conformidad del residente'),
            TarjetaArriendo(
              hijo: _Imagen(
                  etiqueta:
                      'Recibí conforme el monto devuelto de ${FormatoInformeArriendos.pesos(f.devolucion)}',
                  ruta: f.devolucionFirmaRuta,
                  ajuste: BoxFit.contain),
            ),
          ],
          const Rotulo('Fotos de la revisión'),
          fotos.when(
            loading: () => const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator())),
            error: (e, _) => AvisoArriendo(Traductor.traducir(e).mensaje),
            data: (lista) => lista.isEmpty
                ? Text('Sin fotos de entrada ni de salida registradas.',
                    style: TextStyle(fontSize: 14, color: p.textoSuave))
                : GridView.count(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 1.25,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (var i = 0; i < lista.length; i++)
                        CasillaFoto(
                          rutaServidor: lista[i].ruta,
                          etiqueta: [
                            lista[i].esEntrada ? 'Entrada' : 'Salida',
                            if ((lista[i].comentario ?? '').trim().isNotEmpty)
                              lista[i].comentario!.trim(),
                          ].join(' · '),
                          alerta: (lista[i].comentario ?? '').trim().isNotEmpty,
                        ),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: puedeComprobante
          ? BarraAccion(
              texto: 'Sacar comprobante (PDF)',
              icono: Icons.picture_as_pdf_rounded,
              cargando: _armando,
              alTocar: _sacarComprobante,
            )
          : null,
    );
  }
}

/// Una imagen del cajón con su rótulo.
class _Imagen extends StatelessWidget {
  const _Imagen({required this.etiqueta, required this.ruta, this.ajuste});
  final String etiqueta;
  final String? ruta;
  final BoxFit? ajuste;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: ajuste == null ? 1.5 : 2.4,
          child: ajuste == null
              ? FotoArriendo(ruta: ruta)
              : ColoredBox(
                  color: Colors.white,
                  child: FotoArriendo(ruta: ruta, ajuste: BoxFit.contain)),
        ),
        const SizedBox(height: 4),
        Text(etiqueta, style: TextStyle(fontSize: 12.5, color: p.textoSuave)),
      ],
    );
  }
}
