// ============================================================================
// Tomass Seguridad — Arriendos: DEVOLUCIÓN del espacio (pantalla 3)
// ============================================================================
// Una sola pantalla con scroll:
//   * Las fotos de entrada junto a las nuevas de salida (mismo lugar, mismo
//     orden), con comentario opcional si hay daños.
//   * El guardia ACOMPAÑA al residente a revisar cómo entrega el espacio y saca
//     las fotos de respaldo (limpio y aseado). Mínimo 1 a 2 fotos.
//   * Constancia "Recibí las llaves" (obligatoria).
//   * Descuento por daños con su motivo (solo donde hay garantía).
//   * "Garantía a devolver" = garantía − descuento, calculada en vivo.
//   * Foto del dinero entregado y firma de recibido  →  "Cerrar arriendo".
//
// Al confirmar: subir fotos de salida → registrarlas → subir dinero y firma →
// RPC arriendo_devolver_v2 → PDF. Si algo falla se reintenta sin repetir lo
// ya hecho. Sin conexión NO se puede cerrar (ver servicio_arriendos.dart).
// ============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:signature/signature.dart';

import '../../estado/proveedores.dart';
import '../../modelos/arriendo.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';
import '../../servicios/servicio_arriendos.dart';
import 'arriendo_pdf.dart';
import 'arriendos_comunes.dart';

const int _maxExtras = 6;

final _fotosDelArriendoProvider = FutureProvider.autoDispose
    .family<List<ArriendoFoto>, String>((ref, arriendoId) {
  return ref.watch(servicioArriendosProvider).fotosDelArriendo(arriendoId);
});

class _Salida {
  _Salida(this.archivo);
  File archivo;
  String comentario = '';
  String? ruta;
  bool registrada = false;
}

class PantallaDevolucionArriendo extends ConsumerStatefulWidget {
  const PantallaDevolucionArriendo(
      {super.key, required this.arriendo, required this.espacio});

  final Arriendo arriendo;
  final EspacioComun espacio;

  @override
  ConsumerState<PantallaDevolucionArriendo> createState() => _EstadoDevolucion();
}

class _EstadoDevolucion extends ConsumerState<PantallaDevolucionArriendo> {
  // Una casilla de salida por cada foto de entrada (mismo orden) + extras.
  final Map<int, _Salida> _porEntrada = {};
  final List<_Salida> _extras = [];
  final _descuento = TextEditingController();
  final _motivo = TextEditingController();
  final SignatureController _firma = nuevaFirma();
  File? _fotoDinero;
  String? _rutaDinero;
  bool _llaves = false;
  bool _enviando = false;
  String? _problema;

  num get _garantia => widget.arriendo.garantiaMonto;
  bool get _conGarantia => _garantia > 0;
  int get _descuentoInt {
    final d = int.tryParse(_descuento.text.trim()) ?? 0;
    return d > _garantia ? _garantia.round() : d;
  }

  int get _aDevolver => (_garantia - _descuentoInt).round().clamp(0, 1 << 31);

  @override
  void dispose() {
    _descuento.dispose();
    _motivo.dispose();
    _firma.dispose();
    super.dispose();
  }

  Future<File?> _sacar() async {
    try {
      return await ref.read(servicioFotosProvider).sacarFoto();
    } catch (falla) {
      if (mounted) setState(() => _problema = Traductor.traducir(falla).mensaje);
      return null;
    }
  }

  Future<void> _comentar(_Salida s, String titulo) async {
    final ctl = TextEditingController(text: s.comentario);
    final accion = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: ctl,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              labelText: 'Comentario (daños, suciedad…)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'repetir'),
              child: const Text('Repetir foto')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'guardar'),
              child: const Text('Guardar')),
        ],
      ),
    );
    final texto = ctl.text;
    // (No se hace dispose: el diálogo todavía se está cerrando y seguiría
    // usando el controlador; sin oyentes, el recolector lo limpia solo.)
    if (accion == null || !mounted) return;
    if (accion == 'repetir') {
      final nueva = await _sacar();
      if (nueva != null && mounted) {
        setState(() {
          s.archivo = nueva;
          s.ruta = null;
          s.registrada = false;
          s.comentario = texto;
        });
      }
    } else {
      setState(() => s.comentario = texto);
    }
  }

  Future<void> _tomarSalida(int indice) async {
    final existente = _porEntrada[indice];
    if (existente != null) return _comentar(existente, 'Foto de salida ${indice + 1}');
    final f = await _sacar();
    if (f != null && mounted) setState(() => _porEntrada[indice] = _Salida(f));
  }

  Future<void> _agregarExtra() async {
    final f = await _sacar();
    if (f != null && mounted) setState(() => _extras.add(_Salida(f)));
  }

  Future<void> _fotoDelDinero() async {
    final f = await _sacar();
    if (f != null && mounted) {
      setState(() {
        _fotoDinero = f;
        _rutaDinero = null;
      });
    }
  }

  int _salidasTomadas() => _porEntrada.length + _extras.length;

  String? _validar(int entradas) {
    // Sin fotos de entrada (el residente va solo al espacio): al menos 2 de
    // salida. Con fotos de entrada: una por cada una, hasta 2.
    final requeridas = entradas == 0 ? 2 : (entradas < 2 ? entradas : 2);
    if (_salidasTomadas() < requeridas) {
      return 'Faltan fotos de salida: saque al menos $requeridas '
          '(${_salidasTomadas()} de $requeridas).';
    }
    if (_conGarantia && _descuentoInt > 0 && _motivo.text.trim().isEmpty) {
      return 'Escriba el motivo del descuento.';
    }
    if (_conGarantia && _aDevolver > 0 && _fotoDinero == null) {
      return 'Falta la foto del dinero entregado.';
    }
    if (_firma.isEmpty) return 'Falta la firma de recibido.';
    if (!_llaves) return 'Confirme que recibió las llaves.';
    return null;
  }

  Future<void> _cerrar(List<ArriendoFoto> entradas) async {
    final error = _validar(entradas.length);
    if (error != null) {
      setState(() => _problema = error);
      return;
    }
    final servicio = ref.read(servicioArriendosProvider);
    final a = widget.arriendo;
    final perfil = ref.read(perfilProvider).valueOrNull;
    final mensajero = ScaffoldMessenger.of(context);
    final navegador = Navigator.of(context);

    setState(() {
      _enviando = true;
      _problema = null;
    });

    try {
      // 1) Fotos de salida.
      final todas = [..._porEntrada.values, ..._extras];
      for (final s in todas) {
        s.ruta ??= await servicio.subirArchivo(
            archivo: s.archivo,
            instalacionId: a.instalacionId,
            arriendoId: a.id,
            etiqueta: 'salida');
        if (!s.registrada) {
          await servicio.registrarFoto(
              arriendoId: a.id,
              momento: 'salida',
              ruta: s.ruta!,
              comentario: s.comentario);
          s.registrada = true;
        }
      }

      // 2) Dinero (solo si se devuelve algo) y firma.
      final devuelve = _conGarantia && _aDevolver > 0;
      if (devuelve && _rutaDinero == null) {
        _rutaDinero = await servicio.subirArchivo(
            archivo: _fotoDinero!,
            instalacionId: a.instalacionId,
            arriendoId: a.id,
            etiqueta: 'devolucion');
      }
      final archivoFirma = await firmaAArchivo(_firma, 'firma_devolucion');
      final rutaFirma = await servicio.subirArchivo(
          archivo: archivoFirma,
          instalacionId: a.instalacionId,
          arriendoId: a.id,
          etiqueta: 'firma-devolucion');

      // 3) Cerrar el arriendo. El servidor calcula el reintegro oficial.
      final reintegro = await servicio.devolver(
        arriendoId: a.id,
        descuentoMonto: _conGarantia ? _descuentoInt : 0,
        descuentoMotivo: _conGarantia ? _motivo.text : null,
        devolucionFotoRuta: devuelve ? _rutaDinero : null,
        firmaRuta: rutaFirma,
        llaves: _llaves,
      );

      // 4) PDF (si falla, el cierre ya quedó registrado igual).
      var pdfOk = true;
      try {
        final fotosEntrada = <FotoParaPdf>[
          for (final e in entradas)
            FotoParaPdf(
                bytes: await servicio.bytesParaPdf(e.ruta),
                comentario: e.comentario),
        ];
        final fotosSalida = <FotoParaPdf>[
          for (var i = 0; i < entradas.length; i++)
            _porEntrada[i] == null
                ? const FotoParaPdf()
                : FotoParaPdf(
                    bytes: await _porEntrada[i]!.archivo.readAsBytes(),
                    comentario: _porEntrada[i]!.comentario),
          for (final s in _extras)
            FotoParaPdf(
                bytes: await s.archivo.readAsBytes(), comentario: s.comentario),
        ];
        final pdf = await ArriendoPdf.armar(
          esDevolucion: true,
          instalacion: perfil?.nombreCondominio ?? '',
          espacio: widget.espacio,
          arriendo: a,
          guardia: perfil?.nombreCompleto ?? '',
          fotosEntrada: fotosEntrada,
          fotosSalida: fotosSalida,
          garantiaMonto: _garantia,
          fotoDinero: _fotoDinero == null ? null : await _fotoDinero!.readAsBytes(),
          firma: await archivoFirma.readAsBytes(),
          descuentoMonto: _descuentoInt,
          descuentoMotivo: _motivo.text,
          reintegro: reintegro,
          llavesEn: DateTime.now(),
        );
        await Printing.sharePdf(
            bytes: pdf,
            filename:
                'devolucion-${widget.espacio.nombre.toLowerCase().replaceAll(' ', '-')}-'
                '${a.inicio.toIso8601String().substring(0, 10)}.pdf');
      } catch (_) {
        pdfOk = false;
      }

      mensajero.showSnackBar(SnackBar(
        content: Text(pdfOk
            ? 'Arriendo cerrado.'
                '${_conGarantia ? ' Garantía devuelta: ${pesos(reintegro)}.' : ''}'
            : 'Arriendo cerrado. No se pudo generar el PDF.'),
      ));
      navegador.pop(true);
    } catch (falla) {
      if (!mounted) return;
      final e = Traductor.traducir(falla);
      setState(() {
        _enviando = false;
        _problema = [e.mensaje, if (e.detalle != null) e.detalle!].join(' ');
      });
    }
  }

  // ---------------------------------------------------------------- vista
  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final a = widget.arriendo;
    final fotos = ref.watch(_fotosDelArriendoProvider(a.id));
    final entradas =
        (fotos.valueOrNull ?? const <ArriendoFoto>[]).where((f) => f.esEntrada).toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle:
            p.noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        title: Text('Devolución · ${widget.espacio.nombre}',
            style: TextStyle(
                fontSize: 21, fontWeight: FontWeight.w800, color: p.texto)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          // ---- Quién arrendó
          TarjetaArriendo(
            hijo: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.residenteYDepto,
                          style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: p.texto)),
                      const SizedBox(height: 2),
                      Text(
                          '${Formato.diaYMes(a.inicio)} · '
                          '${Formato.hora(a.inicio)} a ${Formato.hora(a.termino)}',
                          style: TextStyle(fontSize: 14, color: p.textoSuave)),
                    ],
                  ),
                ),
                if (_conGarantia)
                  InsigniaArriendo('Garantía ${pesos(_garantia)}',
                      tono: TonoInsignia.dorado),
              ],
            ),
          ),
          const Rotulo('Revisión con el residente: fotos de salida'),
          if (fotos.isLoading)
            const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()))
          else if (fotos.hasError)
            AvisoArriendo(Traductor.traducir(fotos.error!).mensaje)
          else ...[
            for (var i = 0; i < entradas.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: CasillaFoto(
                        rutaServidor: entradas[i].ruta,
                        etiqueta: (entradas[i].comentario ?? '').trim().isEmpty
                            ? 'Entrada ${i + 1}'
                            : 'Entrada · ${entradas[i].comentario!.trim()}',
                        aspecto: 1.45,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CasillaFoto(
                        archivo: _porEntrada[i]?.archivo,
                        etiqueta: (_porEntrada[i]?.comentario ?? '').trim().isEmpty
                            ? 'Salida ${i + 1}'
                            : 'Salida · ${_porEntrada[i]!.comentario.trim()}',
                        alerta: (_porEntrada[i]?.comentario ?? '').trim().isNotEmpty,
                        aspecto: 1.45,
                        textoVacio: 'Foto de salida',
                        alTocar: _enviando ? null : () => _tomarSalida(i),
                      ),
                    ),
                  ],
                ),
              ),
            if (entradas.isEmpty)
              Text('Sin fotos de entrada (el residente fue solo al espacio). '
                  'Acompáñelo a revisar y saque al menos 2 fotos de cómo lo entrega.',
                  style: TextStyle(fontSize: 14, color: p.textoSuave)),
            // Fotos de salida extra (algo que no estaba en las de entrada).
            if (_extras.isNotEmpty)
              GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.45,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < _extras.length; i++)
                    CasillaFoto(
                      archivo: _extras[i].archivo,
                      etiqueta: _extras[i].comentario.trim().isEmpty
                          ? 'Salida extra ${i + 1}'
                          : _extras[i].comentario.trim(),
                      alerta: _extras[i].comentario.trim().isNotEmpty,
                      alTocar: _enviando
                          ? null
                          : () => _comentar(_extras[i], 'Salida extra ${i + 1}'),
                    ),
                ],
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: (_enviando || _extras.length >= _maxExtras)
                    ? null
                    : _agregarExtra,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Agregar otra foto de salida'),
                style: TextButton.styleFrom(foregroundColor: colorPrimario(p)),
              ),
            ),
            Text(
              'Acompañe al residente a revisar: saque fotos de que quedó limpio y aseado. '
              'Toque una foto para comentarla si hay daños o suciedad.',
              style: TextStyle(fontSize: 13, color: p.textoSuave),
            ),
          ],

          // ---- Descuento y garantía
          if (_conGarantia) ...[
            const SizedBox(height: 14),
            const Rotulo('Descuento por daños (si corresponde)'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _descuento,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800),
                    decoration: const InputDecoration(
                        labelText: 'Monto', prefixText: '\$ '),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _motivo,
                    maxLength: 200,
                    onChanged: (_) => setState(() {}),
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        labelText: 'Motivo del descuento'),
                  ),
                ),
              ],
            ),
            if (_descuentoInt > 0)
              TarjetaArriendo(
                borde: p.rojo,
                fondo: p.rojo.withValues(alpha: p.noche ? 0.14 : 0.08),
                hijo: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: p.rojo),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                          _motivo.text.trim().isEmpty
                              ? 'Descuento por daños'
                              : _motivo.text.trim(),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.texto)),
                    ),
                    Text('-${pesos(_descuentoInt)}',
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: p.rojo)),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            TarjetaArriendo(
              borde: p.verde,
              fondo: p.verde.withValues(alpha: p.noche ? 0.14 : 0.08),
              hijo: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'Garantía ${pesos(_garantia)} − descuento ${pesos(_descuentoInt)}',
                      style: TextStyle(fontSize: 14.5, color: p.texto)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Garantía a devolver',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: p.verde)),
                      ),
                      Text(pesos(_aDevolver),
                          style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w900,
                              color: p.verde)),
                    ],
                  ),
                ],
              ),
            ),
            if (_aDevolver > 0) ...[
              const Rotulo('Dinero entregado (foto)'),
              CasillaFoto(
                archivo: _fotoDinero,
                etiqueta: _fotoDinero == null
                    ? null
                    : 'Billetes ${pesos(_aDevolver)}',
                aspecto: 2.0,
                textoVacio: 'Sacar foto del dinero',
                alTocar: _enviando ? null : _fotoDelDinero,
              ),
            ],
          ],

          // ---- Firma
          const Rotulo('Firma de recibido'),
          RecuadroFirma(
            controlador: _firma,
            alBorrar: _enviando ? null : () => setState(() => _firma.clear()),
          ),
          const SizedBox(height: 12),
          CasillaLlaves(
            valor: _llaves,
            texto: 'Recibí las llaves',
            alCambiar: _enviando ? null : (v) => setState(() => _llaves = v),
          ),
          if (_problema != null) AvisoArriendo(_problema!),
        ],
      ),
      bottomNavigationBar: BarraAccion(
        texto: 'Cerrar arriendo',
        icono: Icons.lock_outline_rounded,
        cargando: _enviando,
        alTocar: fotos.isLoading ? null : () => _cerrar(entradas),
      ),
    );
  }
}
