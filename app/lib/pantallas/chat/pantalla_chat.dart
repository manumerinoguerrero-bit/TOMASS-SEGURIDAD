// ============================================================================
// Tomass Seguridad — Chat de la instalación
// ============================================================================
// Una sala por instalación. La usan los guardias y los administradores.
// Si la persona atiende varias instalaciones, arriba elige cuál.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/tema.dart';
import '../../estado/proveedores.dart';
import '../../modelos/admin.dart';
import '../../modelos/modelos.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';
import '../../servicios/servicio_chat.dart';

final servicioChatProvider = Provider<ServicioChat>(
  (ref) => ServicioChat(ref.watch(supabaseProvider)),
);

final _salaProvider =
    StreamProvider.autoDispose.family<List<MensajeChat>, String>(
  (ref, condominioId) => ref.watch(servicioChatProvider).sala(condominioId),
);

final _instalacionesChatProvider = FutureProvider.autoDispose<List<Instalacion>>(
  (ref) async {
    final filas = await ref.watch(supabaseProvider).rpc('mis_instalaciones');
    return (filas as List)
        .map((f) => Instalacion.desdeMapa(Map<String, dynamic>.from(f)))
        .toList();
  },
);

class PantallaChat extends ConsumerStatefulWidget {
  const PantallaChat({super.key});

  @override
  ConsumerState<PantallaChat> createState() => _EstadoPantallaChat();
}

class _EstadoPantallaChat extends ConsumerState<PantallaChat> {
  final _texto = TextEditingController();
  final _lista = ScrollController();
  String? _salaElegida;
  bool _enviando = false;
  int _vistos = 0;

  @override
  void dispose() {
    _texto.dispose();
    _lista.dispose();
    super.dispose();
  }

  Future<void> _enviar(String sala) async {
    final texto = _texto.text.trim();
    if (texto.isEmpty || _enviando) return;
    setState(() => _enviando = true);
    try {
      await ref.read(servicioChatProvider).enviarTexto(sala, texto);
      _texto.clear();
    } catch (falla) {
      if (!mounted) return;
      final mensaje =
          falla is ErrorAmigable ? falla.mensaje : 'No se pudo enviar.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mensaje)));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _alFinal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_lista.hasClients) {
        _lista.animateTo(_lista.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final instalaciones = ref.watch(_instalacionesChatProvider);
    final yo = ref.watch(supabaseProvider).auth.currentUser?.id;
    final esAdmin =
        ref.watch(perfilProvider).valueOrNull?.rol == RolUsuario.administrador;

    return Scaffold(
      appBar: AppBar(title: const Text('Chat de la instalación')),
      body: instalaciones.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) =>
            const Center(child: Text('No se pudo cargar el chat.')),
        data: (lista) {
          if (lista.isEmpty) {
            return const Center(child: Text('No tienes instalaciones.'));
          }
          final sala = _salaElegida ??
              lista.firstWhere((i) => i.esLaActiva, orElse: () => lista.first).id;
          final mensajes = ref.watch(_salaProvider(sala));

          return Column(
            children: [
              if (lista.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: DropdownButtonFormField<String>(
                    initialValue: sala,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Instalación', isDense: true),
                    items: [
                      for (final i in lista)
                        DropdownMenuItem(
                            value: i.id,
                            child: Text(i.nombreCorto ?? i.nombre,
                                overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() {
                      _salaElegida = v;
                      _vistos = 0;
                    }),
                  ),
                ),
              Expanded(
                child: mensajes.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => const Center(
                      child: Text('No se pudieron cargar los mensajes.')),
                  data: (ms) {
                    if (ms.length != _vistos) {
                      _vistos = ms.length;
                      _alFinal();
                    }
                    if (ms.isEmpty) {
                      return const Center(
                        child: Text('Aún no hay mensajes. Escribe el primero.',
                            style: TextStyle(color: Colores.textoSuave)),
                      );
                    }
                    return ListView.builder(
                      controller: _lista,
                      padding: const EdgeInsets.all(12),
                      itemCount: ms.length,
                      itemBuilder: (_, i) => _Burbuja(
                        mensaje: ms[i],
                        mio: ms[i].autorId == yo,
                        nuevoDia: i == 0 ||
                            Formato.fecha(ms[i - 1].creadoEn) !=
                                Formato.fecha(ms[i].creadoEn),
                        alBorrar: esAdmin
                            ? () async {
                                await ref
                                    .read(servicioChatProvider)
                                    .borrar(ms[i].id);
                              }
                            : null,
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _texto,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 2000,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            hintText: 'Escribe un mensaje…',
                            counterText: '',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filled(
                        onPressed: _enviando ? null : () => _enviar(sala),
                        icon: const Icon(Icons.send_rounded),
                        tooltip: 'Enviar',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Burbuja extends StatelessWidget {
  const _Burbuja({
    required this.mensaje,
    required this.mio,
    required this.nuevoDia,
    this.alBorrar,
  });

  final MensajeChat mensaje;
  final bool mio;
  final bool nuevoDia;
  final Future<void> Function()? alBorrar;

  String get _rotulo => switch (mensaje.autorRol) {
        'administrador' => 'Administración',
        'mandante' => 'Cliente',
        _ => 'Guardia',
      };

  @override
  Widget build(BuildContext context) {
    final color = mio ? Colores.grafito : Colors.white;
    final tinta = mio ? Colors.white : Colores.texto;
    return Column(
      children: [
        if (nuevoDia)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(Formato.diaCompleto(mensaje.creadoEn),
                style: const TextStyle(color: Colores.textoSuave, fontSize: 12)),
          ),
        Align(
          alignment: mio ? Alignment.centerRight : Alignment.centerLeft,
          child: GestureDetector(
            onLongPress: alBorrar == null
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('¿Borrar este mensaje?'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Cancelar')),
                          TextButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Borrar')),
                        ],
                      ),
                    );
                    if (ok == true) await alBorrar!();
                  },
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.8),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(14),
                border: mio ? null : Border.all(color: Colores.linea),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!mio)
                    Text(
                      '${Formato.nombreCorto(mensaje.autorNombre)} · $_rotulo',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colores.doradoOscuro),
                    ),
                  Text(mensaje.texto ?? '',
                      style: TextStyle(color: tinta, fontSize: 15)),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Text(Formato.hora(mensaje.creadoEn),
                        style: TextStyle(
                            fontSize: 10.5,
                            color: tinta.withValues(alpha: 0.6))),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
