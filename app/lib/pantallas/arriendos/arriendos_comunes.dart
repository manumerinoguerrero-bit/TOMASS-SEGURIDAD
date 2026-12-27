// ============================================================================
// Tomass Seguridad — Arriendos: piezas visuales compartidas
// ============================================================================
// Tema día/noche, botones grandes, tarjetas, foto con etiqueta y recuadro de
// firma. Solo usa lo que ya existe (config/tema.dart y los providers de
// modo visual); no cambia nada de eso.
// ============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:signature/signature.dart';

import '../../config/tema.dart';
import '../../estado/modo_visual.dart';
import '../../servicios/servicio_arriendos.dart';

/// Envuelve una pantalla de arriendos con el tema de día o de noche que el
/// guardia eligió (las pantallas se abren por encima del menú, así que
/// necesitan su propio tema).
class ConTemaArriendos extends ConsumerWidget {
  const ConTemaArriendos({super.key, required this.hijo});

  final Widget hijo;

  static final ThemeData _dia = Tema.claro();
  static final ThemeData _noche = Tema.noche();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final noche = ref.watch(esNocheProvider);
    final tema = noche ? _noche : _dia;
    // Las pantallas rediseñadas usan fondo blanco (día) / casi negro (noche),
    // igual que la paleta del menú del guardia.
    return Theme(
      data: tema.copyWith(
        scaffoldBackgroundColor: noche ? Colores.fondoNoche : Colors.white,
      ),
      child: hijo,
    );
  }
}

/// La paleta (colores) del tema que rodea a [context].
Paleta paletaDe(BuildContext context) => Paleta.de(context);

/// Color del botón principal: azul marino de día, azul claro de noche.
Color colorPrimario(Paleta p) => p.noche ? Colores.primarioNoche : Colores.grafito;
Color textoSobrePrimario(Paleta p) =>
    p.noche ? const Color(0xFF04111A) : Colors.white;

// ----------------------------------------------------------------------------
// Barra de abajo con el botón grande
// ----------------------------------------------------------------------------
class BarraAccion extends StatelessWidget {
  const BarraAccion({
    super.key,
    required this.texto,
    required this.alTocar,
    this.icono,
    this.verde = false,
    this.cargando = false,
  });

  final String texto;
  final VoidCallback? alTocar;
  final IconData? icono;

  /// Verde = acción final (entregar / cerrar).
  final bool verde;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final fondo = verde ? p.verde : colorPrimario(p);
    final letra = verde
        ? (p.noche ? const Color(0xFF04140B) : Colors.white)
        : textoSobrePrimario(p);
    return Container(
      decoration: BoxDecoration(
        color: p.fondo,
        border: Border(top: BorderSide(color: p.linea)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          width: double.infinity,
          child: ElevatedButton(
            onPressed: (alTocar == null || cargando) ? null : alTocar,
            style: ElevatedButton.styleFrom(
              backgroundColor: fondo,
              foregroundColor: letra,
              disabledBackgroundColor: p.linea,
              disabledForegroundColor: p.textoSuave,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Medidas.redondeoChico)),
              textStyle: GoogleFonts.inter(
                  fontSize: 17, fontWeight: FontWeight.w800),
            ),
            child: cargando
                ? SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.6, color: letra),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icono != null) ...[
                        Icon(icono, size: 22),
                        const SizedBox(width: 10),
                      ],
                      Flexible(child: Text(texto, textAlign: TextAlign.center)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------
// Tarjeta, insignias y rótulos
// ----------------------------------------------------------------------------
class TarjetaArriendo extends StatelessWidget {
  const TarjetaArriendo({
    super.key,
    required this.hijo,
    this.borde,
    this.fondo,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget hijo;
  final Color? borde;
  final Color? fondo;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: fondo ?? p.superficie,
        borderRadius: BorderRadius.circular(Medidas.redondeo),
        border: Border.all(color: borde ?? p.linea, width: borde == null ? 1 : 1.6),
      ),
      child: hijo,
    );
  }
}

enum TonoInsignia { verde, rojo, dorado, neutro }

class InsigniaArriendo extends StatelessWidget {
  const InsigniaArriendo(this.texto,
      {super.key, required this.tono, this.punto = false});

  final String texto;
  final TonoInsignia tono;
  final bool punto;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final base = switch (tono) {
      TonoInsignia.verde => p.verde,
      TonoInsignia.rojo => p.rojo,
      TonoInsignia.dorado =>
        p.noche ? Colores.doradoNoche : Colores.doradoOscuro,
      TonoInsignia.neutro => p.textoSuave,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: base.withValues(alpha: p.noche ? 0.18 : 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (punto) ...[
            Icon(Icons.circle, size: 8, color: base),
            const SizedBox(width: 6),
          ],
          Text(texto,
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w800, color: base)),
        ],
      ),
    );
  }
}

class Rotulo extends StatelessWidget {
  const Rotulo(this.texto, {super.key});
  final String texto;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Text(texto,
          style: TextStyle(
              fontSize: 13.5, fontWeight: FontWeight.w700, color: p.textoSuave)),
    );
  }
}

/// "Paso 2 de 4 · Fotos de entrada" con la barra de avance.
class AvancePasos extends StatelessWidget {
  const AvancePasos({super.key, required this.actual, required this.total, required this.titulo});

  final int actual; // desde 1
  final int total;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 1; i <= total; i++)
              Expanded(
                child: Container(
                  height: 6,
                  margin: EdgeInsets.only(right: i == total ? 0 : 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: i < actual
                        ? colorPrimario(p)
                        : i == actual
                            ? (p.noche ? Colores.doradoNoche : Colores.dorado)
                            : p.linea,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text.rich(TextSpan(children: [
          TextSpan(
              text: 'Paso $actual de $total · ',
              style: TextStyle(color: p.textoSuave)),
          TextSpan(
              text: titulo,
              style: TextStyle(color: p.texto, fontWeight: FontWeight.w800)),
        ], style: const TextStyle(fontSize: 14.5))),
      ],
    );
  }
}

// ----------------------------------------------------------------------------
// Fotos
// ----------------------------------------------------------------------------

/// Una foto del cajón privado "arriendos" (se pide un enlace temporal).
class FotoArriendo extends ConsumerWidget {
  const FotoArriendo(
      {super.key,
      required this.ruta,
      this.redondeo = 12,
      this.ajuste = BoxFit.cover});

  final String? ruta;
  final double redondeo;

  /// cover para fotos; contain para firmas (que no se recorten).
  final BoxFit ajuste;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = paletaDe(context);
    Widget marcador(IconData i) => ColoredBox(
          color: p.superficieElevada,
          child: Center(child: Icon(i, size: 26, color: p.textoSuave)),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(redondeo),
      child: (ruta == null || ruta!.isEmpty)
          ? marcador(Icons.photo_camera_outlined)
          : FutureBuilder<String?>(
              future: ref.read(servicioArriendosProvider).enlaceTemporal(ruta),
              builder: (_, s) {
                final url = s.data;
                if (s.connectionState == ConnectionState.waiting) {
                  return marcador(Icons.hourglass_empty_rounded);
                }
                if (url == null) {
                  return marcador(Icons.image_not_supported_outlined);
                }
                return Image.network(url,
                    fit: ajuste,
                    errorBuilder: (_, __, ___) =>
                        marcador(Icons.image_not_supported_outlined));
              },
            ),
    );
  }
}

/// Casilla de foto: archivo local, foto del servidor o "Agregar foto".
class CasillaFoto extends StatelessWidget {
  const CasillaFoto({
    super.key,
    this.archivo,
    this.rutaServidor,
    this.etiqueta,
    this.alerta = false,
    this.resaltada = false,
    this.alTocar,
    this.aspecto = 1.25,
    this.textoVacio = 'Agregar foto',
  });

  final File? archivo;
  final String? rutaServidor;
  final String? etiqueta;

  /// Tiene un comentario / daño marcado: borde de aviso.
  final bool alerta;
  final bool resaltada;
  final VoidCallback? alTocar;
  final double aspecto;
  final String textoVacio;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final vacia = archivo == null && rutaServidor == null;
    final borde = alerta ? p.rojo : p.linea;
    Widget contenido;
    if (archivo != null) {
      contenido = Image.file(archivo!, fit: BoxFit.cover);
    } else if (rutaServidor != null) {
      contenido = FotoArriendo(ruta: rutaServidor, redondeo: 0);
    } else {
      contenido = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_camera_outlined,
                size: 30, color: colorPrimario(p)),
            const SizedBox(height: 6),
            Text(textoVacio,
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: colorPrimario(p))),
          ],
        ),
      );
    }
    return Semantics(
      button: alTocar != null,
      label: etiqueta ?? textoVacio,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: AspectRatio(
          aspectRatio: aspecto,
          child: Container(
            decoration: BoxDecoration(
              color: p.superficie,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: vacia ? colorPrimario(p) : borde,
                width: (alerta || vacia) ? 1.8 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                contenido,
                if (etiqueta != null && !vacia)
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: 6,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(etiqueta!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                if (alerta)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                          color: p.naranja, shape: BoxShape.circle),
                      child: const Icon(Icons.priority_high_rounded,
                          size: 15, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------
// Firma
// ----------------------------------------------------------------------------
class RecuadroFirma extends StatelessWidget {
  const RecuadroFirma({
    super.key,
    required this.controlador,
    this.alto = 170,
    this.alBorrar,
  });

  final SignatureController controlador;
  final double alto;
  final VoidCallback? alBorrar;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return Container(
      decoration: BoxDecoration(
        // La firma se exporta SIEMPRE negra sobre blanco (queda igual en el
        // PDF), así que el recuadro es blanco también de noche.
        color: Colors.white,
        borderRadius: BorderRadius.circular(Medidas.redondeo),
        border: Border.all(color: colorPrimario(p), width: 1.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Signature(
            controller: controlador,
            height: alto,
            backgroundColor: Colors.white,
          ),
          Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Firme con el dedo dentro del recuadro',
                      style: TextStyle(
                          fontSize: 12.5, color: Color(0xFF4B5563))),
                ),
                TextButton.icon(
                  onPressed: alBorrar,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Borrar'),
                  style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF4B5563),
                      minimumSize: const Size(0, 44)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Guarda la firma como PNG negro sobre blanco en un archivo temporal.
Future<File> firmaAArchivo(SignatureController c, String nombre) async {
  final bytes = await c.toPngBytes();
  if (bytes == null) throw StateError('No se pudo guardar la firma.');
  final f = File(
      '${Directory.systemTemp.path}/${nombre}_${DateTime.now().millisecondsSinceEpoch}.png');
  await f.writeAsBytes(bytes);
  return f;
}

SignatureController nuevaFirma() => SignatureController(
      penStrokeWidth: 3.4,
      penColor: const Color(0xFF0F172A),
      exportBackgroundColor: Colors.white,
    );

/// Mensaje de error / aviso dentro de la pantalla.
class AvisoArriendo extends StatelessWidget {
  const AvisoArriendo(this.texto, {super.key, this.malo = true});
  final String texto;
  final bool malo;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final c = malo ? p.rojo : p.naranja;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, color: c, size: 20),
          const SizedBox(width: 8),
          Expanded(
              child: Text(texto,
                  style: TextStyle(
                      color: p.texto,
                      fontSize: 14,
                      fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}


/// Casilla grande y bien visible para la constancia de llaves.
class CasillaLlaves extends StatelessWidget {
  const CasillaLlaves(
      {super.key,
      required this.valor, required this.texto, required this.alCambiar});
  final bool valor;
  final String texto;
  final ValueChanged<bool>? alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final color = p.noche ? Colores.primarioNoche : Colores.grafito;
    return Material(
      color: valor ? color.withValues(alpha: 0.14) : Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: color, width: valor ? 2.5 : 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alCambiar == null ? null : () => alCambiar!(!valor),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: Row(children: [
            Icon(valor ? Icons.check_box : Icons.check_box_outline_blank,
                size: 34, color: color),
            const SizedBox(width: 12),
            Icon(Icons.vpn_key_outlined, size: 26, color: p.texto),
            const SizedBox(width: 8),
            Expanded(
                child: Text(texto,
                    style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: p.texto))),
          ]),
        ),
      ),
    );
  }
}

/// Confirmación grande al terminar una entrega o una devolución: el guardia ve
/// con claridad que quedó guardado en el sistema (no se genera ningún PDF) y
/// vuelve a la lista al tocar el botón.
Future<void> mostrarGuardadoEnSistema(
  BuildContext context, {
  required String titulo,
  required String detalle,
}) {
  final p = paletaDe(context);
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.fondo,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeo)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          Icon(Icons.check_circle_rounded, size: 76, color: p.verde),
          const SizedBox(height: 12),
          Text(titulo,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 21, fontWeight: FontWeight.w900, color: p.texto)),
          const SizedBox(height: 8),
          Text(detalle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.5, color: p.textoSuave)),
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton(
            onPressed: () => Navigator.pop(ctx),
            style: FilledButton.styleFrom(
              backgroundColor: p.verde,
              foregroundColor: p.noche ? const Color(0xFF04140B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Medidas.redondeoChico)),
              textStyle:
                  GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            child: const Text('Volver a la lista'),
          ),
        ),
      ],
    ),
  );
}
