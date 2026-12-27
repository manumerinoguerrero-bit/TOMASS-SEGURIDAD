// ============================================================================
// Tomass Seguridad — Arriendos: ENTREGA del espacio (pantalla 2)
// ============================================================================
// Pasos (la garantía solo aparece en quincho y sala multiuso):
//   1. Residente, horario y ¿QUIÉN OCUPARÁ el espacio? (por defecto el
//      residente). Fotos del lugar OPCIONALES (0 a 6): el residente va solo
//      al espacio, el guardia no lo acompaña en la entrega.
//   2. Garantía en efectivo: monto (prellenado) + foto del dinero
//   3. Firma del residente + "Entregué las llaves" (obligatorio)
//      →  "Entregar y generar PDF"
//
// Orden al confirmar (si algo falla se puede reintentar sin repetir lo ya
// hecho): subir fotos → registrarlas → subir dinero y firma → RPC
// arriendo_entregar_v2 → PDF.
// Sin conexión NO se puede entregar (ver servicio_arriendos.dart).
// ============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import 'package:signature/signature.dart';

import '../../config/tema.dart';
import '../../estado/proveedores.dart';
import '../../modelos/arriendo.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';
import '../../servicios/servicio_arriendos.dart';
import 'arriendo_pdf.dart';
import 'arriendos_comunes.dart';

const int _maxFotos = 6;

class _FotoLocal {
  _FotoLocal(this.archivo);
  File archivo;
  String comentario = '';
  String? ruta; // ya subida
  bool registrada = false; // ya anotada en arriendo_fotos
}

class PantallaEntregaArriendo extends ConsumerStatefulWidget {
  const PantallaEntregaArriendo(
      {super.key,
      required this.arriendo,
      required this.espacio,
      this.esDirecta = false});

  final Arriendo arriendo;
  final EspacioComun espacio;

  /// true solo cuando el guardia acaba de crear el registro con "Entrega
  /// directa": entonces puede anularlo (botón "Cancelar registro" o al salir
  /// con atrás sin terminar). Las reservas de la administración no cambian.
  final bool esDirecta;

  @override
  ConsumerState<PantallaEntregaArriendo> createState() => _EstadoEntrega();
}

class _EstadoEntrega extends ConsumerState<PantallaEntregaArriendo> {
  int _paso = 0;
  final List<_FotoLocal> _fotos = [];
  late final TextEditingController _monto = TextEditingController(
      text: widget.espacio.montoGarantia > 0
          ? widget.espacio.montoGarantia.round().toString()
          : '');
  final _nota = TextEditingController();
  final SignatureController _firma = nuevaFirma();
  File? _fotoDinero;
  String? _rutaDinero;
  bool _conforme = false;
  bool _llaves = false;
  late final TextEditingController _ocupante =
      TextEditingController(text: widget.arriendo.residenteNombre);
  bool _enviando = false;
  String? _problema;

  bool get _conGarantia => widget.espacio.requiereGarantia;
  int get _totalPasos => _conGarantia ? 3 : 2;

  // Paso lógico: 0 ocupante (+ fotos opcionales), 1 garantía (si aplica),
  // último: firma y llaves.
  String get _clavePaso => switch (_paso) {
        0 => 'residente',
        1 => _conGarantia ? 'garantia' : 'firma',
        _ => 'firma',
      };

  int get _montoInt => int.tryParse(_monto.text.trim()) ?? 0;

  @override
  void dispose() {
    _monto.dispose();
    _ocupante.dispose();
    _nota.dispose();
    _firma.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- fotos
  Future<File?> _sacar() async {
    try {
      return await ref.read(servicioFotosProvider).sacarFoto();
    } catch (falla) {
      if (mounted) setState(() => _problema = Traductor.traducir(falla).mensaje);
      return null;
    }
  }

  Future<void> _agregarFoto() async {
    if (_fotos.length >= _maxFotos) return;
    final f = await _sacar();
    if (f != null && mounted) {
      setState(() {
        _fotos.add(_FotoLocal(f));
        _problema = null;
      });
    }
  }

  Future<void> _editarFoto(int i) async {
    final foto = _fotos[i];
    final ctl = TextEditingController(text: foto.comentario);
    final accion = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Foto ${i + 1}'),
        content: TextField(
          controller: ctl,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              labelText: 'Comentario (opcional)',
              hintText: 'Ej: mancha en el mesón'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'quitar'),
              child: const Text('Quitar foto')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'repetir'),
              child: const Text('Repetir')),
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
    if (accion == 'quitar') {
      setState(() => _fotos.removeAt(i));
    } else if (accion == 'repetir') {
      final nueva = await _sacar();
      if (nueva != null && mounted) {
        setState(() {
          foto.archivo = nueva;
          foto.ruta = null;
          foto.registrada = false;
          foto.comentario = texto;
        });
      }
    } else {
      setState(() => foto.comentario = texto);
    }
  }

  Future<void> _fotoDelDinero() async {
    final f = await _sacar();
    if (f != null && mounted) {
      setState(() {
        _fotoDinero = f;
        _rutaDinero = null;
        _problema = null;
      });
    }
  }

  // ---------------------------------------------------------------- pasos
  String? _validarPaso() {
    switch (_clavePaso) {
      case 'residente':
        if (_ocupante.text.trim().isEmpty) {
          return 'Escriba quién ocupará el espacio.';
        }
      case 'garantia':
        if (_montoInt <= 0) return 'Escriba el monto de la garantía recibida.';
        if (_fotoDinero == null) {
          return 'Falta la foto del dinero recibido.';
        }
      case 'firma':
        if (_firma.isEmpty) return 'Falta la firma del residente.';
        if (!_conforme) return 'Marque que el residente recibe el espacio.';
        if (!_llaves) return 'Confirme la entrega de las llaves.';
    }
    return null;
  }

  void _siguiente() {
    final error = _validarPaso();
    if (error != null) {
      setState(() => _problema = error);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _problema = null;
      _paso++;
    });
  }

  // ---------------------------------------------------------------- anular
  /// Anula el registro directo (mejor esfuerzo). Devuelve true si quedó anulado.
  /// Si falla (red, ya entregado…) avisa y deja el arriendo como está: seguirá
  /// visible en la lista para terminarlo.
  Future<bool> _anularRegistro() async {
    final mensajero = ScaffoldMessenger.of(context);
    try {
      await ref.read(servicioArriendosProvider).anularDirecto(widget.arriendo.id);
      mensajero.showSnackBar(const SnackBar(
          content: Text('Registro cancelado. El horario quedó libre.')));
      return true;
    } catch (falla) {
      final e = Traductor.traducir(falla);
      mensajero.showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          content: Text('No se pudo cancelar el registro: ${e.mensaje} '
              'Quedó pendiente en la lista; puede terminarlo o cancelarlo después.')));
      return false;
    }
  }

  Future<void> _cancelarRegistro() async {
    final p = paletaDe(context);
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.fondo,
        surfaceTintColor: Colors.transparent,
        title: Text('¿Cancelar este registro?',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w800, color: p.texto)),
        content: Text(
            style: TextStyle(fontSize: 15.5, color: p.texto),
            'Se anula la entrega de ${widget.espacio.nombre} a '
            '${widget.arriendo.residenteNombre} y el horario queda libre. '
            'Las fotos ya tomadas quedan guardadas como respaldo.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Volver')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sí, cancelar registro')),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;
    final navegador = Navigator.of(context);
    setState(() => _enviando = true);
    final ok = await _anularRegistro();
    if (!mounted) return;
    if (ok) {
      navegador.pop(false);
    } else {
      setState(() => _enviando = false);
    }
  }

  /// Atrás en el primer paso de una entrega directa: anular automáticamente.
  Future<void> _salirAnulando() async {
    final navegador = Navigator.of(context);
    setState(() => _enviando = true);
    await _anularRegistro();
    if (!mounted) return;
    navegador.pop(false);
  }

  // ---------------------------------------------------------------- enviar
  Future<void> _entregar() async {
    final error = _validarPaso();
    if (error != null) {
      setState(() => _problema = error);
      return;
    }
    final servicio = ref.read(servicioArriendosProvider);
    final a = widget.arriendo;
    final instalacion = a.instalacionId;
    final perfil = ref.read(perfilProvider).valueOrNull;
    final mensajero = ScaffoldMessenger.of(context);
    final navegador = Navigator.of(context);

    setState(() {
      _enviando = true;
      _problema = null;
    });

    try {
      // 1) Fotos de entrada: subir y anotar (solo las que falten).
      for (final f in _fotos) {
        f.ruta ??= await servicio.subirArchivo(
            archivo: f.archivo,
            instalacionId: instalacion,
            arriendoId: a.id,
            etiqueta: 'entrada');
        if (!f.registrada) {
          await servicio.registrarFoto(
              arriendoId: a.id,
              momento: 'entrada',
              ruta: f.ruta!,
              comentario: f.comentario);
          f.registrada = true;
        }
      }

      // 2) Dinero y firma.
      if (_conGarantia && _rutaDinero == null) {
        _rutaDinero = await servicio.subirArchivo(
            archivo: _fotoDinero!,
            instalacionId: instalacion,
            arriendoId: a.id,
            etiqueta: 'garantia');
      }
      final archivoFirma = await firmaAArchivo(_firma, 'firma_entrega');
      final rutaFirma = await servicio.subirArchivo(
          archivo: archivoFirma,
          instalacionId: instalacion,
          arriendoId: a.id,
          etiqueta: 'firma-entrega');

      // 3) La entrega en sí.
      await servicio.entregar(
        arriendoId: a.id,
        garantiaMonto: _conGarantia ? _montoInt : 0,
        garantiaFotoRuta: _conGarantia ? _rutaDinero : null,
        firmaRuta: rutaFirma,
        nota: _nota.text,
        ocupante: _ocupante.text,
        llaves: _llaves,
      );

      // 4) PDF (si falla, la entrega ya quedó registrada igual).
      var pdfOk = true;
      try {
        final pdf = await ArriendoPdf.armar(
          esDevolucion: false,
          instalacion: perfil?.nombreCondominio ?? '',
          espacio: widget.espacio,
          arriendo: a,
          guardia: perfil?.nombreCompleto ?? '',
          fotosEntrada: [
            for (final f in _fotos)
              FotoParaPdf(
                  bytes: await f.archivo.readAsBytes(),
                  comentario: f.comentario),
          ],
          garantiaMonto: _conGarantia ? _montoInt : 0,
          fotoDinero: _fotoDinero == null ? null : await _fotoDinero!.readAsBytes(),
          firma: await archivoFirma.readAsBytes(),
          nota: _nota.text,
          ocupante: _ocupante.text.trim(),
          llavesEn: DateTime.now(),
        );
        await Printing.sharePdf(
            bytes: pdf,
            filename:
                'entrega-${widget.espacio.nombre.toLowerCase().replaceAll(' ', '-')}-'
                '${a.inicio.toIso8601String().substring(0, 10)}.pdf');
      } catch (_) {
        pdfOk = false;
      }

      mensajero.showSnackBar(SnackBar(
        content: Text(pdfOk
            ? '${widget.espacio.nombre} entregado a ${a.residenteNombre}.'
            : 'Entrega registrada. No se pudo generar el PDF; puede '
                'volver a verlo desde el panel.'),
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
    final ultimo = _paso == _totalPasos - 1;
    final titulos = _conGarantia
        ? ['Ocupante y horario', 'Garantía', 'Firma y llaves']
        : ['Ocupante y horario', 'Firma y llaves'];

    final textoBoton = switch (_clavePaso) {
      'residente' => _conGarantia ? 'Continuar a garantía' : 'Continuar a firma',
      'garantia' => 'Continuar a firma',
      _ => 'Entregar y generar PDF',
    };

    return PopScope(
      canPop: _paso == 0 && !_enviando && !widget.esDirecta,
      onPopInvokedWithResult: (salio, _) {
        if (salio || _enviando) return;
        if (_paso > 0) {
          setState(() {
            _paso--;
            _problema = null;
          });
        } else if (widget.esDirecta) {
          _salirAnulando();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: p.fondo,
          foregroundColor: p.texto,
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
          systemOverlayStyle:
              p.noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          title: Text('Entrega · ${widget.espacio.nombre}',
              style: TextStyle(
                  fontSize: 21, fontWeight: FontWeight.w800, color: p.texto)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            AvancePasos(
                actual: _paso + 1,
                total: _totalPasos,
                titulo: titulos[_paso]),
            const SizedBox(height: 14),
            switch (_clavePaso) {
              'residente' => _pasoResidente(p),
              'garantia' => _pasoGarantia(p),
              _ => _pasoFirma(p),
            },
            if (_problema != null) AvisoArriendo(_problema!),
            if (widget.esDirecta && !_enviando)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Center(
                  child: TextButton.icon(
                    onPressed: _cancelarRegistro,
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Cancelar registro'),
                    style: TextButton.styleFrom(
                        foregroundColor: p.noche
                            ? const Color(0xFFFF8A80)
                            : const Color(0xFFB3261E),
                        textStyle: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(
                                fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: BarraAccion(
          texto: textoBoton,
          icono: ultimo ? Icons.picture_as_pdf_outlined : null,
          verde: ultimo,
          cargando: _enviando,
          alTocar: ultimo ? _entregar : _siguiente,
        ),
      ),
    );
  }

  Widget _dato(Paleta p, String k, String v, {bool fuerte = false, Color? color}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(k, style: TextStyle(fontSize: 14.5, color: p.textoSuave)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(v,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: fuerte ? FontWeight.w800 : FontWeight.w600,
                      color: color ?? p.texto)),
            ),
          ],
        ),
      );

  Widget _pasoResidente(Paleta p) {
    final a = widget.arriendo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TarjetaArriendo(
          hijo: Column(children: [
            _dato(p, 'Espacio', widget.espacio.nombre, fuerte: true),
            _dato(p, 'Residente', a.residenteNombre, fuerte: true),
            if (a.depto != null && a.depto!.isNotEmpty)
              _dato(p, 'Departamento', a.depto!),
            _dato(p, 'Fecha', Formato.diaCompleto(a.inicio)),
            _dato(p, 'Horario',
                '${Formato.hora(a.inicio)} a ${Formato.hora(a.termino)}'),
            if (_conGarantia)
              _dato(p, 'Garantía',
                  '${pesos(widget.espacio.montoGarantia)} en efectivo'),
          ]),
        ),
        const SizedBox(height: 10),
        Text(
          'Confirme con el residente que sus datos y horario son los de la '
          'reserva. Si algo no coincide, avise a la administración: el guardia '
          'no modifica reservas.',
          style: TextStyle(fontSize: 13.5, color: p.textoSuave),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _ocupante,
          maxLength: 120,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
              labelText: '¿Quién ocupará el espacio?',
              helperText: 'Por defecto, el residente.'),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _nota,
          maxLength: 300,
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              labelText: 'Observación de la entrega (opcional)'),
        ),
        const SizedBox(height: 8),
        const Rotulo('Fotos del lugar (opcional)'),
        _pasoFotos(p),
      ],
    );
  }

  Widget _pasoFotos(Paleta p) {
    final puedeAgregar = _fotos.length < _maxFotos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.25,
          children: [
            for (var i = 0; i < _fotos.length; i++)
              CasillaFoto(
                archivo: _fotos[i].archivo,
                etiqueta: _fotos[i].comentario.trim().isEmpty
                    ? 'Foto ${i + 1}'
                    : _fotos[i].comentario.trim(),
                alerta: _fotos[i].comentario.trim().isNotEmpty,
                alTocar: _enviando ? null : () => _editarFoto(i),
              ),
            if (puedeAgregar)
              CasillaFoto(alTocar: _enviando ? null : _agregarFoto),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'Opcional: el residente va solo al espacio. '
          '${_fotos.length} de máximo $_maxFotos fotos.'
          '\nToque una foto para comentarla (daños, manchas) o repetirla.',
          style: TextStyle(fontSize: 13.5, color: p.textoSuave),
        ),
      ],
    );
  }

  Widget _pasoGarantia(Paleta p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TarjetaArriendo(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          hijo: Column(
            children: [
              Text('Monto de la garantía recibida',
                  style: TextStyle(fontSize: 14, color: p.textoSuave)),
              const SizedBox(height: 4),
              TextField(
                controller: _monto,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.center,
                onChanged: (_) => setState(() {}),
                style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                    color: p.noche ? Colores.primarioNoche : Colores.grafito),
                decoration: const InputDecoration(
                  prefixText: '\$ ',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
              ),
              Text(
                'Efectivo. Se devuelve al recibir el espacio sin daños.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: p.textoSuave),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Rotulo('Foto del dinero recibido'),
        CasillaFoto(
          archivo: _fotoDinero,
          etiqueta: _fotoDinero == null ? null : 'Billetes ${pesos(_montoInt)}',
          aspecto: 2.0,
          textoVacio: 'Sacar foto del dinero',
          alTocar: _enviando ? null : _fotoDelDinero,
        ),
        if (_fotoDinero != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _enviando ? null : _fotoDelDinero,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Volver a tomar'),
              style: TextButton.styleFrom(foregroundColor: colorPrimario(p)),
            ),
          ),
      ],
    );
  }

  Widget _pasoFirma(Paleta p) {
    final a = widget.arriendo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TarjetaArriendo(
          hijo: Column(children: [
            _dato(p, 'Espacio', widget.espacio.nombre),
            _dato(p, 'Residente', a.residenteYDepto),
            _dato(p, 'Ocupará', _ocupante.text.trim(), fuerte: true),
            _dato(p, 'Horario',
                '${Formato.hora(a.inicio)} a ${Formato.hora(a.termino)}'),
            if (_conGarantia)
              _dato(p, 'Garantía', '${pesos(_montoInt)} en efectivo',
                  fuerte: true,
                  color: p.noche ? Colores.primarioNoche : Colores.grafito),
            _dato(p, 'Fotos del lugar', _fotos.isEmpty ? 'Sin fotos' : '${_fotos.length}'),
          ]),
        ),
        const Rotulo('Firma digital del residente'),
        RecuadroFirma(
          controlador: _firma,
          alBorrar: _enviando ? null : () => setState(() => _firma.clear()),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _conforme,
          onChanged: _enviando ? null : (v) => setState(() => _conforme = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
              'Recibo el espacio (${widget.espacio.nombre}) en el estado '
              'indicado.',
              style: TextStyle(fontSize: 14.5, color: p.texto)),
        ),
        const SizedBox(height: 6),
        CasillaLlaves(
          valor: _llaves,
          texto: 'Entregué las llaves',
          alCambiar: _enviando ? null : (v) => setState(() => _llaves = v),
        ),
      ],
    );
  }
}

