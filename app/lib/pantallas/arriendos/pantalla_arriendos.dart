// ============================================================================
// Tomass Seguridad — Arriendos: lista de espacios (pantalla 1)
// ============================================================================
// Quincho, piscina, sala multiuso y sala cowork con su estado de hoy:
//   Libre / Ocupado, y "Con garantía" donde se cobra garantía en efectivo.
//
// La administración lleva las reservas y avisa por correo. El guardia solo
// REGISTRA: anota el arriendo (hoy o de una fecha futura), ENTREGA el espacio
// el día que corresponde y lo RECIBE de vuelta. Cada espacio muestra además los
// registros de los próximos días; los que creó el propio guardia y siguen sin
// entregar se pueden anular.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../config/tema.dart';
import '../../estado/proveedores.dart';
import '../../modelos/arriendo.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';
import '../../servicios/servicio_arriendos.dart';
import 'arriendos_comunes.dart';
import 'pantalla_devolucion_arriendo.dart';
import 'pantalla_entrega_directa_arriendo.dart';
import 'pantalla_entrega_arriendo.dart';

class PantallaArriendos extends ConsumerWidget {
  const PantallaArriendos({super.key});

  /// Se abre por encima del menú, con el tema de día o de noche.
  static Route<void> ruta() => MaterialPageRoute<void>(
        builder: (_) => const ConTemaArriendos(hijo: PantallaArriendos()),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = paletaDe(context);
    final espacios = ref.watch(espaciosConEstadoProvider);
    final perfil = ref.watch(perfilProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle:
            p.noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        title: Text('Arriendos',
            style: TextStyle(
                fontSize: 24, fontWeight: FontWeight.w800, color: p.texto)),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(espaciosConEstadoProvider.future),
        child: espacios.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _Fallo(
            error: Traductor.traducir(e),
            alReintentar: () => ref.invalidate(espaciosConEstadoProvider),
          ),
          data: (lista) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  [
                    if (perfil?.nombreCondominio != null)
                      perfil!.nombreCondominio!,
                    Formato.diaCompleto(DateTime.now()),
                  ].join(' · '),
                  style: TextStyle(fontSize: 14.5, color: p.textoSuave),
                ),
              ),
              if (lista.isEmpty)
                TarjetaArriendo(
                  hijo: Text(
                    'Esta instalación no tiene espacios para arrendar. '
                    'La administración los configura desde el panel web.',
                    style: TextStyle(fontSize: 15, color: p.texto),
                  ),
                ),
              for (final e in lista) ...[
                _TarjetaEspacio(
                    item: e, todos: [for (final x in lista) x.espacio]),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TarjetaEspacio extends ConsumerWidget {
  const _TarjetaEspacio({required this.item, required this.todos});

  final EspacioConEstado item;

  /// Todos los espacios de la instalación (para elegir otro en el formulario).
  final List<EspacioComun> todos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = paletaDe(context);
    final e = item.espacio;
    final uso = item.enUso;
    final reserva = item.reservaDeHoy;

    final miId = ref.watch(perfilProvider).valueOrNull?.id;
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final finDeHoy = DateTime(hoy.year, hoy.month, hoy.day + 1);

    final String detalle;
    if (uso != null) {
      detalle = '${uso.residenteYDepto} · hasta ${Formato.hora(uso.termino)}';
    } else if (reserva != null) {
      detalle = 'Registro hoy ${Formato.hora(reserva.inicio)} a '
          '${Formato.hora(reserva.termino)} · ${reserva.residenteYDepto}';
    } else {
      detalle = e.horario != null
          ? 'Horario ${e.horario} · sin registro para hoy'
          : 'Sin registro para hoy';
    }

    Future<void> abrir(Widget pantalla) async {
      await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
        builder: (_) => ConTemaArriendos(hijo: pantalla),
      ));
      ref.invalidate(espaciosConEstadoProvider);
    }

    // Registrar: la fecha puede ser hoy o futura. Si es para entregar ahora,
    // sigue con la entrega (con anulación automática si sale en el 1.er paso);
    // si es anticipado, solo se guarda y se vuelve a la lista.
    Future<void> registrar() async {
      final r = await Navigator.of(context).push<ResultadoRegistroArriendo>(
          MaterialPageRoute<ResultadoRegistroArriendo>(
              builder: (_) => ConTemaArriendos(
                  hijo: PantallaEntregaDirectaArriendo(
                      espacio: e, espacios: todos))));
      if (r == null) {
        ref.invalidate(espaciosConEstadoProvider);
        return;
      }
      if (!context.mounted) return;
      if (r.entregarAhora) {
        final esp = todos.firstWhere((x) => x.id == r.arriendo.espacioId,
            orElse: () => e);
        await abrir(PantallaEntregaArriendo(
            arriendo: r.arriendo, espacio: esp, esDirecta: true));
        return;
      }
      ref.invalidate(espaciosConEstadoProvider);
      final a = r.arriendo;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 5),
          content: Text('Registro guardado: ${a.residenteYDepto} · '
              '${_cuando(a.inicio, hoy)} ${Formato.hora(a.inicio)} a '
              '${Formato.hora(a.termino)}.')));
    }

    Future<void> anular(Arriendo a) async {
      final mensajero = ScaffoldMessenger.of(context);
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: p.fondo,
          surfaceTintColor: Colors.transparent,
          title: Text('¿Anular este registro?',
              style: TextStyle(fontWeight: FontWeight.w800, color: p.texto)),
          content: Text(
              '${a.residenteYDepto}\n${_cuando(a.inicio, hoy)} · '
              '${Formato.hora(a.inicio)} a ${Formato.hora(a.termino)}\n\n'
              'El horario quedará libre. Solo puede anular los registros que usted creó y aún no entregó.',
              style: TextStyle(fontSize: 15, color: p.texto)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Volver')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('Anular registro',
                    style: TextStyle(
                        color: p.rojo, fontWeight: FontWeight.w800))),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await ref.read(servicioArriendosProvider).anularDirecto(a.id);
        mensajero.showSnackBar(const SnackBar(
            content: Text('Registro anulado. El horario quedó libre.')));
      } catch (falla) {
        final err = Traductor.traducir(falla);
        mensajero.showSnackBar(SnackBar(
            duration: const Duration(seconds: 6),
            content: Text('No se pudo anular: ${err.mensaje}'
                '${err.detalle != null ? ' ${err.detalle}' : ''}')));
      }
      ref.invalidate(espaciosConEstadoProvider);
    }

    ButtonStyle estiloLleno() => ElevatedButton.styleFrom(
          backgroundColor: colorPrimario(p),
          foregroundColor: textoSobrePrimario(p),
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Medidas.redondeoChico)),
          textStyle:
              GoogleFonts.inter(fontSize: 16.5, fontWeight: FontWeight.w800),
        );

    final proximos = item.proximos;

    return TarjetaArriendo(
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colorPrimario(p).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(e.tipo.icono, color: colorPrimario(p), size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(e.nombre,
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: p.texto)),
              ),
              item.ocupado
                  ? const InsigniaArriendo('Ocupado',
                      tono: TonoInsignia.rojo, punto: true)
                  : const InsigniaArriendo('Libre',
                      tono: TonoInsignia.verde, punto: true),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(detalle,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.texto)),
              if (e.requiereGarantia)
                const InsigniaArriendo('Con garantía',
                    tono: TonoInsignia.dorado),
            ],
          ),
          const SizedBox(height: 14),
          if (uso != null) ...[
            SizedBox(
              height: 56,
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => abrir(
                    PantallaDevolucionArriendo(arriendo: uso, espacio: e)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.texto,
                  side: BorderSide(color: p.texto, width: 1.6),
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(Medidas.redondeoChico)),
                  textStyle: GoogleFonts.inter(
                      fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                child: Text(e.requiereGarantia
                    ? 'Recibir y devolver garantía'
                    : 'Recibir espacio'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            height: 56,
            width: double.infinity,
            child: uso == null
                ? ElevatedButton.icon(
                    onPressed: registrar,
                    icon: const Icon(Icons.edit_calendar_rounded),
                    style: estiloLleno(),
                    label: const Text('Registrar arriendo'),
                  )
                : OutlinedButton.icon(
                    onPressed: registrar,
                    icon: const Icon(Icons.edit_calendar_rounded),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.texto,
                      side: BorderSide(color: p.linea, width: 1.4),
                      shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(Medidas.redondeoChico)),
                      textStyle: GoogleFonts.inter(
                          fontSize: 15.5, fontWeight: FontWeight.w800),
                    ),
                    label: const Text('Registrar otro arriendo'),
                  ),
          ),
          const SizedBox(height: 10),
          Text('Las reservas y pagos los lleva la administración.',
              style: TextStyle(fontSize: 13, color: p.textoSuave)),
          if (proximos.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Rotulo('Próximos registros'),
            for (final a in proximos) ...[
              _FilaRegistro(
                arriendo: a,
                hoy: hoy,
                esDeHoy: a.inicio.isBefore(finDeHoy) &&
                    a.termino.isAfter(ahora.subtract(const Duration(hours: 12))),
                esMio: miId != null && a.creadoPor == miId,
                alEntregar: () => abrir(
                    PantallaEntregaArriendo(arriendo: a, espacio: e)),
                alAnular: () => anular(a),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}

/// "Hoy", "Mañana" o "vie 2 ene".
String _cuando(DateTime d, DateTime hoy) {
  final dif = DateTime(d.year, d.month, d.day).difference(hoy).inDays;
  if (dif == 0) return 'Hoy';
  if (dif == 1) return 'Mañana';
  return Formato.diaYMes(d);
}

class _FilaRegistro extends StatelessWidget {
  const _FilaRegistro({
    required this.arriendo,
    required this.hoy,
    required this.esDeHoy,
    required this.esMio,
    required this.alEntregar,
    required this.alAnular,
  });

  final Arriendo arriendo;
  final DateTime hoy;
  final bool esDeHoy;
  final bool esMio;
  final VoidCallback alEntregar;
  final VoidCallback alAnular;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final a = arriendo;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: p.linea),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text(_cuando(a.inicio, hoy),
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: esDeHoy ? colorPrimario(p) : p.texto)),
            const SizedBox(width: 8),
            Text('${Formato.hora(a.inicio)} a ${Formato.hora(a.termino)}',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: p.texto)),
          ]),
          const SizedBox(height: 4),
          Text(a.residenteYDepto,
              style: TextStyle(fontSize: 14.5, color: p.textoSuave)),
          if (esDeHoy || esMio) ...[
            const SizedBox(height: 10),
            Row(children: [
              if (esDeHoy)
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      onPressed: alEntregar,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorPrimario(p),
                        foregroundColor: textoSobrePrimario(p),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(Medidas.redondeoChico)),
                        textStyle: GoogleFonts.inter(
                            fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      child: const Text('Entregar espacio'),
                    ),
                  ),
                ),
              if (esDeHoy && esMio) const SizedBox(width: 8),
              if (esMio)
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      onPressed: alAnular,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.rojo,
                        side: BorderSide(color: p.rojo, width: 1.4),
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(Medidas.redondeoChico)),
                        textStyle: GoogleFonts.inter(
                            fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      child: const Text('Anular registro'),
                    ),
                  ),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}

class _Fallo extends StatelessWidget {
  const _Fallo({required this.error, required this.alReintentar});

  final ErrorAmigable error;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 40),
        Icon(Icons.cloud_off_rounded, size: 48, color: p.textoSuave),
        const SizedBox(height: 12),
        Text(error.mensaje,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w700, color: p.texto)),
        if (error.detalle != null) ...[
          const SizedBox(height: 6),
          Text(error.detalle!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: p.textoSuave)),
        ],
        const SizedBox(height: 18),
        Center(
          child: OutlinedButton.icon(
            onPressed: alReintentar,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Reintentar'),
          ),
        ),
      ],
    );
  }
}
