// ============================================================================
// Tomass Seguridad — Arriendos: lista de espacios (pantalla 1)
// ============================================================================
// Quincho, piscina, sala multiuso y sala cowork con su estado de hoy:
//   Libre / Ocupado, y "Con garantía" donde se cobra garantía en efectivo.
//
// El guardia NO crea reservas (las crea la administración en el panel web).
// Desde acá solo ENTREGA una reserva de hoy o RECIBE un espacio ocupado.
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
                _TarjetaEspacio(item: e),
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
  const _TarjetaEspacio({required this.item});

  final EspacioConEstado item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = paletaDe(context);
    final e = item.espacio;
    final uso = item.enUso;
    final reserva = item.reservaDeHoy;

    final String detalle;
    if (uso != null) {
      detalle = '${uso.residenteYDepto} · hasta ${Formato.hora(uso.termino)}';
    } else if (reserva != null) {
      detalle = 'Reserva hoy ${Formato.hora(reserva.inicio)} a '
          '${Formato.hora(reserva.termino)} · ${reserva.residenteYDepto}';
    } else {
      detalle = e.horario != null
          ? 'Horario ${e.horario} · sin reserva para hoy'
          : 'Sin reserva para hoy';
    }

    Future<void> abrir(Widget pantalla) async {
      await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
        builder: (_) => ConTemaArriendos(hijo: pantalla),
      ));
      ref.invalidate(espaciosConEstadoProvider);
    }

    // Entrega directa: sin reserva cargada, el guardia registra lo que ocurre.
    Future<void> entregaDirecta() async {
      final arriendo = await Navigator.of(context).push<Arriendo>(
          MaterialPageRoute<Arriendo>(
              builder: (_) => ConTemaArriendos(
                  hijo: PantallaEntregaDirectaArriendo(espacio: e))));
      if (arriendo == null) {
        ref.invalidate(espaciosConEstadoProvider);
        return;
      }
      if (!context.mounted) return;
      await abrir(PantallaEntregaArriendo(
          arriendo: arriendo, espacio: e, esDirecta: true));
    }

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
          if (uso != null)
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
            )
          else if (reserva != null)
            SizedBox(
              height: 56,
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => abrir(
                    PantallaEntregaArriendo(arriendo: reserva, espacio: e)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorPrimario(p),
                  foregroundColor: textoSobrePrimario(p),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(Medidas.redondeoChico)),
                  textStyle: GoogleFonts.inter(
                      fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                child: const Text('Entregar espacio'),
              ),
            )
          else ...[
            SizedBox(
              height: 56,
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: entregaDirecta,
                icon: const Icon(Icons.key_rounded),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorPrimario(p),
                  foregroundColor: textoSobrePrimario(p),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(Medidas.redondeoChico)),
                  textStyle: GoogleFonts.inter(
                      fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                label: const Text('Registrar entrega directa'),
              ),
            ),
            const SizedBox(height: 8),
            Text('Las reservas las lleva la administración.',
                style: TextStyle(fontSize: 13, color: p.textoSuave)),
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
