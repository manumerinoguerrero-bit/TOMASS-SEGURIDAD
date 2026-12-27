// ============================================================================
// Tomass Seguridad — El menú del guardia
// ============================================================================
// Envuelve las pantallas de portería y les pone el menú.
//
// SE ADAPTA AL APARATO, Y ESO IMPORTA
//   Los guardias usan su CELULAR PERSONAL, no una tablet del condominio. Pero
//   algún condominio puede poner una tablet en la garita. Así que:
//
//     Celular (angosto)  → menú de pestañas abajo, al alcance del pulgar
//     Tablet (ancho)     → menú lateral, que deja más alto para las tarjetas
//
// EL GLOBITO ROJO DE "AUTOS" ES LO MÁS IMPORTANTE DEL MENÚ
//   Si hay un auto esperando y el guardia está en otra pantalla, ese número es
//   lo único que se lo dice. Por eso se pinta rojo y no naranja.
// ============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/tema.dart';
import '../../estado/modo_visual.dart';
import '../../estado/proveedores.dart';
import '../../estado/proveedores_guardia.dart';
import '../../nucleo/formato.dart';
import '../../navegacion/rutas.dart';
import '../arriendos/fila_mas_arriendos.dart';
import '../comunes/selector_modo_visual.dart';
import 'acciones_de_turno.dart';

class ContenedorGuardia extends ConsumerStatefulWidget {
  const ContenedorGuardia({super.key, required this.hijo});

  final Widget hijo;

  @override
  ConsumerState<ContenedorGuardia> createState() => _EstadoContenedorGuardia();
}

class _EstadoContenedorGuardia extends ConsumerState<ContenedorGuardia>
    with WidgetsBindingObserver {
  // Los dos temas se arman una sola vez (armarlos cuesta).
  final ThemeData _temaDia = Tema.claro();
  final ThemeData _temaDiaB = Tema.diaB();
  final ThemeData _temaNoche = Tema.noche();

  @override
  void initState() {
    super.initState();
    // El guardia puede usar tablet en horizontal, así que acá NO se bloquea la
    // orientación. (Las pantallas del residente sí la bloquean en vertical.)
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    // Al armarse el shell del guardia se instancia el rastreador GPS. El
    // rastreador se enciende SOLO cuando hay turno abierto (escucha
    // miTurnoProvider) y se apaga automáticamente cuando se cierra.
    ref.read(rastreadorGuardiaProvider);
    // Le avisamos al servidor qué APK tiene este teléfono (informativo).
    unawaited(ref.read(servicioGuardiaProvider).registrarVersionApp());
    // El vigilante de geocercas también vive acá, a nivel del shell, para que
    // la auto-marca de rondas siga funcionando aunque el guardia esté en otra
    // pestaña o con la pantalla apagada.
    ref.read(vigilanteDeRondaProvider);
    // Escuchamos el ciclo de vida para re-validar el turno al volver del fondo
    // (ver _revalidarTurno).
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed) _revalidarTurno();
  }

  // ==========================================================================
  // EL TURNO NO SE PUEDE QUEDAR "ABIERTO EN FALSO"
  // ==========================================================================
  // El turno abierto vive en memoria (miTurnoProvider) y, mientras la app
  // está en segundo plano, puede cerrarse en el SERVIDOR sin que el teléfono
  // se entere: fin de turno, la administración lo cierra, u otro aparato.
  //
  // Si eso pasa, el panel se sigue viendo como si hubiera turno, pero cada
  // acción contra el servidor (anotar un ingreso) falla con "abrí tu turno" y
  // el guardia queda trabado sin saber por qué. Reportado el 17/11/2026:
  // Nevenka no podía registrar un ingreso aunque el panel le mostraba el turno
  // abierto — en el servidor estaba cerrado hacía horas.
  //
  // Al volver del fondo le volvemos a preguntar al servidor EN SILENCIO. Si el
  // turno sigue abierto, no tocamos nada (no hay parpadeo). Si se cerró,
  // refrescamos miTurnoProvider: al quedar en null, el router manda solo al
  // guardia a abrir turno de nuevo. Sin señal no hacemos nada: se re-valida en
  // el próximo retorno del fondo.
  Future<void> _revalidarTurno() async {
    if (ref.read(miTurnoProvider).valueOrNull == null) return;
    try {
      final real = await ref.read(servicioGuardiaProvider).miTurnoAbierto();
      if (real == null && mounted) {
        await _avisarCierreAutomatico();
        if (mounted) ref.invalidate(miTurnoProvider);
      }
    } catch (_) {
      // Sin señal o error de red: dejamos el estado como está.
    }
  }

  // Último cerrado_en ya avisado, para no repetir el mismo aviso.
  DateTime? _ultimoCierreAvisado;

  /// Si el turno lo cerró el servidor, se lo explica al guardia. Silencioso
  /// ante cualquier falla: nunca debe impedir el flujo normal.
  Future<void> _avisarCierreAutomatico() async {
    try {
      // Se toma el mensajero antes del await: tras invalidar el turno el
      // router puede desmontar este widget, pero el aviso debe seguir visible.
      final mensajero = ScaffoldMessenger.maybeOf(context);
      final cierre =
          await ref.read(servicioGuardiaProvider).ultimoCierreAutomatico();
      if (cierre == null || mensajero == null) return;
      final cerradoEn = cierre['cerrado_en'] as DateTime;
      if (_ultimoCierreAvisado == cerradoEn) return;
      final texto = switch (cierre['motivo']) {
        'relevo' => 'Otro guardia abrió turno y el sistema cerró el tuyo.',
        'sin_senal' =>
          'El sistema cerró tu turno porque tu teléfono dejó de dar señal.',
        'tiempo_maximo' =>
          'El sistema cerró tu turno por pasar el máximo de horas.',
        'se_fue' =>
          'El sistema cerró tu turno porque saliste de la instalación.',
        _ => null,
      };
      if (texto == null) return;
      _ultimoCierreAvisado = cerradoEn;
      mensajero.showSnackBar(SnackBar(
        content: Text(texto),
        duration: const Duration(seconds: 12),
        behavior: SnackBarBehavior.floating,
        showCloseIcon: true,
      ));
    } catch (_) {
      // El aviso es informativo: si falla, seguimos como antes.
    }
  }

  /// El menú del guardia. Cambió al nuevo modelo de empresa de seguridad:
  ///
  ///   Antes había pestañas de "Autos" (cola de barrera), "Escanear" (QR de
  ///   residente) y "Visitas" (esperando autorización del residente), que
  ///   servían al modelo condominio-autogestionado. En el modelo Tomass eso
  ///   no aplica: la administradora del edificio no atiende el sistema en
  ///   vivo, y los guardias registran los ingresos ellos mismos.
  ///
  ///   Por eso el menú actual es más corto y directo: Inicio + Registrar
  ///   ingreso + Rondas + Encomiendas + Novedades.
  ///
  ///   La opción "anota" sigue existiendo pero se muestra como "Registrar":
  ///   es el formulario a mano para dar entrada/salida a personas y
  ///   vehículos (con foto de patente y datos básicos).
  // Con 6 pestañas los nombres largos ("Mis turnos", "Registrar", "Novedades")
  // no entraban en el espacio del bottom nav y se partían en dos líneas feas
  // ("Registra" / "r"). Para que no pase: etiquetas cortas de UNA palabra y
  // una sola. El guardia reconoce el ícono rápido y el texto solo refuerza.
  List<_Opcion> _opcionesDe({required bool rondas}) => [
        const _Opcion(
            Rutas.panel, 'Inicio', Icons.home_outlined, Icons.home_rounded),
        const _Opcion(Rutas.accesoManual, 'Ingreso',
            Icons.edit_note_outlined, Icons.edit_note_rounded),
        if (rondas)
          const _Opcion(Rutas.rondas, 'Rondas', Icons.route_outlined,
              Icons.route_rounded),
        // Paquetes usa local_mall (bolsa) en vez de inventory_2 (caja con tapa)
        // porque inventory_2 tiene una tapa alta que lo hacia verse mas arriba
        // que los demas iconos en la barra. local_mall esta mejor alineado.
        const _Opcion(Rutas.paquetesGuardia, 'Paquetes',
            Icons.local_mall_outlined, Icons.local_mall_rounded),
        const _Opcion(Rutas.incidentes, 'Avisos', Icons.report_outlined,
            Icons.report_rounded),
        const _Opcion(Rutas.misTurnos, 'Turnos',
            Icons.calendar_month_outlined, Icons.calendar_month_rounded),
      ];

  int _indiceActualDe(List<_Opcion> opciones) {
    final donde = GoRouterState.of(context).matchedLocation;
    final i = opciones.indexWhere((o) => o.ruta == donde);
    return i < 0 ? 0 : i;
  }

  void _irA(List<_Opcion> opciones, int indice) {
    final destino = opciones[indice].ruta;
    if (destino != GoRouterState.of(context).matchedLocation) {
      context.go(destino);
    }
  }

  // Las dos acciones viven en acciones_de_turno.dart y no acá, porque tienen
  // que estar disponibles también desde las pantallas sueltas del guardia.
  Future<void> _cerrarTurno() => AccionesDeTurno.cerrarTurno(context, ref);
  Future<void> _salirDeLaApp() => AccionesDeTurno.cerrarSesion(context, ref);

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final esTablet = ancho >= 720;

    // El menú se arma según lo que necesita ESTE guardia en SU puesto.
    // Solo miramos si hay rondas configuradas: el resto (Registrar,
    // Portería, Novedades) aparece siempre en el nuevo modelo.
    final opciones = _opcionesDe(
      rondas: ref.watch(hayRondasProvider),
    );
    final indiceActual = _indiceActualDe(opciones);

    final paquetes =
        ref.watch(resumenProvider).valueOrNull?.paquetesEnPorteria ?? 0;
    final novedades = ref.watch(incidentesAbiertosProvider);
    final pendientesEnCola =
        ref.watch(conteoPendientesProvider).valueOrNull ?? 0;

    final avisos = <String, int>{
      Rutas.paquetesGuardia: paquetes,
      Rutas.incidentes: novedades,
    };

    // El cuerpo con un banner arriba cuando hay ops guardadas sin red.
    // Se mantiene fijo encima de cada pantalla para que el guardia no se
    // olvide que esas entregas/novedades todavía no llegaron al servidor.
    final cuerpoConBanner = pendientesEnCola > 0
        ? Column(
            children: [
              _BannerPendientes(cuantos: pendientesEnCola),
              Expanded(child: widget.hijo),
            ],
          )
        : widget.hijo;

    if (esTablet) {
      return Scaffold(
        body: Row(
          children: [
            _MenuLateral(
              opciones: opciones,
              indiceActual: indiceActual,
              avisos: avisos,
              alElegir: (i) => _irA(opciones, i),
              alCerrarTurno: _cerrarTurno,
              alSalir: _salirDeLaApp,
            ),
            Expanded(child: cuerpoConBanner),
          ],
        ),
      );
    }

    // ---- Celular: barra de abajo con 5 botones ----
    // Inicio, Ingreso, Rondas y Paquetes van directo. "Más" abre una hoja con
    // Avisos, Turnos y el selector de modo día/noche. Con 6 botones el texto de
    // "Paquetes" se partía en dos líneas y su ícono quedaba más arriba.
    final noche = ref.watch(esNocheProvider);
    final tema = noche ? _temaNoche : _temaDia;
    // Pantallas ya pasadas al diseño día/noche. Las demás siguen en modo día.
    const rutasConNoche = {
      Rutas.panel,
      Rutas.accesoManual,
      Rutas.rondas,
      Rutas.paquetesGuardia,
      Rutas.incidentes,
      Rutas.misTurnos,
    };
    final enInicio =
        rutasConNoche.contains(GoRouterState.of(context).matchedLocation);
    final principales = opciones
        .where((o) => o.ruta != Rutas.incidentes && o.ruta != Rutas.misTurnos)
        .toList();
    final enMas = opciones
        .where((o) => o.ruta == Rutas.incidentes || o.ruta == Rutas.misTurnos)
        .any((o) => o.ruta == GoRouterState.of(context).matchedLocation);
    final iPrincipal =
        principales.indexWhere((o) => o.ruta == opciones[indiceActual].ruta);
    final indiceBarra =
        enMas ? principales.length : (iPrincipal < 0 ? 0 : iPrincipal);

    // El tema de noche rige la barra y las pantallas ya rediseñadas.
    return Theme(
      data: tema,
      child: Builder(
        builder: (contextoTema) => Scaffold(
          body: Theme(
            data: enInicio ? (noche ? _temaNoche : _temaDiaB) : _temaDia,
            child: cuerpoConBanner,
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: indiceBarra,
            onDestinationSelected: (i) {
              if (i == principales.length) {
                _abrirMas(contextoTema, novedades);
              } else {
                _irA(principales, i);
              }
            },
            destinations: [
              for (final o in principales)
                NavigationDestination(
                  icon: _ConGlobito(
                    cuantos: avisos[o.ruta] ?? 0,
                    urgente: false,
                    child: Icon(o.iconoApagado),
                  ),
                  selectedIcon: _ConGlobito(
                    cuantos: avisos[o.ruta] ?? 0,
                    urgente: false,
                    child: Icon(o.iconoEncendido),
                  ),
                  label: o.nombre,
                ),
              NavigationDestination(
                icon: _ConGlobito(
                  cuantos: novedades,
                  urgente: false,
                  child: const Icon(Icons.menu_rounded),
                ),
                selectedIcon: _ConGlobito(
                  cuantos: novedades,
                  urgente: false,
                  child: const Icon(Icons.menu_rounded),
                ),
                label: 'Más',
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// La hoja de "Más": Avisos, Turnos y el modo día/noche.
  void _abrirMas(BuildContext contexto, int novedades) {
    showModalBottomSheet<void>(
      context: contexto,
      showDragHandle: true,
      builder: (hoja) {
        final p = Paleta.de(hoja);
        Widget fila(IconData icono, String texto, String ruta, {int avisos = 0}) {
          return ListTile(
            leading: _ConGlobito(cuantos: avisos, child: Icon(icono, color: p.acento)),
            title: Text(
              texto,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, color: p.texto),
            ),
            trailing: Icon(Icons.chevron_right_rounded, color: p.textoSuave),
            onTap: () {
              Navigator.of(hoja).pop();
              context.go(ruta);
            },
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                fila(Icons.report_outlined, 'Avisos', Rutas.incidentes,
                    avisos: novedades),
                fila(Icons.calendar_month_outlined, 'Mis turnos',
                    Rutas.misTurnos),
                FilaMasArriendos(hoja: hoja, contextoPantalla: context),
                Divider(color: p.linea),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: SelectorModoVisual(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Opcion {
  const _Opcion(this.ruta, this.nombre, this.iconoApagado, this.iconoEncendido);

  final String ruta;
  final String nombre;
  final IconData iconoApagado;
  final IconData iconoEncendido;
}

// ============================================================================
// El menú lateral, para tablet
// ============================================================================

class _MenuLateral extends ConsumerWidget {
  const _MenuLateral({
    required this.opciones,
    required this.indiceActual,
    required this.avisos,
    required this.alElegir,
    required this.alCerrarTurno,
    required this.alSalir,
  });

  final List<_Opcion> opciones;
  final int indiceActual;
  final Map<String, int> avisos;
  final void Function(int) alElegir;
  final VoidCallback alCerrarTurno;
  final VoidCallback alSalir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(perfilProvider).valueOrNull;
    final turno = ref.watch(miTurnoProvider).valueOrNull;

    return Container(
      width: 196,
      color: Colores.grafito,
      child: SafeArea(
        child: Column(
          children: [
            // ---- Quién soy y dónde estoy ----
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 18, 15, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tomass',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    perfil == null
                        ? '…'
                        : Formato.nombreCorto(perfil.nombreCompleto),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 12,
                    ),
                  ),
                  if (turno != null) ...[
                    const SizedBox(height: 9),
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colores.verde.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.circle,
                              size: 7, color: Colores.verde),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              turno.puntoAccesoNombre,
                              maxLines: 2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const Divider(color: Colors.white24, height: 1),
            const SizedBox(height: 8),

            // ---- Las opciones ----
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                children: [
                  for (var i = 0; i < opciones.length; i++)
                    _ItemLateral(
                      opcion: opciones[i],
                      activa: i == indiceActual,
                      cuantos: avisos[opciones[i].ruta] ?? 0,
                      urgente: false,
                      alTocar: () => alElegir(i),
                    ),
                ],
              ),
            ),

            // ---- Pie: cerrar turno y salir ----
            const Divider(color: Colors.white24, height: 1),
            Padding(
              padding: const EdgeInsets.all(9),
              child: Column(
                children: [
                  if (turno != null)
                    _BotonDePie(
                      icono: Icons.logout_rounded,
                      texto: 'Cerrar turno',
                      alTocar: alCerrarTurno,
                    ),
                  _BotonDePie(
                    icono: Icons.power_settings_new_rounded,
                    texto: 'Salir de la app',
                    alTocar: alSalir,
                  ),
                  if (turno != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Turno desde ${Formato.hora(turno.inicio)}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.4),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemLateral extends StatelessWidget {
  const _ItemLateral({
    required this.opcion,
    required this.activa,
    required this.cuantos,
    required this.urgente,
    required this.alTocar,
  });

  final _Opcion opcion;
  final bool activa;
  final int cuantos;
  final bool urgente;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: activa ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: alTocar,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
            child: Row(
              children: [
                Icon(
                  activa ? opcion.iconoEncendido : opcion.iconoApagado,
                  size: 20,
                  color: activa
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.72),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    opcion.nombre,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: activa ? FontWeight.w700 : FontWeight.w500,
                      color: activa
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                ),
                if (cuantos > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    constraints: const BoxConstraints(minWidth: 20),
                    decoration: BoxDecoration(
                      color: urgente ? Colores.rojo : Colores.naranja,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Text(
                      '$cuantos',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BotonDePie extends StatelessWidget {
  const _BotonDePie({
    required this.icono,
    required this.texto,
    required this.alTocar,
  });

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: alTocar,
      borderRadius: BorderRadius.circular(7),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Icon(icono, size: 17, color: Colors.white.withValues(alpha: 0.7)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                texto,
                style: TextStyle(
                  fontSize: 12.5,
                  color: Colors.white.withValues(alpha: 0.75),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// El globito con el número
// ============================================================================
// El de "Autos" va en ROJO y el resto en naranja, a propósito: si hay un auto
// esperando en la barrera, ese número es lo único que se lo dice al guardia
// cuando está en otra pantalla.
// ============================================================================

class _ConGlobito extends StatelessWidget {
  const _ConGlobito({
    required this.cuantos,
    required this.child,
    this.urgente = false,
  });

  final int cuantos;
  final Widget child;
  final bool urgente;

  @override
  Widget build(BuildContext context) {
    if (cuantos <= 0) return child;

    return Badge.count(
      count: cuantos,
      backgroundColor: urgente ? Colores.rojo : Colores.naranja,
      textColor: Colors.white,
      child: child,
    );
  }
}

// ============================================================================
// Banner de operaciones pendientes de envío
// ============================================================================
// Aparece FIJO arriba del cuerpo cuando el sincronizador tiene cosas sin
// mandar (entregas, novedades, accesos que se registraron sin red). El
// guardia necesita saberlo porque hasta que no vuelva la conexión esas
// operaciones no están respaldadas en el servidor — si pierde el teléfono,
// se pierden. Al reconectar el sincronizador vacía la cola solo y el
// banner desaparece.
// ============================================================================

class _BannerPendientes extends StatelessWidget {
  const _BannerPendientes({required this.cuantos});

  final int cuantos;

  @override
  Widget build(BuildContext context) {
    final uno = cuantos == 1;
    return Material(
      color: Colores.naranja.withValues(alpha: 0.14),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 18,
                color: Colores.naranjaOscuro,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  uno
                      ? '1 operacion guardada sin conexion. Se enviara cuando '
                          'vuelva la red.'
                      : '$cuantos operaciones guardadas sin conexion. '
                          'Se enviaran cuando vuelva la red.',
                  style: const TextStyle(
                    color: Colores.naranjaOscuro,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
