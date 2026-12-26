// ============================================================================
// Tomass Seguridad — Pantalla 11 · Panel del guardia
// ============================================================================
// La primera pantalla del turno. Tiene que contestar de un vistazo, sin tocar
// nada: ¿hay algo que necesite mi atención ahora mismo?
//
// EL ORDEN NO ES CASUAL
//   1. Lo urgente primero (autos esperando), en rojo y grande.
//   2. Los números del día.
//   3. Quién está adentro del condominio  ← el dato que piden los bomberos.
//   4. Los últimos movimientos, que se actualizan solos.
//
// SI NO HAY NADA URGENTE, LA PRIMERA TARJETA DESAPARECE.
//   Un panel que siempre muestra una alerta enseña al guardia a ignorarlas.
// ============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../../config/tema.dart';
import '../../estado/proveedores.dart';
import '../../estado/proveedores_guardia.dart';
import '../../modelos/modelos.dart';
import '../../nucleo/errores.dart';
import '../../nucleo/formato.dart';
import '../../navegacion/rutas.dart';
import '../../nucleo/version_app.dart';
import '../../servicios/rastreador_guardia.dart';
import '../comunes/componentes.dart';
import 'acciones_de_turno.dart';
import 'pantalla_personas_dentro.dart';

/// El menú de turno y sesión (⋮) abre cartelitos que todavía no tienen versión
/// noche. Se arma siempre con el tema de día para que se lean bien, y solo el
/// ícono toma el color de la barra.
class _MenuSiempreClaro extends StatelessWidget {
  const _MenuSiempreClaro({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final dia = Tema.claro();
    return Theme(
      data: dia.copyWith(
        popupMenuTheme: PopupMenuThemeData(iconColor: color),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(foregroundColor: color),
        ),
      ),
      child: const MenuDelGuardia(),
    );
  }
}

class PantallaPanel extends ConsumerWidget {
  const PantallaPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final resumen = ref.watch(resumenProvider);
    final turno = ref.watch(miTurnoProvider).valueOrNull;
    final esAncho = MediaQuery.sizeOf(context).width >= 720;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: p.texto),
        actionsIconTheme: IconThemeData(color: p.texto),
        titleTextStyle: Theme.of(context)
            .appBarTheme
            .titleTextStyle
            ?.copyWith(color: p.texto),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: Container(
            height: 2,
            color: p.noche ? p.linea : Colores.dorado,
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Portería'),
            if (turno != null)
              Text(
                '${turno.puntoAccesoNombre} · desde ${Formato.hora(turno.inicio)}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                  color: p.textoSuave,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            tooltip: 'Chat de la instalación',
            onPressed: () => context.push(Rutas.chat),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualizar',
            onPressed: () {
              ref.invalidate(resumenProvider);
              ref.invalidate(ultimosAccesosProvider);
              ref.invalidate(personasDentroProvider);
            },
          ),
          _MenuSiempreClaro(color: p.texto),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(resumenProvider);
          ref.invalidate(ultimosAccesosProvider);
          ref.invalidate(personasDentroProvider);
          ref.invalidate(incidentesProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(Medidas.margen),
          children: [
            // ---- Estado del GPS ----
            // Aviso visible al guardia si el rastreador esta activo,
            // demorado o bloqueado. Antes esto era invisible: si Android
            // mataba el foreground service, ni el guardia ni el admin se
            // enteraban hasta que el mapa en vivo mostraba "Sin senal"
            // muchas horas despues.
            if (turno != null) ...[
              const _BannerEstadoGps(),
              const SizedBox(height: 14),
            ],

            // ---- Cola offline ----
            // Si hay ops pendientes de enviar al servidor (marcas de ronda,
            // encomiendas, etc. que se hicieron sin señal), aviso visible
            // con el conteo. Se vacía solo cuando vuelve internet; no hay
            // nada que el guardia tenga que hacer, es informativo.
            const _BannerColaOffline(),

            // ---- Los números ----
            //
            // La alerta de autos esperando se quitó del panel a pedido:
            // los autos se atienden desde la pestaña dedicada y no hace
            // falta que el panel llame la atención sobre eso.
            resumen.when(
              loading: () => SizedBox(
                height: 120,
                child: Center(
                  child: CircularProgressIndicator(color: p.acento),
                ),
              ),
              error: (falla, _) => AvisoDeError(
                problema: Traductor.traducir(falla),
                alReintentar: () => ref.invalidate(resumenProvider),
              ),
              data: (r) => _Numeros(resumen: r, enFila: esAncho),
            ),

            const SizedBox(height: 14),

            // Atajo al formulario de ingreso (solo navega; no registra nada).
            SizedBox(
              height: 56,
              child: ElevatedButton(
                onPressed: () => context.go(Rutas.accesoManual),
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  backgroundColor: p.acento,
                  foregroundColor:
                      p.noche ? const Color(0xFF04111A) : Colors.white,
                ),
                child: const Text('REGISTRAR INGRESO'),
              ),
            ),

            const SizedBox(height: 22),

            // ---- 3. Quién está adentro ----
            const _QuienEstaAdentro(),

            const SizedBox(height: 22),

            // ---- 4. Los últimos movimientos ----
            Row(
              children: [
                Text('ÚLTIMOS ACCESOS',
                    style: Theme.of(context).textTheme.labelSmall),
                const Spacer(),
                const Etiqueta(texto: 'En vivo', tono: TonoEtiqueta.bueno),
              ],
            ),
            const SizedBox(height: 9),
            const _UltimosAccesos(),

            const SizedBox(height: 18),
            // Versión instalada: sirve para saber si el guardia ya tiene la
            // actualización más nueva.
            Center(
              child: Text(
                'Versión: $etiquetaVersionApp',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
            const SizedBox(height: 26),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Los números del día
// ============================================================================

class _Numeros extends StatelessWidget {
  const _Numeros({required this.resumen, required this.enFila});

  final ResumenCondominio resumen;
  final bool enFila;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final tarjetas = <Widget>[
      _Numero(
        valor: '${resumen.accesosHoy}',
        etiqueta: 'Accesos hoy',
        icono: Icons.login_rounded,
        color: p.acento,
      ),
      _Numero(
        valor: '${resumen.personasDentro}',
        etiqueta: 'Personas dentro',
        icono: Icons.groups_rounded,
        color: p.verde,
      ),
      _Numero(
        valor: '${resumen.paquetesEnPorteria}',
        etiqueta: 'Paquetes',
        icono: Icons.inventory_2_rounded,
        color: p.naranja,
        alerta: resumen.paquetesAtrasados > 0,
        nota: resumen.paquetesAtrasados > 0
            ? '${resumen.paquetesAtrasados} atrasados'
            : null,
      ),
      _Numero(
        valor: '${resumen.incidentesAbiertos}',
        etiqueta: 'Novedades',
        icono: Icons.report_rounded,
        color: resumen.incidentesAbiertos > 0 ? p.rojo : Colores.dorado,
        alerta: resumen.incidentesAbiertos > 0,
      ),
    ];

    if (enFila) {
      return Row(
        children: [
          for (var i = 0; i < tarjetas.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: tarjetas[i]),
          ],
        ],
      );
    }

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.4,
      children: tarjetas,
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero({
    required this.valor,
    required this.etiqueta,
    required this.icono,
    required this.color,
    this.alerta = false,
    this.nota,
  });

  final String valor;
  final String etiqueta;
  final IconData icono;
  final Color color;
  final bool alerta;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    // Tarjeta del "centro de mando": barra de color a la izquierda, título en
    // mayúsculas chicas y el número grande con cifras de ancho fijo.
    final forma = BorderRadius.circular(Medidas.redondeo - 6);
    return Container(
      decoration: BoxDecoration(
        color: p.superficie,
        borderRadius: forma,
        border: Border.all(
          color: alerta ? color.withValues(alpha: 0.6) : p.linea,
          width: alerta ? 1.5 : 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: forma,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(icono, size: 16, color: p.textoSuave),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              etiqueta.toUpperCase(),
                              maxLines: 2,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: p.textoSuave,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        valor,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                          letterSpacing: -0.5,
                          color: color,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (nota != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            nota!,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: color,
                            ),
                          ),
                        ),
                    ],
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

// ============================================================================
// Quiénes están adentro del condominio
// ============================================================================
// PARA QUÉ SIRVE DE VERDAD: si hay un incendio y los bomberos preguntan cuánta
// gente queda adentro, esta lista es la respuesta.
//
// También marca las estadías raras: una visita que entró hace 14 horas y nunca
// salió es algo que conviene revisar.
// ============================================================================

class _QuienEstaAdentro extends ConsumerWidget {
  const _QuienEstaAdentro();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final dentro = ref.watch(personasDentroProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('QUIÉNES ESTÁN ADENTRO',
                style: Theme.of(context).textTheme.labelSmall),
            const Spacer(),
            Text(
              '${dentro.valueOrNull?.length ?? 0} personas',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: p.textoSuave,
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        dentro.when(
          loading: () => Card(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(color: p.acento),
              ),
            ),
          ),
          error: (falla, _) => AvisoDeError(
            problema: Traductor.traducir(falla),
            alReintentar: () => ref.invalidate(personasDentroProvider),
            compacto: true,
          ),
          data: (lista) {
            if (lista.isEmpty) {
              return Card(
                child: Padding(
                  padding: EdgeInsets.all(Medidas.margen),
                  child: Text(
                    'No hay nadie registrado dentro de ${ref.watch(palabrasProvider).laInstalacion} ahora mismo.',
                    style: TextStyle(fontSize: 13, color: p.textoSuave),
                  ),
                ),
              );
            }

            final raros = lista.where((p) => p['estadia_inusual'] == true).toList();

            return Card(
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (raros.isNotEmpty) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.naranja.withValues(alpha: 0.1),
                          borderRadius:
                              BorderRadius.circular(Medidas.redondeoChico),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.schedule_rounded,
                                size: 17, color: p.naranja),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                raros.length == 1
                                    ? '1 persona lleva mucho tiempo adentro. Conviene revisar.'
                                    : '${raros.length} personas llevan mucho tiempo adentro.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  color: p.naranja,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 11),
                    ],

                    // Se muestran los primeros; el resto se resume
                    for (final p in lista.take(6))
                      _FilaPersona(persona: p),

                    // Botón para ver la lista completa con búsqueda.
                    // Aparece siempre — no solo cuando hay más de 6 — porque
                    // en la pantalla completa el guardia puede filtrar por
                    // patente o unidad, que en el resumen no se puede.
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: SizedBox(
                        width: double.infinity,
                        child: TextButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const PantallaPersonasDentro(),
                            ),
                          ),
                          icon: const Icon(Icons.list_alt_rounded, size: 18),
                          label: Text(lista.length > 6
                              ? 'Ver los ${lista.length} — buscar por nombre, unidad o patente'
                              : 'Ver todos con búsqueda'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _FilaPersona extends StatelessWidget {
  const _FilaPersona({required this.persona});

  final Map<String, dynamic> persona;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final tipo = persona['persona_tipo']?.toString() ?? 'residente';
    final raro = persona['estadia_inusual'] == true;
    final entro = DateTime.tryParse(persona['entro_en']?.toString() ?? '');

    final (icono, nombreTipo) = switch (tipo) {
      'visita' => (Icons.person_add_alt_rounded, 'Visita'),
      'personal_servicio' => (Icons.handyman_rounded, 'Personal'),
      _ => (Icons.home_rounded, 'Residente'),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          Icon(icono, size: 16,
              color: raro ? p.naranja : p.textoSuave),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  persona['nombre']?.toString() ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  [
                    nombreTipo,
                    if (persona['unidad'] != null) 'unidad ${persona['unidad']}',
                    if (entro != null) 'entró ${Formato.haceCuanto(entro)}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: raro ? p.naranja : p.textoSuave,
                  ),
                ),
              ],
            ),
          ),
          if (persona['patente'] != null)
            Text(
              persona['patente'].toString(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: p.textoSuave,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// Los últimos accesos
// ============================================================================

class _UltimosAccesos extends ConsumerWidget {
  const _UltimosAccesos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final accesos = ref.watch(ultimosAccesosProvider);

    return accesos.when(
      loading: () => Card(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 30),
          child: Center(child: CircularProgressIndicator(color: p.acento)),
        ),
      ),
      error: (falla, _) => AvisoDeError(
        problema: Traductor.traducir(falla),
        alReintentar: () => ref.invalidate(ultimosAccesosProvider),
        compacto: true,
      ),
      data: (lista) {
        if (lista.isEmpty) {
          return Card(
            child: Padding(
              padding: EdgeInsets.all(Medidas.margen),
              child: Text(
                'Todavía no hay movimientos registrados hoy.',
                style: TextStyle(fontSize: 13, color: p.textoSuave),
              ),
            ),
          );
        }

        return Card(
          child: Column(
            children: [
              for (var i = 0; i < lista.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _FilaAcceso(movimiento: lista[i]),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _FilaAcceso extends StatelessWidget {
  const _FilaAcceso({required this.movimiento});

  final Movimiento movimiento;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final m = movimiento;
    final color = m.aprobado
        ? (m.esEntrada ? p.verde : p.acento)
        : p.rojo;

    // Tocar el registro abre un modal con la ficha completa: RUT sin
    // truncar, autorizador, motivo de denegación, guardia que lo registró,
    // hora exacta, y si fue offline. Antes esa data estaba en el modelo
    // pero no había forma de verla desde la app del guardia.
    return InkWell(
      onTap: () => _abrirDetalle(context, m),
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              m.esVehicular
                  ? Icons.directions_car_rounded
                  : Icons.directions_walk_rounded,
              size: 16,
              color: color,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Primera línea: nombre de la persona (o el tipo genérico si
                // no se registró nombre). Es lo primero que el guardia quiere
                // ver — reemplaza al texto genérico "Entrada peatonal" que
                // había antes y que no ayudaba a saber quién había pasado.
                Text(
                  (m.nombre != null && m.nombre!.isNotEmpty)
                      ? m.nombre!
                      : m.descripcion,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                // Segunda línea: RUT + unidad + autorizador cuando existen.
                // Todo con separador " · " para no repetir labels; el guardia
                // ya sabe qué es cada cosa a primera vista.
                if (m.rut != null && m.rut!.isNotEmpty ||
                    m.unidad != null && m.unidad!.isNotEmpty ||
                    m.autorizadoPor != null && m.autorizadoPor!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      [
                        if (m.rut != null && m.rut!.isNotEmpty)
                          Formato.rut(m.rut),
                        if (m.unidad != null && m.unidad!.isNotEmpty) m.unidad!,
                        if (m.autorizadoPor != null &&
                            m.autorizadoPor!.isNotEmpty)
                          'autorizó ${m.autorizadoPor}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.texto,
                      ),
                    ),
                  ),
                // Tercera línea: cuándo, tipo de acceso, punto de acceso.
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    [
                      Formato.cuandoRelativo(m.ocurridoEn),
                      m.descripcion.toLowerCase(),
                      if (m.puntoAcceso != null) m.puntoAcceso!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: p.textoSuave,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (m.patente != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                m.patente!,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: p.textoSuave,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          // Sello claro de ENTRÓ / SALIÓ: para que el guardia distinga de un
          // vistazo quién entró y quién salió, y pueda confirmar que una salida
          // quedó bien registrada. El color del ícono ya ayuda, pero el sello
          // no deja lugar a dudas. Un acceso denegado (raro a mano) manda.
          if (!m.aprobado)
            const Etiqueta(texto: 'Denegado', tono: TonoEtiqueta.malo)
          else if (m.esEntrada)
            const Etiqueta(
              texto: 'Entró',
              tono: TonoEtiqueta.bueno,
              icono: Icons.login_rounded,
            )
          else
            const Etiqueta(
              texto: 'Salió',
              tono: TonoEtiqueta.neutro,
              icono: Icons.logout_rounded,
            ),
        ],
      ),
      ),
    );
  }

  static Future<void> _abrirDetalle(BuildContext context, Movimiento m) {
    final p = Paleta.de(context);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.superficie,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _DetalleMovimiento(movimiento: m),
    );
  }
}

class _DetalleMovimiento extends StatelessWidget {
  const _DetalleMovimiento({required this.movimiento});

  final Movimiento movimiento;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(context);
    final m = movimiento;
    final color = m.aprobado
        ? (m.esEntrada ? p.verde : p.acento)
        : p.rojo;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: p.linea,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Título con nombre y estado
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    m.esVehicular
                        ? Icons.directions_car_rounded
                        : Icons.directions_walk_rounded,
                    size: 22,
                    color: color,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (m.nombre != null && m.nombre!.isNotEmpty)
                            ? m.nombre!
                            : m.descripcion,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        m.descripcion,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: p.textoSuave,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!m.aprobado)
                  const Etiqueta(
                      texto: 'Denegado', tono: TonoEtiqueta.malo),
                if (m.sincronizadoOffline) ...[
                  const SizedBox(width: 6),
                  const Etiqueta(
                      texto: 'Offline', tono: TonoEtiqueta.neutro),
                ],
              ],
            ),

            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 12),

            _fila(p, 'Hora', Formato.fechaYHora(m.ocurridoEn)),
            if (m.rut != null && m.rut!.isNotEmpty)
              _fila(p, 'RUT', Formato.rut(m.rut)),
            if (m.unidad != null && m.unidad!.isNotEmpty)
              _fila(p, 'Unidad', m.unidad!),
            if (m.patente != null && m.patente!.isNotEmpty)
              _fila(p, 'Patente', m.patente!),
            if (m.puntoAcceso != null)
              _fila(p, 'Punto de acceso', m.puntoAcceso!),
            if (m.autorizadoPor != null && m.autorizadoPor!.isNotEmpty)
              _fila(p, 'Autorizó', m.autorizadoPor!),
            if (m.nombreGuardia != null)
              _fila(p, 'Registrado por', m.nombreGuardia!),
            if (m.motivoDenegacion != null && m.motivoDenegacion!.isNotEmpty)
              _fila(p, 'Motivo de denegación', m.motivoDenegacion!,
                  color: p.rojo),
          ],
        ),
      ),
    );
  }

  Widget _fila(Paleta p, String label, String valor, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: p.textoSuave,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              valor,
              style: TextStyle(
                fontSize: 13.5,
                color: color ?? p.texto,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// BANNER DE ESTADO DEL GPS
// ============================================================================
// Le dice al guardia — y de rebote al admin que le pregunte — si el rastreador
// esta mandando la posicion o si algo esta roto. Antes eso era invisible:
// solo el admin lo notaba dias despues mirando el mapa en vivo. Ahora si
// falta un permiso, el guardia lo ve en la primera pantalla del turno.
//
// Se refresca cada 30 s con un Timer local para que el "hace X min" quede
// al dia y para que el estado pase a demorado sin necesidad de que llegue
// una posicion nueva.
// ============================================================================

class _BannerEstadoGps extends ConsumerStatefulWidget {
  const _BannerEstadoGps();

  @override
  ConsumerState<_BannerEstadoGps> createState() => _EstadoBannerGps();
}

class _EstadoBannerGps extends ConsumerState<_BannerEstadoGps> {
  Timer? _refresco;

  @override
  void initState() {
    super.initState();
    // Timer solo para forzar rebuild y para que el rastreador evalue si
    // ya paso al estado "demorado". No dispara ningun GPS.
    _refresco = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      ref.read(rastreadorGuardiaProvider).evaluarDemora();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _refresco?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rastreador = ref.watch(rastreadorGuardiaProvider);

    return ValueListenableBuilder<EstadoRastreador>(
      valueListenable: rastreador.estado,
      builder: (context, estado, _) {
        return ValueListenableBuilder<DateTime?>(
          valueListenable: rastreador.ultimoEnvio,
          builder: (context, ultimo, __) => _pintar(context, estado, ultimo),
        );
      },
    );
  }

  Widget _pintar(BuildContext context, EstadoRastreador estado, DateTime? ultimo) {
    final p = Paleta.de(context);
    final (color, icono, titulo, detalle) = switch (estado) {
      EstadoRastreador.apagado => (
          p.textoSuave,
          Icons.gps_off_outlined,
          'GPS apagado',
          'El rastreador no está corriendo.',
        ),
      EstadoRastreador.bloqueado => (
          p.rojo,
          Icons.location_disabled_rounded,
          'GPS bloqueado',
          'Faltan permisos. Tocá "Abrir ajustes" y activá Ubicación '
              'en Permitir todo el tiempo.',
        ),
      EstadoRastreador.esperandoPrimera => (
          p.naranja,
          Icons.gps_not_fixed_rounded,
          'Buscando señal',
          'Puede tardar hasta 1 minuto en dar la primera posición.',
        ),
      EstadoRastreador.activo => (
          p.verde,
          Icons.gps_fixed_rounded,
          'GPS activo',
          ultimo == null
              ? 'Enviando ubicación al panel del admin.'
              : 'Última posición ${_haceCuanto(ultimo)}.',
        ),
      EstadoRastreador.demorado => (
          p.naranja,
          Icons.gps_not_fixed_rounded,
          'GPS demorado',
          ultimo == null
              ? 'No mandaste posición todavía. Revisá permisos y señal.'
              : 'Última posición ${_haceCuanto(ultimo)}. '
                  'Puede ser mala señal o Android matando la app.',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(Medidas.redondeoChico),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 22, color: color),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detalle,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: p.texto,
                  ),
                ),
                // Cuando el GPS está BLOQUEADO ofrecemos un botón que
                // abre directo la pantalla de permisos de la app. Cada
                // fabricante (Xiaomi, Samsung, etc.) esconde ese menú en
                // un lugar distinto — con un tap el guardia va derecho.
                if (estado == EstadoRastreador.bloqueado) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.settings_rounded, size: 16),
                      label: const Text('Abrir ajustes'),
                      style: FilledButton.styleFrom(
                        backgroundColor: color,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      onPressed: () => ph.openAppSettings(),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "hace 15 s", "hace 2 min", "hace 1 h 20 min".
  static String _haceCuanto(DateTime cuando) {
    final delta = DateTime.now().difference(cuando);
    if (delta.inSeconds < 60) return 'hace ${delta.inSeconds} s';
    if (delta.inMinutes < 60) return 'hace ${delta.inMinutes} min';
    final horas = delta.inHours;
    final min = delta.inMinutes % 60;
    return min == 0 ? 'hace $horas h' : 'hace $horas h $min min';
  }
}

// ============================================================================
// BANNER DE COLA OFFLINE
// ============================================================================
// Si hay operaciones encoladas (acciones del guardia que no se pudieron
// mandar al servidor por falta de señal), muestra un card con el conteo.
// Si el conteo es 0, no se renderiza nada — no gastar píxeles en algo que
// no está pasando. Se actualiza solo via el stream de la cola.
// ============================================================================

class _BannerColaOffline extends ConsumerWidget {
  const _BannerColaOffline();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Paleta.de(context);
    final conteo = ref.watch(conteoPendientesProvider).valueOrNull ?? 0;
    if (conteo == 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        color: p.naranja.withValues(alpha: 0.12),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeo),
          side: BorderSide(
            color: p.naranja.withValues(alpha: 0.35),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.cloud_off_rounded,
                  color: p.naranja, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      conteo == 1
                          ? '1 acción esperando internet'
                          : '$conteo acciones esperando internet',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: p.naranja,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Se van a mandar solas apenas vuelva la señal.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.textoSuave,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
