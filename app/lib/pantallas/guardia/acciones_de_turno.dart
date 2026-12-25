// ============================================================================
// Tomass Seguridad — Cerrar turno y cerrar sesión
// ============================================================================
// EL CAMBIO DE GUARDIA ES LA OPERACIÓN MÁS COMÚN DE TODAS
//
//   Todos los días, a la misma hora, el guardia del día le pasa el puesto al de
//   la noche. Son dos pasos:
//
//     1. El que se va CIERRA SU TURNO. Desde ese momento deja de recibir los
//        avisos, y queda registrado hasta qué hora estuvo a cargo.
//     2. El que se va CIERRA SESIÓN, para que el que entra pueda entrar con su
//        propio usuario y los registros queden a su nombre.
//
// POR QUÉ ESTE ARCHIVO EXISTE APARTE
//
//   Estas dos acciones tienen que estar al alcance desde CUALQUIER pantalla del
//   guardia, incluida la de abrir turno. Si vivieran dentro de una sola
//   pantalla, desde las otras no se podría llegar.
//
//   Ya nos pasó: estaban solamente en el menú lateral, que únicamente aparece en
//   tablet. Como los guardias usan su celular personal, en la práctica NINGÚN
//   guardia podía cerrar sesión, y el de la noche no tenía cómo tomar el relevo.
//   Por eso ahora son una pieza suelta que se pone en todas las pantallas.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/tema.dart';
import '../../estado/proveedores.dart';
import '../../estado/proveedores_guardia.dart';
import '../../modelos/admin.dart';
import '../../modelos/guardia.dart' show PuntoAcceso;
import '../../navegacion/rutas.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';

// ============================================================================
// LAS DOS ACCIONES
// ============================================================================

abstract final class AccionesDeTurno {
  /// Cierra el turno del guardia, le deja una nota al que entra y cierra la
  /// sesión para que el relevo entre con su propio usuario.
  ///
  /// POR QUÉ CIERRA SESIÓN TAMBIÉN
  ///
  ///   Antes, "Terminar turno" dejaba la app abierta con la sesión del que se
  ///   iba. En la práctica el que entraba agarraba el celular, veía el
  ///   "Comenzar turno" y lo tocaba sin fijarse que arriba decía el nombre del
  ///   anterior: el turno nuevo quedaba anotado a nombre del guardia ya fuera
  ///   del puesto, y durante horas los movimientos de acceso se le atribuían
  ///   a él. Pedido por Manuel el 08/11/2026 con fotos del flujo donde pasaba
  ///   exactamente eso.
  ///
  ///   Quien quiera salir SIN cerrar el turno (raro, pero existe el botón "No
  ///   soy yo" en la pantalla de abrir turno) usa [cerrarSesion] en su lugar.
  static Future<void> cerrarTurno(BuildContext context, WidgetRef ref) async {
    final notas = TextEditingController();

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Terminar turno?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Vas a cerrar tu turno y salir de la app, así el guardia que '
              'entra puede empezar con su propio usuario. Si querés, dejale '
              'una nota.',
              style: TextStyle(fontSize: 13.5, height: 1.45),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: notas,
              maxLines: 3,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nota para el siguiente turno (opcional)',
                hintText: 'Ej: la barrera está lenta, revisar el 302',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Terminar y salir'),
            style: FilledButton.styleFrom(
              backgroundColor: Colores.verdeOscuro,
            ),
          ),
        ],
      ),
    );

    final texto = notas.text.trim();
    notas.dispose();

    if (confirmado != true || !context.mounted) return;

    try {
      await ref.read(servicioGuardiaProvider).cerrarTurno(
            notasParaElSiguiente: texto.isEmpty ? null : texto,
          );
      ref.invalidate(miTurnoProvider);
    } catch (falla) {
      final mensaje = Traductor.traducir(falla).mensaje;

      // Caso típico: la app tenía el turno "abierto" en caché pero en el
      // servidor ya estaba cerrado (otro tab, otra sesión, el servidor lo
      // cerró solo por tiempo). Si el backend nos dice que no hay turno,
      // significa que el trabajo YA ESTÁ HECHO: refrescamos el estado y
      // salimos al login igual. Antes esto dejaba al guardia trabado.
      final yaEstabaCerrado = mensaje.toLowerCase().contains('ningún turno') ||
          mensaje.toLowerCase().contains('ningun turno') ||
          mensaje.toLowerCase().contains('sin turno');
      if (yaEstabaCerrado) {
        ref.invalidate(miTurnoProvider);
      } else {
        // Error real: no cerramos sesión para que el guardia pueda reintentar.
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo cerrar el turno: $mensaje'),
            backgroundColor: Colores.rojo,
          ),
        );
        return;
      }
    }

    // Turno cerrado OK: salimos de la app para que el relevo entre con su
    // propio usuario. La navegación al login la hace sola el vigilante de
    // rutas cuando detecta que ya no hay sesión.
    await ref.read(servicioSesionProvider).salir();
  }

  /// Deja elegir otra garita de la instalación y mueve el turno abierto ahí,
  /// sin cerrar el turno ni salir de la app. Sirve, por ejemplo, para ir a
  /// otra garita a hacer rondas con GPS.
  static Future<void> cambiarDeGarita(BuildContext context, WidgetRef ref) async {
    final turno = ref.read(miTurnoProvider).valueOrNull;
    if (turno == null) return;

    List<PuntoAcceso> garitas;
    try {
      garitas = await ref.read(puestosDisponiblesProvider.future);
    } catch (falla) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Traductor.traducir(falla).mensaje),
          backgroundColor: Colores.rojo,
        ),
      );
      return;
    }
    if (!context.mounted) return;

    // Valor especial para "cubro todo", porque null en el sheet es "cerró".
    const todo = '__todo__';
    final elegida = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colores.superficie,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              const Text('¿A qué garita pasás?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 30),
                child: Text(
                  'Tu turno sigue abierto, solo cambia el puesto.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12.5, height: 1.4, color: Colores.textoSuave),
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    for (final g in garitas)
                      ListTile(
                        key: ValueKey(g.id),
                        onTap: () => Navigator.pop(sheetContext, g.id),
                        leading: Icon(
                          Icons.sensor_door_rounded,
                          color: g.id == turno.puntoAccesoId
                              ? Colores.verdeOscuro
                              : Colores.textoTenue,
                        ),
                        title: Text(
                          g.nombre,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: g.id == turno.puntoAccesoId
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                        subtitle:
                            g.ubicacion == null ? null : Text(g.ubicacion!),
                        trailing: g.id == turno.puntoAccesoId
                            ? const Icon(Icons.check_circle_rounded,
                                color: Colores.verde)
                            : null,
                      ),
                    ListTile(
                      onTap: () => Navigator.pop(sheetContext, todo),
                      leading: Icon(
                        Icons.apartment_rounded,
                        color: turno.puntoAccesoId == null
                            ? Colores.verdeOscuro
                            : Colores.textoTenue,
                      ),
                      title: const Text('Todas las garitas',
                          style: TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w600)),
                      trailing: turno.puntoAccesoId == null
                          ? const Icon(Icons.check_circle_rounded,
                              color: Colores.verde)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );

    if (elegida == null || !context.mounted) return;
    final nuevoId = elegida == todo ? null : elegida;
    if (nuevoId == turno.puntoAccesoId) return;

    try {
      await ref.read(servicioGuardiaProvider).cambiarDeGarita(nuevoId);
      ref.invalidate(miTurnoProvider);
      if (!context.mounted) return;
      final nombre = nuevoId == null
          ? 'todas las garitas'
          : garitas.firstWhere((g) => g.id == nuevoId).nombre;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ahora estás en $nombre.'),
          backgroundColor: Colores.grafito,
        ),
      );
    } catch (falla) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Traductor.traducir(falla).mensaje),
          backgroundColor: Colores.rojo,
        ),
      );
    }
  }

  /// Cierra la sesión, para que entre otro guardia con su propio usuario.
  ///
  /// Si el turno sigue abierto, lo cierra PRIMERO como parte del mismo paso:
  /// el guardia toca "Cerrar sesión" y en un solo diálogo confirma, deja (si
  /// quiere) una nota al que entra, y sale. Antes había dos pasos y la mitad
  /// de los guardias se olvidaba del primero.
  static Future<void> cerrarSesion(BuildContext context, WidgetRef ref) async {
    final hayTurnoAbierto = ref.read(miTurnoProvider).valueOrNull != null;

    if (hayTurnoAbierto) {
      // Un solo diálogo: confirma + nota opcional + cierra turno + cierra
      // sesión. Pedido por Manuel el 02/10/2026: el flujo de dos pasos (dos
      // diálogos encadenados) hacía que varios guardias cerraran sesión sin
      // cerrar turno antes y los avisos siguieran yéndose a su cuenta ya
      // fuera del puesto.
      final notas = TextEditingController();
      final confirmado = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('¿Terminar turno y cerrar sesión?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Te estás yendo. Antes de salir cerramos tu turno, así los '
                'avisos dejan de venirte a vos. Podés dejarle una nota al '
                'guardia que entra.',
                style: TextStyle(fontSize: 13.5, height: 1.45),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: notas,
                maxLines: 3,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nota para el siguiente turno (opcional)',
                  hintText: 'Ej: la barrera está lenta, revisar el 302',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Terminar y salir'),
              style: FilledButton.styleFrom(
                backgroundColor: Colores.verdeOscuro,
              ),
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      );

      final texto = notas.text.trim();
      notas.dispose();

      if (confirmado != true || !context.mounted) return;

      try {
        await ref.read(servicioGuardiaProvider).cerrarTurno(
              notasParaElSiguiente: texto.isEmpty ? null : texto,
            );
        ref.invalidate(miTurnoProvider);
      } catch (falla) {
        final mensaje = Traductor.traducir(falla).mensaje;
        // Si el servidor dice que ya no hay turno, es idempotente: salimos
        // al login igual (ver nota más abajo en cerrarTurno).
        final yaEstabaCerrado = mensaje.toLowerCase().contains('ningún turno') ||
            mensaje.toLowerCase().contains('ningun turno') ||
            mensaje.toLowerCase().contains('sin turno');
        if (!yaEstabaCerrado) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('No se pudo cerrar el turno: $mensaje'),
              backgroundColor: Colores.rojo,
            ),
          );
          return;
        }
        ref.invalidate(miTurnoProvider);
      }

      await ref.read(servicioSesionProvider).salir();
      return;
    }

    // Sin turno abierto: confirmación simple, un tap.
    final seguro = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        content: const Text(
          'Vas a volver a la pantalla de inicio para que entre otro '
          'guardia con su usuario.',
          style: TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colores.grafito),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );

    if (seguro != true) return;
    await ref.read(servicioSesionProvider).salir();
  }
}

// ============================================================================
// EL BOTÓN DE LOS TRES PUNTITOS
// ============================================================================
// Va arriba a la derecha, en el encabezado de todas las pantallas del guardia.
// Es el lugar donde la gente busca las opciones de una app en el celular.
// ============================================================================

class MenuDelGuardia extends ConsumerWidget {
  const MenuDelGuardia({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(perfilProvider).valueOrNull;
    final turno = ref.watch(miTurnoProvider).valueOrNull;
    // Solo se ofrece cambiar de garita si la instalación tiene más de una.
    final variasGaritas =
        (ref.watch(puestosDisponiblesProvider).valueOrNull?.length ?? 0) > 1;

    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded),
      tooltip: 'Turno y sesión',
      position: PopupMenuPosition.under,
      onSelected: (elegido) {
        // El menú se cierra antes de abrir el cartel de confirmación
        switch (elegido) {
          case 'garita':
            AccionesDeTurno.cambiarDeGarita(context, ref);
          case 'turno':
            AccionesDeTurno.cerrarTurno(context, ref);
          case 'clave':
            context.push(Rutas.cambiarClave);
          case 'sesion':
            AccionesDeTurno.cerrarSesion(context, ref);
        }
      },
      itemBuilder: (context) => [
        // Quién está usando la app. En un cambio de guardia esto es lo primero
        // que hay que mirar: el que entra tiene que ver que todavía figura el
        // que se fue.
        PopupMenuItem<String>(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                perfil == null ? '…' : Formato.nombreCorto(perfil.nombreCompleto),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Colores.texto,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                turno == null
                    ? 'Sin turno abierto'
                    : '${turno.puntoAccesoNombre} · desde '
                        '${Formato.hora(turno.inicio)}',
                style: const TextStyle(fontSize: 11.5, color: Colores.textoSuave),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),

        if (turno != null && variasGaritas)
          const PopupMenuItem<String>(
            value: 'garita',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(Icons.swap_horiz_rounded, size: 20),
              title: Text('Cambiar de garita'),
              subtitle: Text('Seguís en turno, pasás a otro puesto'),
            ),
          ),
        if (turno != null)
          const PopupMenuItem<String>(
            value: 'turno',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(Icons.logout_rounded, size: 20),
              title: Text('Terminar turno'),
              subtitle: Text('Cerrás el turno y salís de la app'),
            ),
          ),
        const PopupMenuItem<String>(
          value: 'clave',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.password_rounded, size: 20),
            title: Text('Cambiar mi clave'),
            subtitle: Text('Elegir una contraseña propia'),
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// LA SALIDA DE LA PANTALLA DE ABRIR TURNO
// ============================================================================
// Esa pantalla no tiene encabezado, así que el menú de los tres puntitos no
// entra. Y es justo donde MÁS hace falta poder salir: el guardia que llega se
// encuentra con la sesión del que se fue todavía abierta, y necesita sacarla
// para poder entrar con la suya.
// ============================================================================

class SalirDeLaCuenta extends ConsumerWidget {
  const SalirDeLaCuenta({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(perfilProvider).valueOrNull;
    final nombre =
        perfil == null ? null : Formato.nombreCorto(perfil.nombreCompleto);

    return Column(
      children: [
        Text(
          nombre == null
              ? 'Estás por abrir turno'
              : 'Estás entrando como $nombre',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            color: Colors.white.withValues(alpha: 0.55),
          ),
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: () => AccionesDeTurno.cerrarSesion(context, ref),
          icon: const Icon(Icons.swap_horiz_rounded, size: 19),
          label: const Text(
            'No soy yo — cambiar de guardia',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          style: TextButton.styleFrom(
            foregroundColor: Colors.white.withValues(alpha: 0.9),
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// EN QUÉ INSTALACIÓN ESTOY HOY
// ============================================================================
// Casi ningún guardia lo ve: si atiende una sola instalación (el caso normal),
// este widget no dibuja nada. Es solo para los pocos que rotan entre dos, como
// Hector, Ivan o Riends. Va ANTES de elegir el puesto, porque de acá depende
// qué puestos aparecen para elegir.
// ============================================================================

class SelectorDeInstalacionGuardia extends ConsumerWidget {
  const SelectorDeInstalacionGuardia({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(atiendeVariasGuardiaProvider)) return const SizedBox.shrink();

    final instalaciones =
        ref.watch(misInstalacionesGuardiaProvider).valueOrNull ?? const [];
    final activa = instalaciones.where((i) => i.esLaActiva).firstOrNull;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(Medidas.redondeo),
        child: InkWell(
          borderRadius: BorderRadius.circular(Medidas.redondeo),
          onTap: () => _elegir(context, ref, instalaciones),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.apartment_rounded, color: Colors.white, size: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'HOY ESTOY EN',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.3,
                          color: Colors.white.withValues(alpha: 0.55),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        activa?.nombreParaMostrar ?? '…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Cambiar',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      SizedBox(width: 3),
                      Icon(Icons.unfold_more_rounded, size: 15, color: Colors.white),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _elegir(
    BuildContext context,
    WidgetRef ref,
    List<Instalacion> instalaciones,
  ) async {
    final elegida = await showModalBottomSheet<Instalacion>(
      context: context,
      backgroundColor: Colores.superficie,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colores.linea,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              const Text('¿En cuál trabajás hoy?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 30),
                child: Text(
                  'Elegí la instalación donde vas a hacer el turno de hoy. '
                  'Podés cambiar cuando quieras.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12.5, height: 1.4, color: Colores.textoSuave),
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: instalaciones.length,
                  itemBuilder: (context, n) {
                    final i = instalaciones[n];
                    return ListTile(
                      key: ValueKey(i.id),
                      onTap: () => Navigator.pop(context, i),
                      leading: Icon(
                        switch (i.tipo) {
                          'colegio' => Icons.school_rounded,
                          'empresa' => Icons.warehouse_rounded,
                          _ => Icons.apartment_rounded,
                        },
                        color: i.esLaActiva ? Colores.verdeOscuro : Colores.textoTenue,
                      ),
                      title: Text(
                        i.nombre,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: i.esLaActiva ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      subtitle: i.ciudad == null ? null : Text(i.ciudad!),
                      trailing: i.esLaActiva
                          ? const Icon(Icons.check_circle_rounded, color: Colores.verde)
                          : null,
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );

    if (elegida == null || elegida.esLaActiva || !context.mounted) return;

    try {
      await ref.read(servicioGuardiaProvider).cambiarDeInstalacion(elegida.id);
      if (!context.mounted) return;

      // Sin esto, la lista de puestos seguiría mostrando los de la
      // instalación anterior: puestosDisponibles() no filtra a mano, confía
      // en mi_condominio(), y esa función recién ahora devuelve la nueva.
      ref.invalidate(perfilProvider);
      ref.invalidate(misInstalacionesGuardiaProvider);
      ref.invalidate(puestosDisponiblesProvider);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ahora estás en ${elegida.nombre}.'),
          backgroundColor: Colores.grafito,
        ),
      );
    } catch (falla) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Traductor.traducir(falla).mensaje),
          backgroundColor: Colores.rojo,
        ),
      );
    }
  }
}
