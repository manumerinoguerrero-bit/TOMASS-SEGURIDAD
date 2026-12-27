// ============================================================================
// Tomass Seguridad — Arriendos: registrar una entrega DIRECTA (formulario corto)
// ============================================================================
// La administración lleva sus reservas por su cuenta. Si el residente llega y
// no hay reserva cargada, el guardia registra la entrega acá: residente, depto
// y hora de término. El inicio es AHORA.
//
// Al guardar crea el arriendo (RPC arriendo_registrar_directo, migración 62) y
// cierra devolviéndolo; la lista sigue con la pantalla de entrega de siempre
// (fotos, garantía y firma), que no cambia.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/tema.dart';
import '../../modelos/arriendo.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';
import '../../servicios/servicio_arriendos.dart';
import 'arriendos_comunes.dart';

class PantallaEntregaDirectaArriendo extends ConsumerStatefulWidget {
  const PantallaEntregaDirectaArriendo({super.key, required this.espacio});

  final EspacioComun espacio;

  @override
  ConsumerState<PantallaEntregaDirectaArriendo> createState() =>
      _EstadoEntregaDirecta();
}

class _EstadoEntregaDirecta
    extends ConsumerState<PantallaEntregaDirectaArriendo> {
  final _residente = TextEditingController();
  final _depto = TextEditingController();
  late TimeOfDay _horaTermino;
  bool _enviando = false;
  String? _problema;

  @override
  void initState() {
    super.initState();
    // Por defecto, dentro de 2 horas redondeadas a los 5 minutos.
    final ahora = DateTime.now();
    final redondeada = DateTime(ahora.year, ahora.month, ahora.day, ahora.hour,
            (ahora.minute / 5).ceil() * 5)
        .add(const Duration(hours: 2));
    _horaTermino = TimeOfDay.fromDateTime(redondeada);
  }

  @override
  void dispose() {
    _residente.dispose();
    _depto.dispose();
    super.dispose();
  }

  /// La hora elegida es de hoy; si ya pasó, es de mañana (turno de noche).
  DateTime _termino(DateTime ahora) {
    var t = DateTime(ahora.year, ahora.month, ahora.day, _horaTermino.hour,
        _horaTermino.minute);
    if (!t.isAfter(ahora)) t = t.add(const Duration(days: 1));
    return t;
  }

  Future<void> _elegirHora() async {
    final h = await showTimePicker(
      context: context,
      initialTime: _horaTermino,
      helpText: 'Hora de término',
      builder: (ctx, hijo) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: hijo!,
      ),
    );
    if (h != null) setState(() => _horaTermino = h);
  }

  Future<void> _continuar() async {
    if (_residente.text.trim().isEmpty) {
      setState(() => _problema = 'Escriba el nombre del residente.');
      return;
    }
    setState(() {
      _enviando = true;
      _problema = null;
    });
    final ahora = DateTime.now();
    try {
      final arriendo = await ref.read(servicioArriendosProvider).registrarDirecto(
            espacioId: widget.espacio.id,
            residente: _residente.text,
            depto: _depto.text,
            inicio: ahora,
            termino: _termino(ahora),
          );
      if (!mounted) return;
      Navigator.of(context).pop<Arriendo>(arriendo);
    } catch (falla) {
      if (!mounted) return;
      final e = Traductor.traducir(falla);
      setState(() {
        _enviando = false;
        _problema = [e.mensaje, if (e.detalle != null) e.detalle!].join(' ');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final e = widget.espacio;
    final ahora = DateTime.now();
    final termino = _termino(ahora);
    final manana = termino.day != ahora.day;
    final hhmm =
        '${_horaTermino.hour.toString().padLeft(2, '0')}:${_horaTermino.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle:
            p.noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        title: Text('Entrega directa · ${e.nombre}',
            style: TextStyle(
                fontSize: 21, fontWeight: FontWeight.w800, color: p.texto)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            'Para cuando el residente llega y la reserva no está cargada. '
            'Después sigue con las fotos${e.requiereGarantia ? ', la garantía' : ''} y la firma.',
            style: TextStyle(fontSize: 14, color: p.textoSuave),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _residente,
            enabled: !_enviando,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(labelText: 'Nombre del residente'),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _depto,
            enabled: !_enviando,
            maxLength: 20,
            textInputAction: TextInputAction.done,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            decoration:
                const InputDecoration(labelText: 'Departamento o casa'),
          ),
          const SizedBox(height: 6),
          const Rotulo('Horario'),
          TarjetaArriendo(
            hijo: Column(children: [
              _fila(p, 'Inicio', 'Ahora · ${Formato.hora(ahora)}'),
              const Divider(height: 18),
              InkWell(
                onTap: _enviando ? null : _elegirHora,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Text('Término',
                        style: TextStyle(fontSize: 14.5, color: p.textoSuave)),
                    const Spacer(),
                    Text(manana ? '$hhmm (mañana)' : hhmm,
                        style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: p.texto)),
                    const SizedBox(width: 8),
                    Icon(Icons.schedule_rounded, color: colorPrimario(p)),
                  ]),
                ),
              ),
            ]),
          ),
          if (e.requiereGarantia) ...[
            const SizedBox(height: 10),
            TarjetaArriendo(
              hijo: _fila(p, 'Garantía en efectivo',
                  e.montoGarantia > 0 ? pesos(e.montoGarantia) : 'Según reglamento'),
            ),
          ],
          if (_problema != null) AvisoArriendo(_problema!),
        ],
      ),
      bottomNavigationBar: BarraAccion(
        texto: 'Continuar a fotos de entrada',
        cargando: _enviando,
        alTocar: _continuar,
      ),
    );
  }

  Widget _fila(Paleta p, String k, String v) => Row(children: [
        Text(k, style: TextStyle(fontSize: 14.5, color: p.textoSuave)),
        const Spacer(),
        Text(v,
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: p.texto)),
      ]);
}
