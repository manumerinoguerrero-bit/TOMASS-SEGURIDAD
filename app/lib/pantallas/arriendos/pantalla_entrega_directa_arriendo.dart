// ============================================================================
// Tomass Seguridad — Arriendos: registrar un arriendo (formulario del guardia)
// ============================================================================
// La administración lleva sus reservas y pagos por su cuenta y avisa a la
// garita por correo, muchas veces con días de anticipación. Tomass solo
// REGISTRA. El guardia anota acá: espacio, residente, depto, FECHA y hora de
// inicio y de término, y elige:
//
//   · "Registrar y entregar ahora"  → solo si es hoy y el inicio ya llegó:
//     crea el registro y sigue con la entrega (fotos, garantía y llaves).
//   · "Guardar registro para después" → lo deja anotado (estado reservado) y
//     vuelve a la lista; el día que corresponda se entrega desde ahí.
//
// Crea el arriendo con la RPC arriendo_registrar_directo (migración 62).
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../config/tema.dart';
import '../../modelos/arriendo.dart';
import '../../nucleo/errores.dart';
import '../../servicios/servicio_arriendos.dart';
import 'arriendos_comunes.dart';
import 'buscador_residente_arriendo.dart';

/// Lo que devuelve el formulario a la lista.
class ResultadoRegistroArriendo {
  const ResultadoRegistroArriendo(this.arriendo, this.entregarAhora);
  final Arriendo arriendo;
  final bool entregarAhora;
}

class PantallaEntregaDirectaArriendo extends ConsumerStatefulWidget {
  const PantallaEntregaDirectaArriendo(
      {super.key, required this.espacio, this.espacios = const []});

  /// Espacio preseleccionado.
  final EspacioComun espacio;

  /// Todos los espacios de la instalación (para poder elegir otro).
  final List<EspacioComun> espacios;

  @override
  ConsumerState<PantallaEntregaDirectaArriendo> createState() =>
      _EstadoEntregaDirecta();
}

class _EstadoEntregaDirecta
    extends ConsumerState<PantallaEntregaDirectaArriendo> {
  final _residente = TextEditingController();
  final _depto = TextEditingController();
  late EspacioComun _espacio;
  late DateTime _fecha; // solo día
  late TimeOfDay _horaInicio;
  late TimeOfDay _horaTermino;
  bool _enviando = false;
  String? _problema;

  @override
  void initState() {
    super.initState();
    _espacio = widget.espacio;
    final ahora = DateTime.now();
    _fecha = DateTime(ahora.year, ahora.month, ahora.day);
    // Inicio = ahora (redondeado hacia abajo a 5 min, así ya "llegó");
    // término = 2 horas después, sin pasar de las 23:55 de ese día.
    final ini = DateTime(
        ahora.year, ahora.month, ahora.day, ahora.hour, (ahora.minute ~/ 5) * 5);
    var fin = ini.add(const Duration(hours: 2));
    if (fin.day != ini.day) fin = DateTime(ini.year, ini.month, ini.day, 23, 55);
    _horaInicio = TimeOfDay.fromDateTime(ini);
    _horaTermino = TimeOfDay.fromDateTime(fin);
  }

  @override
  void dispose() {
    _residente.dispose();
    _depto.dispose();
    super.dispose();
  }

  List<EspacioComun> get _opciones {
    final l = [...widget.espacios];
    if (!l.any((x) => x.id == widget.espacio.id)) l.insert(0, widget.espacio);
    return l;
  }

  DateTime _en(TimeOfDay h) =>
      DateTime(_fecha.year, _fecha.month, _fecha.day, h.hour, h.minute);

  DateTime get _inicio => _en(_horaInicio);

  /// Terminar a las 00:00 significa medianoche del mismo día (24:00).
  bool get _terminaEnMedianoche =>
      _horaTermino.hour == 0 && _horaTermino.minute == 0;

  DateTime get _termino => _terminaEnMedianoche
      ? DateTime(_fecha.year, _fecha.month, _fecha.day + 1)
      : _en(_horaTermino);

  bool get _esHoy {
    final a = DateTime.now();
    return _fecha.year == a.year && _fecha.month == a.month && _fecha.day == a.day;
  }

  /// "Entregar ahora" solo tiene sentido si es hoy y el inicio ya llegó.
  bool get _puedeEntregarAhora {
    final ahora = DateTime.now();
    return _esHoy && !_inicio.isAfter(ahora) && _termino.isAfter(ahora);
  }

  String _hhmm(TimeOfDay h) =>
      '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';

  String _cuando(DateTime d) {
    final a = DateTime.now();
    final hoy = DateTime(a.year, a.month, a.day);
    final dif = DateTime(d.year, d.month, d.day).difference(hoy).inDays;
    final etiqueta = dif == 0 ? 'Hoy' : (dif == 1 ? 'Mañana' : null);
    return etiqueta == null
        ? DateFormat('EEE d MMM', 'es').format(d)
        : '$etiqueta · ${DateFormat('d MMM', 'es').format(d)}';
  }

  Future<void> _elegirFecha() async {
    final a = DateTime.now();
    final hoy = DateTime(a.year, a.month, a.day);
    final f = await showDatePicker(
      context: context,
      initialDate: _fecha.isBefore(hoy) ? hoy : _fecha,
      firstDate: hoy,
      lastDate: hoy.add(const Duration(days: 365)),
      helpText: 'Fecha del arriendo',
    );
    if (f != null) setState(() => _fecha = DateTime(f.year, f.month, f.day));
  }

  Future<TimeOfDay?> _pedirHora(TimeOfDay inicial, String titulo) =>
      showTimePicker(
        context: context,
        initialTime: inicial,
        helpText: titulo,
        builder: (ctx, hijo) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
          child: hijo!,
        ),
      );

  Future<void> _elegirInicio() async {
    final h = await _pedirHora(_horaInicio, 'Hora de inicio');
    if (h != null) setState(() => _horaInicio = h);
  }

  Future<void> _elegirTermino() async {
    final h = await _pedirHora(_horaTermino, 'Hora de término');
    if (h != null) setState(() => _horaTermino = h);
  }

  /// Validaciones comunes a los dos botones. Devuelve el problema o null.
  String? _validar() {
    if (_residente.text.trim().isEmpty) {
      return 'Escriba el nombre del residente.';
    }
    final a = DateTime.now();
    final hoy = DateTime(a.year, a.month, a.day);
    if (_fecha.isBefore(hoy)) {
      return 'La fecha ya pasó. Elija hoy o una fecha futura.';
    }
    if (!_termino.isAfter(_inicio)) {
      return 'La hora de término debe ser después de la hora de inicio.';
    }
    if (!_termino.isAfter(a)) {
      return 'El horario ya terminó. Revise la fecha y las horas.';
    }
    return null;
  }

  /// Abre la lupa y, si el guardia elige a alguien, rellena residente y depto
  /// (siguen siendo editables).
  Future<void> _buscarResidente() async {
    FocusScope.of(context).unfocus();
    final r = await buscarResidenteArriendo(context);
    if (r == null || !mounted) return;
    setState(() {
      _residente.text =
          r.nombre.length > 80 ? r.nombre.substring(0, 80) : r.nombre;
      _depto.text = r.depto.length > 20 ? r.depto.substring(0, 20) : r.depto;
      _problema = null;
    });
  }

  Future<void> _guardar({required bool entregarAhora}) async {
    final problema = _validar() ??
        (entregarAhora && !_puedeEntregarAhora
            ? 'Para entregar ahora la fecha debe ser hoy y el inicio ya haber llegado. '
                'Si es para más tarde, use "Guardar registro para después".'
            : null);
    if (problema != null) {
      setState(() => _problema = problema);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _problema = null;
    });
    try {
      // Si entrega ahora, el inicio registrado es el momento real.
      final inicio = entregarAhora ? DateTime.now() : _inicio;
      final arriendo =
          await ref.read(servicioArriendosProvider).registrarDirecto(
                espacioId: _espacio.id,
                residente: _residente.text,
                depto: _depto.text,
                inicio: inicio,
                termino: _termino,
              );
      if (!mounted) return;
      Navigator.of(context)
          .pop<ResultadoRegistroArriendo>(ResultadoRegistroArriendo(arriendo, entregarAhora));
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
    final e = _espacio;
    final ahoraSi = _puedeEntregarAhora;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle:
            p.noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        title: Text('Registrar arriendo',
            style: TextStyle(
                fontSize: 21, fontWeight: FontWeight.w800, color: p.texto)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            'Anote el arriendo que avisó la administración. Puede entregar el '
            'espacio ahora o dejarlo guardado para su día.',
            style: TextStyle(fontSize: 14, color: p.textoSuave),
          ),
          const SizedBox(height: 14),
          if (_opciones.length > 1) ...[
            const Rotulo('Espacio'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final x in _opciones)
                ChoiceChip(
                  label: Text(x.nombre),
                  selected: x.id == _espacio.id,
                  showCheckmark: false,
                  onSelected: _enviando ? null : (_) => setState(() => _espacio = x),
                  labelStyle: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: x.id == _espacio.id
                          ? textoSobrePrimario(p)
                          : p.texto),
                  selectedColor: colorPrimario(p),
                  backgroundColor: p.fondo,
                  side: BorderSide(color: p.linea),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
            ]),
            const SizedBox(height: 12),
          ] else ...[
            const Rotulo('Espacio'),
            TarjetaArriendo(hijo: _fila(p, e.tipo.nombre, e.nombre)),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _residente,
            enabled: !_enviando,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              labelText: 'Nombre del residente',
              suffixIcon: IconButton(
                tooltip: 'Buscar residente',
                icon: const Icon(Icons.search_rounded),
                onPressed: _enviando ? null : _buscarResidente,
              ),
            ),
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
          const Rotulo('Fecha y horario'),
          TarjetaArriendo(
            hijo: Column(children: [
              _selector(p, 'Fecha', _cuando(_fecha), Icons.event_rounded,
                  _elegirFecha, grande: false),
              const Divider(height: 18),
              _selector(p, 'Inicio', _hhmm(_horaInicio),
                  Icons.schedule_rounded, _elegirInicio),
              const Divider(height: 18),
              _selector(
                  p,
                  'Término',
                  _terminaEnMedianoche ? '24:00' : _hhmm(_horaTermino),
                  Icons.schedule_rounded,
                  _elegirTermino),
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
          if (!ahoraSi)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _esHoy
                    ? 'Para entregar ahora el inicio debe ser la hora actual o anterior.'
                    : 'Es para otra fecha: quedará guardado y lo entrega ese día.',
                style: TextStyle(fontSize: 13.5, color: p.textoSuave),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: p.fondo,
          border: Border(top: BorderSide(color: p.linea)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 58,
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed:
                    (_enviando || !ahoraSi) ? null : () => _guardar(entregarAhora: true),
                icon: const Icon(Icons.key_rounded),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorPrimario(p),
                  foregroundColor: textoSobrePrimario(p),
                  disabledBackgroundColor: p.linea,
                  disabledForegroundColor: p.textoSuave,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(Medidas.redondeoChico)),
                  textStyle: GoogleFonts.inter(
                      fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                label: _enviando
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.6))
                    : const Text('Registrar y entregar ahora'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 58,
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed:
                    _enviando ? null : () => _guardar(entregarAhora: false),
                icon: const Icon(Icons.bookmark_add_outlined),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.texto,
                  side: BorderSide(color: p.texto, width: 1.6),
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(Medidas.redondeoChico)),
                  textStyle: GoogleFonts.inter(
                      fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                label: const Text('Guardar registro para después'),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _selector(Paleta p, String k, String v, IconData icono,
          VoidCallback alTocar, {bool grande = true}) =>
      InkWell(
        onTap: _enviando ? null : alTocar,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Text(k, style: TextStyle(fontSize: 14.5, color: p.textoSuave)),
            const Spacer(),
            Flexible(
              child: Text(v,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                      fontSize: grande ? 24 : 15.5,
                      fontWeight: FontWeight.w800,
                      color: p.texto)),
            ),
            const SizedBox(width: 8),
            Icon(icono, color: colorPrimario(p)),
          ]),
        ),
      );

  Widget _fila(Paleta p, String k, String v) => Row(children: [
        Text(k, style: TextStyle(fontSize: 14.5, color: p.textoSuave)),
        const Spacer(),
        Text(v,
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: p.texto)),
      ]);
}
