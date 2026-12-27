// ============================================================================
// Tomass Seguridad — Administrador · Informe de arriendos
// ============================================================================
// Pedido de Manuel: sacar informes de los arriendos de espacios comunes por
// DÍA, SEMANA o MES, en PDF y en planilla (Excel).
//
//   * Selector Día / Semana / Mes con flechas (anterior / siguiente) y "Hoy".
//   * Selector de instalación (las del administrador) y de espacio (opcional).
//   * La lista del período con totales: cantidad, garantías recibidas,
//     descuentos y total devuelto.
//   * Exportar PDF y Exportar Excel (CSV con separador ; y BOM: abre en
//     columnas y con acentos bien en Excel).
//
// Solo LEE (RPC arriendos_listar). Día = 00:00 a 24:00 de Chile, semana de
// lunes a domingo, mes calendario.
//
// Archivo nuevo. Usa el tema día/noche de las pantallas de arriendos.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/tema.dart';
import '../../estado/proveedores_admin.dart';
import '../../modelos/admin.dart';
import '../../nucleo/errores.dart';
import '../../servicios/informe_arriendos_datos.dart';
import '../../servicios/informe_arriendos_pdf.dart';
import '../arriendos/arriendos_comunes.dart';
import 'pantalla_detalle_arriendo_admin.dart';

/// Clave de la consulta: (instalación o null=todas, tipo, día de referencia).
typedef _Consulta = (String?, TipoPeriodo, DateTime);

final _filasInformeProvider = FutureProvider.autoDispose
    .family<List<FilaInformeArriendo>, _Consulta>((ref, c) {
  return ref.watch(servicioInformeArriendosProvider).listar(
        instalacionId: c.$1,
        periodo: PeriodoInforme.de(c.$2, c.$3),
      );
});

class PantallaInformeArriendos extends ConsumerStatefulWidget {
  const PantallaInformeArriendos({super.key});

  /// Se abre por encima del panel, con el tema de día o de noche.
  static Route<void> ruta() => MaterialPageRoute<void>(
        builder: (_) =>
            const ConTemaArriendos(hijo: PantallaInformeArriendos()),
      );

  @override
  ConsumerState<PantallaInformeArriendos> createState() =>
      _EstadoPantallaInforme();
}

class _EstadoPantallaInforme extends ConsumerState<PantallaInformeArriendos> {
  TipoPeriodo _tipo = TipoPeriodo.dia;
  DateTime _referencia = ZonaChile.hoy();

  /// null = todas las instalaciones del administrador.
  String? _instalacionId;
  bool _instalacionElegida = false;
  String? _espacioId;
  bool _exportando = false;

  PeriodoInforme get _periodo => PeriodoInforme.de(_tipo, _referencia);

  void _mover(PeriodoInforme p) => setState(() {
        _referencia = p.referencia;
      });

  Future<void> _elegirFecha() async {
    final h = ZonaChile.hoy();
    final elegida = await showDatePicker(
      context: context,
      initialDate: _referencia,
      firstDate: DateTime(2024),
      lastDate: DateTime(h.year + 2, 12, 31),
      locale: const Locale('es'),
      helpText: switch (_tipo) {
        TipoPeriodo.dia => 'Elige el día',
        TipoPeriodo.semana => 'Elige un día de la semana',
        TipoPeriodo.mes => 'Elige un día del mes',
      },
    );
    if (elegida == null) return;
    setState(() =>
        _referencia = DateTime.utc(elegida.year, elegida.month, elegida.day));
  }

  // --------------------------------------------------------------------------
  // Exportar
  // --------------------------------------------------------------------------
  String _nombreInstalacion(List<Instalacion> mias) {
    if (_instalacionId == null) {
      return mias.length == 1 ? mias.first.nombre : 'Todas mis instalaciones';
    }
    return mias
        .firstWhere((i) => i.id == _instalacionId,
            orElse: () => Instalacion(
                id: '', nombre: 'Instalación', tipo: '', esLaActiva: false))
        .nombre;
  }

  String _archivo(String instalacion, String ext) {
    final limpio = instalacion
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return 'arriendos-$limpio-${_periodo.codigoArchivo}.$ext';
  }

  Future<void> _exportar(
    bool pdf,
    List<FilaInformeArriendo> filas,
    List<Instalacion> mias,
  ) async {
    setState(() => _exportando = true);
    try {
      final instalacion = _nombreInstalacion(mias);
      final totales = TotalesInforme.de(filas);
      final periodo = _periodo;
      final espacio = _espacioId == null
          ? null
          : filas
              .firstWhere((f) => f.espacioId == _espacioId)
              .espacioNombre;
      if (pdf) {
        final bytes = await InformeArriendosPdf.armar(
          periodo: periodo,
          instalacion: instalacion,
          filas: filas,
          totales: totales,
          espacio: espacio,
        );
        await Printing.sharePdf(
            bytes: bytes, filename: _archivo(instalacion, 'pdf'));
      } else {
        final bytes = CsvInformeArriendos.armar(
          titulo: periodo.titulo,
          instalacion: espacio == null ? instalacion : '$instalacion · $espacio',
          filas: filas,
          totales: totales,
        );
        await Share.shareXFiles(
          [
            XFile.fromData(bytes,
                mimeType: 'text/csv', name: _archivo(instalacion, 'csv')),
          ],
          subject: 'Arriendos ${periodo.titulo}',
        );
      }
    } catch (falla) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No se pudo exportar: ${Traductor.traducir(falla).mensaje}'),
        backgroundColor: Colores.rojo,
      ));
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  // --------------------------------------------------------------------------
  // Pantalla
  // --------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final instalaciones = ref.watch(misInstalacionesProvider);
    final mias = instalaciones.valueOrNull ?? const <Instalacion>[];

    // Primera vez: la instalación activa (o la única).
    if (!_instalacionElegida && mias.isNotEmpty) {
      _instalacionElegida = true;
      _instalacionId = mias.length == 1
          ? mias.first.id
          : mias.firstWhere((i) => i.esLaActiva, orElse: () => mias.first).id;
    }

    final consulta = (_instalacionId, _tipo, _referencia);
    final datos = ref.watch(_filasInformeProvider(consulta));
    final todas = datos.valueOrNull ?? const <FilaInformeArriendo>[];
    final espacios = <String, String>{
      for (final f in todas) f.espacioId: f.espacioNombre,
    };
    final espacioVigente = espacios.containsKey(_espacioId) ? _espacioId : null;
    final filas = espacioVigente == null
        ? todas
        : todas.where((f) => f.espacioId == espacioVigente).toList();
    final puedeExportar = datos.hasValue && !_exportando;

    return Scaffold(
      backgroundColor: p.fondo,
      appBar: AppBar(
        backgroundColor: p.fondo,
        foregroundColor: p.texto,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle:
            p.noche ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        title: Text('Informe de arriendos',
            style: TextStyle(
                fontSize: 22, fontWeight: FontWeight.w800, color: p.texto)),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(_filasInformeProvider(consulta).future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            SegmentedButton<TipoPeriodo>(
              segments: const [
                ButtonSegment(value: TipoPeriodo.dia, label: Text('Día')),
                ButtonSegment(value: TipoPeriodo.semana, label: Text('Semana')),
                ButtonSegment(value: TipoPeriodo.mes, label: Text('Mes')),
              ],
              selected: {_tipo},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _tipo = s.first),
            ),
            const SizedBox(height: 12),
            _NavegadorPeriodo(
              periodo: _periodo,
              alAnterior: () => _mover(_periodo.anterior),
              alSiguiente: () => _mover(_periodo.siguiente),
              alHoy: () => setState(() => _referencia = ZonaChile.hoy()),
              alElegirFecha: _elegirFecha,
            ),
            const SizedBox(height: 12),
            if (mias.length > 1)
              _Selector<String?>(
                etiqueta: 'Instalación',
                valor: _instalacionId,
                opciones: {
                  null: 'Todas mis instalaciones',
                  for (final i in mias) i.id: i.nombre,
                },
                alCambiar: (v) => setState(() {
                  _instalacionId = v;
                  _espacioId = null;
                }),
              ),
            if (espacios.isNotEmpty) ...[
              const SizedBox(height: 10),
              _Selector<String?>(
                etiqueta: 'Espacio',
                valor: espacioVigente,
                opciones: {null: 'Todos los espacios', ...espacios},
                alCambiar: (v) => setState(() => _espacioId = v),
              ),
            ],
            const SizedBox(height: 14),
            datos.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => TarjetaArriendo(
                hijo: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Traductor.traducir(e).mensaje,
                        style: TextStyle(color: p.rojo, fontSize: 15)),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () =>
                          ref.invalidate(_filasInformeProvider(consulta)),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
              data: (_) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Totales(totales: TotalesInforme.de(filas)),
                  const SizedBox(height: 14),
                  if (filas.isEmpty)
                    TarjetaArriendo(
                      hijo: Text('No hay arriendos en este período.',
                          style:
                              TextStyle(fontSize: 15, color: p.textoSuave)),
                    )
                  else
                    for (final f in filas) ...[
                      _TarjetaFila(
                          fila: f, mostrarInstalacion: _instalacionId == null),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: p.fondo,
          border: Border(top: BorderSide(color: p.linea)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: _BotonExportar(
                  texto: 'Exportar PDF',
                  icono: Icons.picture_as_pdf_rounded,
                  principal: true,
                  cargando: _exportando,
                  alTocar:
                      puedeExportar ? () => _exportar(true, filas, mias) : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _BotonExportar(
                  texto: 'Exportar Excel',
                  icono: Icons.table_chart_rounded,
                  principal: false,
                  cargando: false,
                  alTocar:
                      puedeExportar ? () => _exportar(false, filas, mias) : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------
// Piezas
// ----------------------------------------------------------------------------
class _NavegadorPeriodo extends StatelessWidget {
  const _NavegadorPeriodo({
    required this.periodo,
    required this.alAnterior,
    required this.alSiguiente,
    required this.alHoy,
    required this.alElegirFecha,
  });

  final PeriodoInforme periodo;
  final VoidCallback alAnterior;
  final VoidCallback alSiguiente;
  final VoidCallback alHoy;
  final VoidCallback alElegirFecha;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return TarjetaArriendo(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      hijo: Row(
        children: [
          IconButton(
            tooltip: 'Anterior',
            onPressed: alAnterior,
            icon: Icon(Icons.chevron_left_rounded, color: p.texto, size: 30),
          ),
          Expanded(
            child: InkWell(
              onTap: alElegirFecha,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Text(periodo.titulo,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: p.texto)),
                    const SizedBox(height: 2),
                    Text(periodo.esElDeHoy ? 'Incluye hoy' : 'Toca para elegir fecha',
                        style:
                            TextStyle(fontSize: 12, color: p.textoSuave)),
                  ],
                ),
              ),
            ),
          ),
          if (!periodo.esElDeHoy)
            TextButton(onPressed: alHoy, child: const Text('Hoy')),
          IconButton(
            tooltip: 'Siguiente',
            onPressed: alSiguiente,
            icon: Icon(Icons.chevron_right_rounded, color: p.texto, size: 30),
          ),
        ],
      ),
    );
  }
}

class _Selector<T> extends StatelessWidget {
  const _Selector({
    required this.etiqueta,
    required this.valor,
    required this.opciones,
    required this.alCambiar,
  });

  final String etiqueta;
  final T valor;
  final Map<T, String> opciones;
  final ValueChanged<T> alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    return DropdownButtonFormField<T>(
      key: ValueKey('$etiqueta-$valor-${opciones.length}'),
      initialValue: valor,
      isExpanded: true,
      dropdownColor: p.superficieElevada,
      decoration: InputDecoration(
        labelText: etiqueta,
        filled: true,
        fillColor: p.superficie,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          borderSide: BorderSide(color: p.linea),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Medidas.redondeoChico),
          borderSide: BorderSide(color: p.linea),
        ),
      ),
      items: [
        for (final e in opciones.entries)
          DropdownMenuItem<T>(
            value: e.key,
            child: Text(e.value,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.texto, fontSize: 15)),
          ),
      ],
      onChanged: (v) => alCambiar(v as T),
    );
  }
}

class _Totales extends StatelessWidget {
  const _Totales({required this.totales});

  final TotalesInforme totales;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    Widget caja(String valor, String etiqueta, {Color? tinta}) => Expanded(
          child: TarjetaArriendo(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            hijo: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(valor,
                      style: GoogleFonts.inter(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: tinta ?? p.texto)),
                ),
                const SizedBox(height: 2),
                Text(etiqueta,
                    style: TextStyle(fontSize: 11.5, color: p.textoSuave)),
              ],
            ),
          ),
        );
    return Column(
      children: [
        Row(children: [
          caja('${totales.cantidad}',
              totales.cancelados > 0
                  ? 'arriendos (+${totales.cancelados} cancel.)'
                  : 'arriendos'),
          const SizedBox(width: 8),
          caja(FormatoInformeArriendos.pesos(totales.garantias),
              'garantías recibidas'),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          caja(FormatoInformeArriendos.pesos(totales.descuentos), 'descuentos',
              tinta: totales.descuentos > 0 ? p.rojo : null),
          const SizedBox(width: 8),
          caja(FormatoInformeArriendos.pesos(totales.devuelto), 'total devuelto'),
        ]),
      ],
    );
  }
}

class _TarjetaFila extends StatelessWidget {
  const _TarjetaFila({required this.fila, required this.mostrarInstalacion});

  final FilaInformeArriendo fila;
  final bool mostrarInstalacion;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final tono = switch (fila.estado) {
      'devuelto' => TonoInsignia.verde,
      'entregado' => TonoInsignia.dorado,
      'cancelado' => TonoInsignia.rojo,
      _ => TonoInsignia.neutro,
    };
    Widget dato(String k, String v, {Color? color}) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 92,
                  child: Text(k,
                      style: TextStyle(fontSize: 13, color: p.textoSuave))),
              Expanded(
                  child: Text(v,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: color ?? p.texto))),
            ],
          ),
        );
    return InkWell(
      borderRadius: BorderRadius.circular(Medidas.redondeo),
      onTap: () =>
          Navigator.of(context).push(PantallaDetalleArriendoAdmin.ruta(fila)),
      child: TarjetaArriendo(
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                    '${fila.espacioNombre}'
                    '${mostrarInstalacion ? ' · ${fila.instalacionNombre}' : ''}',
                    style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: p.texto)),
              ),
              const SizedBox(width: 8),
              InsigniaArriendo(fila.estadoTexto, tono: tono),
            ],
          ),
          const SizedBox(height: 4),
          Text(FormatoInformeArriendos.residenteYDepto(fila),
              style: TextStyle(fontSize: 14.5, color: p.texto)),
          Text(FormatoInformeArriendos.horario(fila.inicio, fila.termino),
              style: TextStyle(fontSize: 13.5, color: p.textoSuave)),
          const SizedBox(height: 4),
          dato('Ocupante', FormatoInformeArriendos.ocupanteOGuion(fila)),
          dato('Llaves entregadas',
              FormatoInformeArriendos.fechaHoraOGuion(fila.llavesEntregadas)),
          dato('Llaves devueltas',
              FormatoInformeArriendos.fechaHoraOGuion(fila.llavesDevueltas)),
          dato('Entregó', fila.entregoGuardia ?? '—'),
          dato('Recibió', fila.recibioGuardia ?? '—'),
          dato('Garantía',
              FormatoInformeArriendos.pesos(fila.garantia, guionSiCero: true)),
          dato(
              'Descuento',
              FormatoInformeArriendos.pesos(fila.descuento, guionSiCero: true) +
                  ((fila.descuentoMotivo ?? '').trim().isEmpty
                      ? ''
                      : ' (${fila.descuentoMotivo!.trim()})'),
              color: fila.descuento > 0 ? p.rojo : null),
          dato('Devuelto',
              FormatoInformeArriendos.pesos(fila.devolucion, guionSiCero: true)),
          if (!fila.cancelado) ...[
            const SizedBox(height: 8),
            Row(children: [
              Icon(Icons.picture_as_pdf_rounded,
                  size: 16, color: colorPrimario(p)),
              const SizedBox(width: 6),
              Text('Tocar para ver el detalle y sacar el comprobante',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: colorPrimario(p))),
            ]),
          ],
        ],
      ),
    ),
    );
  }
}

class _BotonExportar extends StatelessWidget {
  const _BotonExportar({
    required this.texto,
    required this.icono,
    required this.principal,
    required this.cargando,
    required this.alTocar,
  });

  final String texto;
  final IconData icono;
  final bool principal;
  final bool cargando;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final p = paletaDe(context);
    final fondo = principal ? colorPrimario(p) : p.superficie;
    final letra = principal ? textoSobrePrimario(p) : p.texto;
    return SizedBox(
      height: 56,
      child: ElevatedButton(
        onPressed: alTocar,
        style: ElevatedButton.styleFrom(
          backgroundColor: fondo,
          foregroundColor: letra,
          disabledBackgroundColor: p.linea,
          disabledForegroundColor: p.textoSuave,
          elevation: 0,
          side: principal ? null : BorderSide(color: p.linea),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Medidas.redondeoChico)),
          textStyle: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        child: cargando
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: letra))
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icono, size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(texto)),
                ],
              ),
      ),
    );
  }
}
