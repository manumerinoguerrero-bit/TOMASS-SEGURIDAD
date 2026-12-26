// ============================================================================
// Tomass Seguridad — Selector de modo DÍA / NOCHE
// ============================================================================
// Tres botones: Automático, Día y Noche. Solo cambia colores (ver
// estado/modo_visual.dart); no toca turnos, rondas ni ninguna otra función.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/tema.dart';
import '../../estado/modo_visual.dart';

class SelectorModoVisual extends ConsumerWidget {
  const SelectorModoVisual({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final modo = ref.watch(modoVisualProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Modo de pantalla',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: p.texto,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Automático: noche de 19:00 a 07:00',
          style: TextStyle(fontSize: 12, color: p.textoSuave),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<ModoVisual>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: ModoVisual.automatico,
                icon: Icon(Icons.schedule_rounded, size: 18),
                label: Text('Auto'),
              ),
              ButtonSegment(
                value: ModoVisual.dia,
                icon: Icon(Icons.light_mode_outlined, size: 18),
                label: Text('Día'),
              ),
              ButtonSegment(
                value: ModoVisual.noche,
                icon: Icon(Icons.dark_mode_outlined, size: 18),
                label: Text('Noche'),
              ),
            ],
            selected: {modo},
            onSelectionChanged: (elegido) => ref
                .read(modoVisualProvider.notifier)
                .elegir(elegido.first),
          ),
        ),
      ],
    );
  }
}
