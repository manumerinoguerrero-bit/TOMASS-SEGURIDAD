// ============================================================================
// Tomass Seguridad — Chat de la instalación
// ============================================================================
// Una sala por instalación. La usan los guardias y los administradores.
// Si la persona atiende varias instalaciones, arriba elige cuál.
// ============================================================================

import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/tema.dart';
import '../../estado/proveedores.dart';
import '../../modelos/admin.dart';
import '../../modelos/modelos.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';
import '../../servicios/servicio_chat.dart';

// Estilo nocturno del chat
const _fondo = Color(0xFF0E1525);
const _burbujaAjena = Color(0xFF1F2A44);
const _burbujaMia = Color(0xFF2A5AB0);
const _textoClaro = Color(0xFFE8ECF4);

/// Los stickers viajan como texto con esta marca al principio (no hace falta
/// tocar la base de datos). Al mostrarlos se dibujan grandes, sin la marca.
const _marcaSticker = '::sticker::';

const _stickers = <(String, String)>[
  ('👍', 'Recibido'),
  ('✅', 'Ronda OK'),
  ('🟢', 'Sin novedad'),
  ('🕔', 'Llego en 5 min'),
  ('🚨', 'Necesito apoyo'),
  ('📦', 'Llegó encomienda'),
  ('🚗', 'Vehículo en portería'),
  ('🙏', 'Gracias'),
];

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

  // Nota de voz
  final _grabadora = AudioRecorder();
  bool _grabando = false;
  DateTime? _inicioGrabacion;

  @override
  void dispose() {
    _grabadora.dispose();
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

  void _avisar(Object falla, String porDefecto) {
    if (!mounted) return;
    final mensaje = falla is ErrorAmigable ? falla.mensaje : porDefecto;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _mandarFoto(String sala, ImageSource origen) async {
    if (_enviando) return;
    try {
      final foto = await ImagePicker().pickImage(
          source: origen, maxWidth: 1280, imageQuality: 72);
      if (foto == null) return;
      setState(() => _enviando = true);
      await ref.read(servicioChatProvider).enviarArchivo(
          condominioId: sala, archivo: File(foto.path), tipo: 'foto');
    } catch (falla) {
      _avisar(falla, 'No se pudo enviar la foto.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _mandarSticker(String sala, (String, String) sticker) async {
    if (_enviando) return;
    setState(() => _enviando = true);
    try {
      await ref
          .read(servicioChatProvider)
          .enviarTexto(sala, '$_marcaSticker${sticker.$1} ${sticker.$2}');
    } catch (falla) {
      _avisar(falla, 'No se pudo enviar el sticker.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _elegirSticker(String sala) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _burbujaAjena,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final st in _stickers)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.pop(c);
                    _mandarSticker(sala, st);
                  },
                  child: Container(
                    width: 92,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: _fondo,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(children: [
                      Text(st.$1, style: const TextStyle(fontSize: 34)),
                      const SizedBox(height: 4),
                      Text(st.$2,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: _textoClaro, fontSize: 11.5)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _elegirFoto(String sala) {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_rounded),
            title: const Text('Sacar una foto'),
            onTap: () {
              Navigator.pop(c);
              _mandarFoto(sala, ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_rounded),
            title: const Text('Elegir de la galería'),
            onTap: () {
              Navigator.pop(c);
              _mandarFoto(sala, ImageSource.gallery);
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _empezarAudio() async {
    if (_enviando || _grabando) return;
    try {
      if (!await _grabadora.hasPermission()) {
        _avisar('', 'La app no tiene permiso para usar el micrófono.');
        return;
      }
      final carpeta = await getTemporaryDirectory();
      await _grabadora.start(
        const RecordConfig(
            encoder: AudioEncoder.aacLc, bitRate: 32000, sampleRate: 22050),
        path: '${carpeta.path}/nota_${DateTime.now().millisecondsSinceEpoch}.m4a',
      );
      setState(() {
        _grabando = true;
        _inicioGrabacion = DateTime.now();
      });
    } catch (falla) {
      _avisar(falla, 'No se pudo empezar a grabar.');
    }
  }

  Future<void> _terminarAudio(String sala, {required bool enviar}) async {
    if (!_grabando) return;
    final inicio = _inicioGrabacion;
    setState(() {
      _grabando = false;
      _inicioGrabacion = null;
    });
    try {
      final ruta = await _grabadora.stop();
      if (ruta == null) return;
      final seg = inicio == null
          ? 1
          : DateTime.now().difference(inicio).inSeconds.clamp(1, 180);
      if (!enviar || seg < 1) {
        await File(ruta).delete();
        return;
      }
      setState(() => _enviando = true);
      await ref.read(servicioChatProvider).enviarArchivo(
          condominioId: sala,
          archivo: File(ruta),
          tipo: 'audio',
          segundos: seg);
    } catch (falla) {
      _avisar(falla, 'No se pudo enviar el audio.');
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
      backgroundColor: _fondo,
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
                            style: TextStyle(color: Colores.textoTenue)),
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
                  child: _grabando
                      ? Row(children: [
                          const Icon(Icons.fiber_manual_record,
                              color: Colors.red, size: 18),
                          const SizedBox(width: 8),
                          const Expanded(
                              child: Text('Grabando… (máximo 3 minutos)')),
                          TextButton(
                              onPressed: () =>
                                  _terminarAudio(sala, enviar: false),
                              child: const Text('Cancelar')),
                          IconButton.filled(
                            onPressed: () => _terminarAudio(sala, enviar: true),
                            icon: const Icon(Icons.send_rounded),
                            tooltip: 'Enviar audio',
                          ),
                        ])
                      : Row(
                    children: [
                      IconButton(
                        onPressed: _enviando ? null : () => _elegirFoto(sala),
                        icon: const Icon(Icons.photo_camera_rounded),
                        tooltip: 'Enviar foto',
                      ),
                      IconButton(
                        onPressed:
                            _enviando ? null : () => _elegirSticker(sala),
                        icon: const Icon(Icons.emoji_emotions_outlined),
                        tooltip: 'Enviar sticker',
                      ),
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
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _texto,
                        builder: (_, v, __) => v.text.trim().isEmpty
                            ? IconButton.filled(
                                onPressed: _enviando ? null : _empezarAudio,
                                icon: const Icon(Icons.mic_rounded),
                                tooltip: 'Grabar nota de voz',
                              )
                            : IconButton.filled(
                                onPressed:
                                    _enviando ? null : () => _enviar(sala),
                                icon: const Icon(Icons.send_rounded),
                                tooltip: 'Enviar',
                              ),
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

class _Burbuja extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final color = mio ? _burbujaMia : _burbujaAjena;
    const tinta = _textoClaro;
    return Column(
      children: [
        if (nuevoDia)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(Formato.diaCompleto(mensaje.creadoEn),
                style: const TextStyle(color: Colores.textoTenue, fontSize: 12)),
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
                border: null,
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
                          color: Colores.doradoClaro),
                    ),
                  if (mensaje.tipo == 'foto')
                    _FotoChat(ruta: mensaje.fotoRuta)
                  else if (mensaje.tipo == 'audio')
                    _AudioChat(
                        ruta: mensaje.audioRuta,
                        segundos: mensaje.audioSeg ?? 0,
                        tinta: tinta)
                  else if ((mensaje.texto ?? '').startsWith(_marcaSticker))
                    _StickerChat(
                        texto: mensaje.texto!.substring(_marcaSticker.length))
                  else
                    Text(mensaje.texto ?? '',
                        style: TextStyle(color: tinta, fontSize: 15)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final e in const ['👍', '✅'])
                        _FichaReaccion(
                          emoji: e,
                          cuantos: mensaje.reacciones[e] ?? 0,
                          mia: mensaje.misReacciones.contains(e),
                          alTocar: () async {
                            try {
                              await ref
                                  .read(servicioChatProvider)
                                  .reaccionar(mensaje.id, e);
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'No se pudo reaccionar.')));
                              }
                            }
                          },
                        ),
                    ],
                  ),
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

/// Foto del chat: se pide un enlace temporal y se muestra; al tocarla se amplía.
class _FotoChat extends ConsumerWidget {
  const _FotoChat({required this.ruta});

  final String? ruta;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<String?>(
      future: ref.read(servicioChatProvider).enlace(ruta),
      builder: (context, snap) {
        final url = snap.data;
        if (url == null) {
          return const SizedBox(
              width: 200,
              height: 140,
              child: Center(child: Icon(Icons.image_not_supported_outlined)));
        }
        return GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (c) => Dialog(
              child: InteractiveViewer(child: Image.network(url)),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(url, width: 220, fit: BoxFit.cover),
          ),
        );
      },
    );
  }
}

/// Nota de voz: botón de play con la duración.
class _AudioChat extends ConsumerStatefulWidget {
  const _AudioChat(
      {required this.ruta, required this.segundos, required this.tinta});

  final String? ruta;
  final int segundos;
  final Color tinta;

  @override
  ConsumerState<_AudioChat> createState() => _EstadoAudioChat();
}

class _EstadoAudioChat extends ConsumerState<_AudioChat> {
  final _reproductor = AudioPlayer();
  bool _sonando = false;

  @override
  void initState() {
    super.initState();
    _reproductor.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _sonando = false);
    });
  }

  @override
  void dispose() {
    _reproductor.dispose();
    super.dispose();
  }

  Future<void> _alternar() async {
    if (_sonando) {
      await _reproductor.pause();
      setState(() => _sonando = false);
      return;
    }
    final url = await ref.read(servicioChatProvider).enlace(widget.ruta);
    if (url == null) return;
    await _reproductor.play(UrlSource(url));
    if (mounted) setState(() => _sonando = true);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.segundos ~/ 60;
    final s = (widget.segundos % 60).toString().padLeft(2, '0');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: _alternar,
          icon: Icon(
              _sonando ? Icons.pause_circle_filled : Icons.play_circle_fill,
              size: 36,
              color: widget.tinta),
        ),
        Text('Nota de voz  $m:$s', style: TextStyle(color: widget.tinta)),
      ],
    );
  }
}

/// Sticker: emoji grande con su texto corto debajo.
class _StickerChat extends StatelessWidget {
  const _StickerChat({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    final i = texto.indexOf(' ');
    final emoji = i < 0 ? texto : texto.substring(0, i);
    final frase = i < 0 ? '' : texto.substring(i + 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(emoji, style: const TextStyle(fontSize: 56)),
        if (frase.isNotEmpty)
          Text(frase,
              style: const TextStyle(
                  color: _textoClaro, fontSize: 14, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

/// Botoncito de reacción: muestra el emoji y cuántos reaccionaron.
class _FichaReaccion extends StatelessWidget {
  const _FichaReaccion({
    required this.emoji,
    required this.cuantos,
    required this.mia,
    required this.alTocar,
  });

  final String emoji;
  final int cuantos;
  final bool mia;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: alTocar,
      child: Container(
        margin: const EdgeInsets.only(top: 4, right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: mia
              ? Colores.dorado.withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: cuantos > 0 ? 0.14 : 0.05),
          borderRadius: BorderRadius.circular(12),
          border: mia ? Border.all(color: Colores.doradoClaro) : null,
        ),
        child: Text(
          cuantos > 0 ? '$emoji $cuantos' : emoji,
          style: TextStyle(
              fontSize: 13,
              color: _textoClaro.withValues(alpha: cuantos > 0 ? 1 : 0.5)),
        ),
      ),
    );
  }
}
