// ============================================================================
// Tomass Seguridad — Arriendos: lupa para buscar al residente
// ============================================================================
// Hoja que se abre desde el formulario "Registrar arriendo". Busca por nombre
// o por depto (sin importar tildes ni mayúsculas) entre los residentes de la
// MISMA instalación que la portería ya conoce. Si no está, el guardia cierra
// y escribe a mano como siempre.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/tema.dart';
import '../../modelos/residente_buscable.dart';
import '../../servicios/servicio_arriendos.dart';
import 'arriendos_comunes.dart';

/// Abre la lupa. Devuelve el residente elegido, o null si se cerró sin elegir.
Future<ResidenteBuscable?> buscarResidenteArriendo(BuildContext context) {
  final tema = Theme.of(context); // la hoja no hereda el tema de Arriendos
  return showModalBottomSheet<ResidenteBuscable>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tema.scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => Theme(data: tema, child: const _HojaBuscador()),
  );
}

class _HojaBuscador extends ConsumerStatefulWidget {
  const _HojaBuscador();

  @override
  ConsumerState<_HojaBuscador> createState() => _EstadoHoja();
}

class _EstadoHoja extends ConsumerState<_HojaBuscador> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final datos = ref.watch(residentesParaBuscarProvider);
    final teclado = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: teclado),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.78,
        child: Column(children: [
          const SizedBox(height: 10),
          Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                  color: p.linea, borderRadius: BorderRadius.circular(4))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(children: [
              Expanded(
                child: Text('Buscar residente',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: p.texto)),
              ),
              IconButton(
                tooltip: 'Cerrar',
                icon: Icon(Icons.close_rounded, color: p.texto),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _texto,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'Nombre, apellido o depto',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _texto.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Borrar',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () => setState(_texto.clear),
                      ),
              ),
            ),
          ),
          Expanded(
            child: datos.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => _Vacio(
                  p: p,
                  mensaje: 'No se pudo cargar la lista. '
                      'Cierre y escríbalo a mano.'),
              data: (todos) {
                final r = filtrarResidentes(todos, _texto.text);
                if (r.isEmpty) {
                  return _Vacio(
                      p: p, mensaje: 'No está en la lista: escríbelo a mano');
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                  itemCount: r.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: p.linea),
                  itemBuilder: (_, i) => _Fila(
                      p: p,
                      r: r[i],
                      alTocar: () => Navigator.of(context).pop(r[i])),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.p, required this.r, required this.alTocar});
  final Paleta p;
  final ResidenteBuscable r;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final depto = r.depto.isEmpty ? 'Sin depto' : 'Depto ${r.depto}';
    return InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.nombre,
                  style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: p.texto)),
              const SizedBox(height: 2),
              Text(depto,
                  style: TextStyle(fontSize: 14, color: p.textoSuave)),
            ]),
          ),
          if (r.registrado)
            Icon(Icons.verified_rounded, size: 20, color: p.verde),
        ]),
      ),
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio({required this.p, required this.mensaje});
  final Paleta p;
  final String mensaje;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(mensaje,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: p.textoSuave)),
        ),
      );
}
