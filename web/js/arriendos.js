// ============================================================================
// Tomass Seguridad — Pestaña ARRIENDOS (quincho, sala multiuso, piscina, cowork)
// ============================================================================
// Código ADITIVO: no modifica ninguna función de panel.js / informes.js / api.js.
// Solo LEE helpers globales que ya existen (estado, escapar, supabaseClient,
// api.urlFoto, mostrarImagenEnModal, cargarLibreriaExcel, dibujarCabeceraPdf,
// dibujarPiePdf, asegurarEscudo, fmtFH24, nombreArchivoSeguro, COLOR_*).
//
// Cómo se engancha sin tocar panel.js:
//   * panel.js ya cambia la vista visible al hacer clic en la pestaña
//     (data-tab="arriendos" <-> data-vista="arriendos"); acá solo escuchamos el
//     mismo clic para cargar los datos.
//   * El selector de instalación de esta vista lleva la clase .filtro-condo:
//     panel.js ya lo llena y lo sincroniza con la barra superior.
//
// Contrato de datos (migración 58): espacios_comunes, arriendos, arriendo_fotos
// y las RPC arriendo_crear / arriendo_cancelar / arriendos_listar.
// ============================================================================

const Arriendos = (() => {
  // ---- Ajustes que dependen de la migración 58 (un solo lugar) ----------
  const BUCKET_FOTOS = 'arriendos';   // fotos de entrada/salida y comprobantes
  const BUCKET_FIRMAS = 'arriendos';  // firmas digitales
  const RPC_LISTAR = 'arriendos_listar';
  const RPC_CREAR = 'arriendo_crear';
  const RPC_CANCELAR = 'arriendo_cancelar';

  const S = {
    cargado: false,
    espacios: [],
    filas: [],
    seleccion: null,
    cache: {},       // id arriendo -> { fotos }
    cargando: false,
    repetir: false,
    modo: 'mes',          // dia | semana | mes | rango (fechas manuales)
    ref: null,            // fecha de referencia (YYYY-MM-DD, hora de Chile)
  };

  const $ = (id) => document.getElementById(id);
  const esc = (t) => (typeof escapar === 'function' ? escapar(t) : String(t ?? ''));
  const dos = (n) => String(n).padStart(2, '0');

  const plata = (n) => (n == null || isNaN(n) ? '—' :
    '$' + Math.round(Number(n)).toLocaleString('es-CL'));
  // Todas las horas se muestran y se calculan en America/Santiago, sin importar
  // la zona del computador que abre el panel.
  const TZ = 'America/Santiago';
  const fmtSantiago = new Intl.DateTimeFormat('en-CA', {
    timeZone: TZ, hourCycle: 'h23', year: 'numeric', month: '2-digit',
    day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit',
  });
  const partes = (d) => {
    const o = {};
    fmtSantiago.formatToParts(d).forEach((p) => { o[p.type] = p.value; });
    return o;
  };
  const ymdSantiago = (d) => { const p = partes(d); return `${p.year}-${p.month}-${p.day}`; };
  const fechaCorta = (iso) => {
    if (!iso) return '—';
    const p = partes(new Date(iso));
    return `${p.day}-${p.month} ${p.hour}:${p.minute}`;
  };
  const fechaLarga = (iso) => {
    if (!iso) return '—';
    const p = partes(new Date(iso));
    return `${p.day}-${p.month}-${p.year} ${p.hour}:${p.minute}`;
  };
  const soloHora = (iso) => {
    const p = partes(new Date(iso));
    return `${p.hour}:${p.minute}`;
  };
  const ymd = (d) => `${d.getFullYear()}-${dos(d.getMonth() + 1)}-${dos(d.getDate())}`;
  const aInputLocal = (d) => `${ymd(d)}T${dos(d.getHours())}:${dos(d.getMinutes())}`;

  // ---- Período (día / semana / mes), siempre en hora de Chile ---------------
  const MESES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  const MESES_LARGO = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio',
    'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
  const DIAS_LARGO = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
  const partesYmd = (t) => t.split('-').map(Number);
  const utcDe = (t) => { const [y, m, d] = partesYmd(t); return new Date(Date.UTC(y, m - 1, d)); };
  const ymdUtc = (d) => `${d.getUTCFullYear()}-${dos(d.getUTCMonth() + 1)}-${dos(d.getUTCDate())}`;
  const sumarDias = (t, n) => { const d = utcDe(t); d.setUTCDate(d.getUTCDate() + n); return ymdUtc(d); };
  const hoySantiago = () => ymdSantiago(new Date());

  // Primer instante en que en Santiago ya es la fecha t (00:00; si ese día se
  // adelanta el reloj por horario de verano, es la 01:00). Búsqueda binaria.
  function inicioDiaSantiago(t) {
    const base = utcDe(t).getTime();
    let lo = base + 1 * 3600e3, hi = base + 6 * 3600e3;   // Santiago = UTC-3/-4
    while (hi - lo > 1000) {
      const mid = Math.floor((lo + hi) / 2000) * 1000;
      if (ymdSantiago(new Date(mid)) >= t) hi = mid; else lo = mid;
    }
    return new Date(hi);
  }

  // [desde, hasta] como fechas YYYY-MM-DD (inclusivas) para el modo y la referencia.
  function rangoDe(modo, ref) {
    if (modo === 'dia') return { desde: ref, hasta: ref };
    if (modo === 'semana') {
      const dow = utcDe(ref).getUTCDay();                  // 0 = domingo
      const lunes = sumarDias(ref, -((dow + 6) % 7));
      return { desde: lunes, hasta: sumarDias(lunes, 6) };
    }
    const [y, m] = partesYmd(ref);                          // mes calendario
    const ultimo = new Date(Date.UTC(y, m, 0)).getUTCDate();
    return { desde: `${y}-${dos(m)}-01`, hasta: `${y}-${dos(m)}-${dos(ultimo)}` };
  }

  // Texto del período: "domingo 27 dic 2026", "22–28 dic 2026", "diciembre 2026".
  function rotuloRango(modo, desde, hasta) {
    const [y1, m1, d1] = partesYmd(desde), [y2, m2, d2] = partesYmd(hasta);
    if (modo === 'dia') {
      return `${DIAS_LARGO[utcDe(desde).getUTCDay()]} ${d1} ${MESES[m1 - 1]} ${y1}`;
    }
    if (modo === 'semana') {
      if (y1 === y2 && m1 === m2) return `${d1}–${d2} ${MESES[m2 - 1]} ${y2}`;
      if (y1 === y2) return `${d1} ${MESES[m1 - 1]} – ${d2} ${MESES[m2 - 1]} ${y2}`;
      return `${d1} ${MESES[m1 - 1]} ${y1} – ${d2} ${MESES[m2 - 1]} ${y2}`;
    }
    if (modo === 'mes') return `${MESES_LARGO[m1 - 1]} ${y1}`;
    const ff = (t) => `${t.slice(8, 10)}-${t.slice(5, 7)}-${t.slice(0, 4)}`;
    return desde === hasta ? ff(desde) : `${ff(desde)} al ${ff(hasta)}`;
  }
  const NOMBRE_MODO = { dia: 'día', semana: 'semana', mes: 'mes', rango: 'rango de fechas' };

  // ---- Estado visible --------------------------------------------------
  // "Con descuento" = ya devuelto pero se descontó algo de la garantía.
  function estadoVisible(f) {
    if (f.estado === 'devuelto' && Number(f.descuento_monto) > 0) return 'descuento';
    return f.estado;
  }
  const ROTULOS = {
    reservado: 'Reservado', entregado: 'Entregado', devuelto: 'Devuelto',
    descuento: 'Con descuento', cancelado: 'Cancelado',
  };

  function nombreEspacio(f) {
    return f.espacio_nombre ||
      S.espacios.find((e) => e.id === f.espacio_id)?.nombre || 'Espacio';
  }
  function nombreInstalacion(id) {
    return (estado.instalaciones || []).find((i) => i.id === id)?.nombre || '';
  }

  // ---- Carga -----------------------------------------------------------
  async function cargarEspacios() {
    const { data, error } = await supabaseClient
      .from('espacios_comunes').select('*').eq('activo', true).order('nombre');
    if (error) throw error;
    S.espacios = data || [];
    llenarSelectorEspacios();
  }

  function llenarSelectorEspacios() {
    const sel = $('arrEspacio');
    const inst = estado.condominioFiltro;
    const valor = sel.value;
    sel.innerHTML = '';
    sel.add(new Option('Todos', ''));
    S.espacios
      .filter((e) => !inst || e.instalacion_id === inst)
      .forEach((e) => sel.add(new Option(
        inst || (estado.instalaciones || []).length <= 1
          ? e.nombre : `${e.nombre} · ${nombreInstalacion(e.instalacion_id)}`, e.id)));
    if ([...sel.options].some((o) => o.value === valor)) sel.value = valor;
  }

  function aviso(texto, tono) {
    const cont = $('arrAviso');
    cont.className = 'arr-aviso ' + (tono === 'err' ? 'arr-aviso-err' : 'arr-aviso-ok');
    cont.textContent = texto;
    cont.classList.remove('oculto');
    clearTimeout(aviso._t);
    aviso._t = setTimeout(() => cont.classList.add('oculto'), 7000);
  }

  async function cargar() {
    if (S.cargando) { S.repetir = true; return; }
    S.cargando = true;
    const tbody = $('arrTbody');
    tbody.innerHTML = '<tr><td colspan="10" class="cargando">Cargando…</td></tr>';
    try {
      if (!S.cargado) { await cargarEspacios(); S.cargado = true; }
      else llenarSelectorEspacios();

      const d = $('arrDesde').value, h = $('arrHasta').value;
      // Día calendario completo en hora de Chile: de 00:00 a 24:00 (exclusivo).
      const desde = d ? inicioDiaSantiago(d).toISOString() : null;
      const hasta = h ? new Date(inicioDiaSantiago(sumarDias(h, 1)).getTime() - 1000).toISOString() : null;
      const { data, error } = await supabaseClient.rpc(RPC_LISTAR, {
        p_instalacion: estado.condominioFiltro || null,
        p_desde: desde,
        p_hasta: hasta,
        p_espacio: $('arrEspacio').value || null,
      });
      if (error) throw error;
      S.filas = (data || []).slice().sort((a, b) => new Date(b.inicio) - new Date(a.inicio));
      S.cache = {};
      if (!S.filas.some((f) => f.id === S.seleccion)) S.seleccion = null;
      dibujar();
    } catch (e) {
      console.error(e);
      S.filas = [];
      tbody.innerHTML = `<tr><td colspan="10" class="vacio">No pudimos cargar los arriendos: ${esc(e.message || e)}</td></tr>`;
      dibujarResumen();
    } finally {
      S.cargando = false;
      if (S.repetir) { S.repetir = false; cargar(); }
    }
  }

  function filasFiltradas() {
    const est = $('arrEstado').value;
    return S.filas.filter((f) => {
      const ev = estadoVisible(f);
      if (est) return ev === est;
      return true;
    });
  }

  // ---- Dibujo ----------------------------------------------------------
  function dibujar() {
    dibujarResumen();
    dibujarTabla();
    dibujarDetalle();
  }

  function dibujarResumen() {
    const vivas = S.filas.filter((f) => f.estado !== 'cancelado');
    const retenidas = vivas.filter((f) => f.estado === 'entregado');
    const conDesc = vivas.filter((f) => Number(f.descuento_monto) > 0);
    const sumaRet = retenidas.reduce((a, f) => a + Number(f.garantia_monto || 0), 0);
    const sumaDesc = conDesc.reduce((a, f) => a + Number(f.descuento_monto || 0), 0);
    const d = $('arrDesde').value, h = $('arrHasta').value;
    const f2 = (s) => (s ? `${s.slice(8, 10)}-${s.slice(5, 7)}` : '…');

    const kpi = (t, v, sub, cls = '') => `
      <div class="arr-kpi">
        <div class="arr-kpi-t">${t}</div>
        <div class="arr-kpi-v ${cls}">${v}</div>
        <div class="arr-kpi-s">${sub}</div>
      </div>`;
    $('arrResumen').innerHTML =
      kpi('Arriendos del período', vivas.length, `del ${f2(d)} al ${f2(h)}`) +
      kpi('Garantías retenidas', plata(sumaRet),
        `${retenidas.length} arriendo${retenidas.length === 1 ? '' : 's'} en curso`, 'arr-naranja') +
      kpi('Por devolver', retenidas.length,
        retenidas.length
          ? esc(retenidas.slice(0, 2).map((f) => `${nombreEspacio(f)}, Depto ${f.depto || '—'}`).join(' · '))
          : 'Nada pendiente') +
      kpi('Descuentos aplicados', plata(sumaDesc),
        `${conDesc.length} arriendo${conDesc.length === 1 ? '' : 's'} con daños`);
  }

  function dibujarTabla() {
    const filas = filasFiltradas();
    const tbody = $('arrTbody');
    if (!filas.length) {
      tbody.innerHTML = '<tr><td colspan="10" class="vacio">No hay arriendos para esos filtros.</td></tr>';
      return;
    }
    tbody.innerHTML = filas.map((f) => {
      const ev = estadoVisible(f);
      const garantia = Number(f.garantia_monto) > 0 ? plata(f.garantia_monto) : 'Sin garantía';
      return `<tr data-id="${esc(f.id)}" class="${f.id === S.seleccion ? 'arr-fila-sel' : ''}${ev === 'cancelado' ? ' arr-fila-cancel' : ''}" tabindex="0">
        <td><strong>${esc(nombreEspacio(f))}</strong></td>
        <td>${esc(f.residente_nombre)}</td>
        <td>${esc(f.depto || '')}</td>
        <td>${fechaCorta(f.inicio)}</td>
        <td>${fechaCorta(f.termino)}</td>
        <td>${esc(f.ocupante_nombre || '—')}</td>
        <td>${f.llaves_entregadas_en ? fechaCorta(f.llaves_entregadas_en) : '—'}</td>
        <td>${f.llaves_devueltas_en ? fechaCorta(f.llaves_devueltas_en) : '—'}</td>
        <td>${garantia}</td>
        <td><span class="arr-chip arr-chip-${ev}">${ROTULOS[ev] || esc(ev)}</span></td>
      </tr>`;
    }).join('');
  }

  // Agrupa fotos por comentario (zona): entrada vs salida lado a lado.
  function agruparFotos(fotos) {
    const grupos = new Map();
    fotos.forEach((f) => {
      const k = (f.comentario || '').trim().toLowerCase() || '__sin__';
      if (!grupos.has(k)) grupos.set(k, { titulo: (f.comentario || '').trim() || 'Fotos', entrada: [], salida: [] });
      grupos.get(k)[f.momento === 'salida' ? 'salida' : 'entrada'].push(f);
    });
    return [...grupos.values()];
  }

  // Fotos de revisión (entrada/salida) de un arriendo, con caché por arriendo.
  async function fotosDe(f) {
    let fotos = S.cache[f.id]?.fotos;
    if (!fotos) {
      const { data, error } = await supabaseClient
        .from('arriendo_fotos').select('*').eq('arriendo_id', f.id).order('creado_en', { ascending: true });
      if (error) {
        // Si el orden por 'creado_en' no existe en la tabla, reintenta sin orden.
        const r2 = await supabaseClient.from('arriendo_fotos').select('*').eq('arriendo_id', f.id);
        fotos = r2.data || [];
      } else fotos = data || [];
      S.cache[f.id] = { fotos };
    }
    return fotos;
  }

  async function dibujarDetalle() {
    const cont = $('arrDetalle');
    const f = S.filas.find((x) => x.id === S.seleccion);
    if (!f) {
      cont.innerHTML = '<div class="arr-detalle-vacio">Elegí un arriendo de la lista para ver sus fotos, firmas y comprobantes.</div>';
      return;
    }
    const ev = estadoVisible(f);
    cont.innerHTML = `
      <h3 class="arr-det-titulo">${esc(nombreEspacio(f))} · ${esc(f.residente_nombre)}</h3>
      <div class="arr-det-sub">Depto ${esc(f.depto || '—')} · ${fechaLarga(f.inicio)} a ${soloHora(f.termino)}
        <span class="arr-chip arr-chip-${ev}">${ROTULOS[ev] || esc(ev)}</span></div>
      <div class="arr-det-sub">Ocupante: <strong>${esc(f.ocupante_nombre || '—')}</strong> · Llaves entregadas: ${f.llaves_entregadas_en ? fechaLarga(f.llaves_entregadas_en) : '—'} · Llaves devueltas: ${f.llaves_devueltas_en ? fechaLarga(f.llaves_devueltas_en) : '—'}</div>
      ${(f.estado === 'entregado' || f.estado === 'devuelto')
        ? `<button class="btn-descargar arr-comprobante" data-comprobante="${esc(f.id)}">Sacar comprobante (PDF)</button>` : ''}
      <div id="arrDetCuerpo"><div class="cargando">Cargando fotos…</div></div>
      ${f.estado === 'reservado' ? `<button class="btn-descargar btn-pdf arr-cancelar" data-cancelar="${esc(f.id)}">Cancelar reserva</button>` : ''}`;

    const fotos = await fotosDe(f);
    if (S.seleccion !== f.id) return; // el usuario eligió otra fila mientras cargaba

    const grupos = agruparFotos(fotos);
    const miniatura = (foto, etiqueta, rojo) => foto
      ? `<button class="arr-foto${rojo ? ' arr-foto-roja' : ''}" data-ruta="${esc(foto.ruta)}" data-bucket="${BUCKET_FOTOS}" data-tit="${esc(etiqueta)}">
           <span class="arr-etq">${etiqueta}</span></button>`
      : `<div class="arr-foto arr-foto-vacia"><span class="arr-etq">${etiqueta}</span><em>sin foto</em></div>`;

    let html = '';
    if (grupos.length) {
      html += '<div class="arr-seccion">Fotos entrada vs salida</div>';
      grupos.forEach((g) => {
        const n = Math.max(g.entrada.length, g.salida.length, 1);
        html += `<div class="arr-zona">${esc(g.titulo)}</div>`;
        for (let i = 0; i < n; i++) {
          html += `<div class="arr-par">${miniatura(g.entrada[i], 'Entrada')}${miniatura(g.salida[i], 'Salida', Number(f.descuento_monto) > 0 && g.salida[i] && g.salida[i].comentario && /da[ñn]|mancha|quem|rot/i.test(g.salida[i].comentario))}</div>`;
        }
      });
    } else {
      html += '<div class="arr-seccion">Fotos entrada vs salida</div><div class="arr-sin">Aún sin fotos registradas.</div>';
    }

    const comprobante = (ruta, bucket, rotulo) => ruta
      ? `<button class="arr-comp" data-ruta="${esc(ruta)}" data-bucket="${bucket}" data-tit="${esc(rotulo)}">${rotulo}</button>`
      : `<span class="arr-comp arr-comp-no">${rotulo}: —</span>`;
    html += `<div class="arr-seccion">Comprobantes y firmas</div><div class="arr-comps">
      ${comprobante(f.garantia_foto_ruta, BUCKET_FOTOS, 'Garantía recibida')}
      ${f.entrega_firma_ruta ? comprobante(f.entrega_firma_ruta, BUCKET_FIRMAS, 'Firma al entregar') : ''}
      ${comprobante(f.devolucion_foto_ruta, BUCKET_FOTOS, 'Devolución (foto)')}
      ${comprobante(f.devolucion_firma_ruta, BUCKET_FIRMAS, 'Firma de conformidad')}
    </div>`;
    html += `<div class="arr-fila-monto"><span>Entregó</span><strong>${esc(f.entrega_guardia || '—')}</strong></div>
      <div class="arr-fila-monto"><span>Recibió</span><strong>${esc(f.devolucion_guardia || '—')}</strong></div>`;
    html += `<div class="arr-fila-monto"><span>Garantía recibida</span><strong>${Number(f.garantia_monto) > 0 ? plata(f.garantia_monto) : 'Sin garantía'}</strong></div>`;
    if (Number(f.descuento_monto) > 0) {
      html += `<div class="arr-descuento">Descuento ${plata(f.descuento_monto)}${f.descuento_motivo ? ' · ' + esc(f.descuento_motivo) : ''}</div>`;
    }
    if (f.devolucion_monto != null) {
      html += `<div class="arr-fila-monto"><span>Garantía devuelta</span><strong class="arr-verde">${plata(f.devolucion_monto)}</strong></div>`;
    }
    $('arrDetCuerpo').innerHTML = html;

    // Las miniaturas cargan su imagen con URL firmada (vale 1 h).
    $('arrDetCuerpo').querySelectorAll('.arr-foto[data-ruta]').forEach(async (b) => {
      const url = await api.urlFoto(b.dataset.bucket, b.dataset.ruta);
      if (url && b.isConnected) b.style.backgroundImage = `url("${url}")`;
    });
  }

  // ---- Nueva reserva -----------------------------------------------------
  function abrirReserva() {
    const insts = estado.instalaciones || [];
    const instInicial = estado.condominioFiltro || insts[0]?.id || '';
    const ahora = new Date(); ahora.setMinutes(0, 0, 0); ahora.setHours(ahora.getHours() + 1);
    const fin = new Date(ahora.getTime() + 4 * 3600 * 1000);

    let m = $('arrModal');
    if (!m) {
      m = document.createElement('div');
      m.id = 'arrModal';
      m.className = 'modal oculto';
      document.body.appendChild(m);
    }
    m.innerHTML = `
      <div class="modal-caja arr-modal-caja">
        <button class="cerrar-modal" id="arrModalCerrar" aria-label="Cerrar">×</button>
        <h3 class="titulo-modal">Nueva reserva</h3>
        <form id="arrForm" class="arr-form" autocomplete="off">
          <label>Instalación
            <select id="arrFInst" required>${insts.map((i) =>
              `<option value="${esc(i.id)}" ${i.id === instInicial ? 'selected' : ''}>${esc(i.nombre)}</option>`).join('')}</select>
          </label>
          <label>Espacio <select id="arrFEsp" required></select></label>
          <div id="arrFInfo" class="arr-info"></div>
          <label>Residente <input id="arrFRes" type="text" maxlength="120" required placeholder="Nombre y apellido"></label>
          <label>Departamento <input id="arrFDepto" type="text" maxlength="20" required placeholder="Ej: 304"></label>
          <div class="arr-form-fila">
            <label>Inicio <input id="arrFIni" type="datetime-local" required value="${aInputLocal(ahora)}"></label>
            <label>Término <input id="arrFFin" type="datetime-local" required value="${aInputLocal(fin)}"></label>
          </div>
          <div id="arrFError" class="arr-form-error oculto" role="alert"></div>
          <div class="arr-form-botones">
            <button type="button" class="btn-neutro" id="arrFCancelar">Cancelar</button>
            <button type="submit" class="btn-primario" id="arrFGuardar">Guardar reserva</button>
          </div>
        </form>
      </div>`;
    m.classList.remove('oculto');
    llenarEspaciosForm();
    $('arrFInst').addEventListener('change', llenarEspaciosForm);
    $('arrFEsp').addEventListener('change', mostrarInfoEspacio);
    $('arrModalCerrar').addEventListener('click', cerrarReserva);
    $('arrFCancelar').addEventListener('click', cerrarReserva);
    $('arrForm').addEventListener('submit', guardarReserva);
  }
  function cerrarReserva() { $('arrModal')?.classList.add('oculto'); }

  async function llenarEspaciosForm() {
    if (!S.cargado) { try { await cargarEspacios(); S.cargado = true; } catch (e) { /* se muestra al guardar */ } }
    const inst = $('arrFInst').value;
    const sel = $('arrFEsp');
    const lista = S.espacios.filter((e) => e.instalacion_id === inst);
    sel.innerHTML = lista.length
      ? lista.map((e) => `<option value="${esc(e.id)}">${esc(e.nombre)}</option>`).join('')
      : '<option value="">Esta instalación no tiene espacios</option>';
    mostrarInfoEspacio();
  }
  function mostrarInfoEspacio() {
    const e = S.espacios.find((x) => x.id === $('arrFEsp').value);
    $('arrFInfo').textContent = !e ? '' :
      [e.requiere_garantia ? `Garantía en efectivo: ${plata(e.monto_garantia)}` : 'Sin garantía',
        e.hora_desde && e.hora_hasta ? `Horario permitido ${String(e.hora_desde).slice(0, 5)}–${String(e.hora_hasta).slice(0, 5)}` : '']
        .filter(Boolean).join(' · ');
  }

  function errorForm(msg) {
    const c = $('arrFError');
    c.textContent = msg;
    c.classList.remove('oculto');
  }

  // Choque con otra reserva del mismo espacio (misma lógica que usa el servidor,
  // solo para avisar antes; el servidor es quien manda).
  function choqueLocal(espacioId, ini, fin) {
    return S.filas.find((f) =>
      f.espacio_id === espacioId && ['reservado', 'entregado'].includes(f.estado) &&
      new Date(f.inicio) < fin && new Date(f.termino) > ini);
  }

  async function guardarReserva(ev) {
    ev.preventDefault();
    $('arrFError').classList.add('oculto');
    const espacio = $('arrFEsp').value;
    const ini = new Date($('arrFIni').value);
    const fin = new Date($('arrFFin').value);
    if (!espacio) return errorForm('Elegí un espacio.');
    if (isNaN(ini) || isNaN(fin)) return errorForm('Completá inicio y término.');
    if (fin <= ini) return errorForm('El término debe ser posterior al inicio.');
    const choque = choqueLocal(espacio, ini, fin);
    if (choque) {
      return errorForm(`Ese horario choca con la reserva de ${choque.residente_nombre} (Depto ${choque.depto || '—'}), ` +
        `${fechaCorta(choque.inicio)} a ${soloHora(choque.termino)}. Elegí otro horario.`);
    }
    const boton = $('arrFGuardar');
    boton.disabled = true; boton.textContent = 'Guardando…';
    try {
      const { error } = await supabaseClient.rpc(RPC_CREAR, {
        p_espacio: espacio,
        p_residente: $('arrFRes').value.trim(),
        p_depto: $('arrFDepto').value.trim(),
        p_inicio: ini.toISOString(),
        p_termino: fin.toISOString(),
      });
      if (error) throw error;
      cerrarReserva();
      aviso('Reserva creada.', 'ok');
      await cargar();
    } catch (e) {
      const t = String(e.message || e);
      if (/choca|solap|overlap|conflict|ocupad|exclusion|23P01|ya está reservado/i.test(t + (e.code || ''))) {
        errorForm('Ese horario ya está reservado para este espacio. Elegí otro horario.');
      } else {
        errorForm('No se pudo guardar: ' + t);
      }
    } finally {
      boton.disabled = false; boton.textContent = 'Guardar reserva';
    }
  }

  async function cancelarReserva(id) {
    const f = S.filas.find((x) => x.id === id);
    if (!f) return;
    if (!window.confirm(`¿Cancelar la reserva de ${f.residente_nombre} (${nombreEspacio(f)}, ${fechaCorta(f.inicio)})?`)) return;
    try {
      const { error } = await supabaseClient.rpc(RPC_CANCELAR, { p_id: id });
      if (error) throw error;
      aviso('Reserva cancelada.', 'ok');
      await cargar();
    } catch (e) {
      aviso('No se pudo cancelar: ' + (e.message || e), 'err');
    }
  }

  // ---- Exportar --------------------------------------------------------
  function datosExport() {
    const filas = filasFiltradas();
    const nombreInst = estado.condominioFiltro
      ? nombreInstalacion(estado.condominioFiltro) : 'Todas mis instalaciones';
    const desde = $('arrDesde').value, hasta = $('arrHasta').value;
    const modo = S.modo;
    // Totales: no cuentan las reservas canceladas.
    const vivas = filas.filter((f) => f.estado !== 'cancelado');
    const suma = (lista, k) => lista.reduce((a, f) => a + (Number(f[k]) || 0), 0);
    const recibidas = vivas.filter((f) => f.estado === 'entregado' || f.estado === 'devuelto');
    const tot = {
      cantidad: vivas.length,
      garantias: suma(recibidas, 'garantia_monto'),
      descuentos: suma(vivas, 'descuento_monto'),
      devuelto: suma(vivas, 'devolucion_monto'),
      canceladas: filas.length - vivas.length,
    };
    const periodo = rotuloRango(modo, desde, hasta);
    const rotuloPeriodo = modo === 'rango' ? periodo : `${NOMBRE_MODO[modo]} ${periodo}`;
    const archivo = `arriendos-${nombreArchivoSeguro(nombreInst)}-${modo}-${desde}` +
      (hasta !== desde ? `-al-${hasta}` : '');
    return { filas, nombreInst, desde, hasta, modo, tot, rotuloPeriodo, archivo,
      titulo: `Informe de arriendos · ${rotuloPeriodo} · ${nombreInst}` };
  }
  // La garantía solo se "recibió" cuando el guardia entregó el espacio.
  const garantiaRecibida = (f) =>
    (f.estado === 'entregado' || f.estado === 'devuelto') ? (Number(f.garantia_monto) || 0) : 0;
  // El término se muestra solo con la hora si es el mismo día del inicio.
  const terminoTxt = (f) => (partes(new Date(f.inicio)).day === partes(new Date(f.termino)).day &&
    ymdSantiago(new Date(f.inicio)) === ymdSantiago(new Date(f.termino)))
    ? soloHora(f.termino) : fechaLarga(f.termino);
  const fila = (f) => ({
    espacio: nombreEspacio(f), residente: f.residente_nombre || '', depto: f.depto || '',
    inicio: fechaLarga(f.inicio), termino: terminoTxt(f),
    ocupante: f.ocupante_nombre || '—',
    llavesEnt: f.llaves_entregadas_en ? fechaLarga(f.llaves_entregadas_en) : '—',
    llavesDev: f.llaves_devueltas_en ? fechaLarga(f.llaves_devueltas_en) : '—',
    entrego: f.entrega_guardia || '—', recibio: f.devolucion_guardia || '—',
    garantia: garantiaRecibida(f) > 0 ? plata(garantiaRecibida(f)) : (Number(f.garantia_monto) > 0 ? 'Pendiente' : 'Sin garantía'),
    descuento: Number(f.descuento_monto) > 0 ? plata(f.descuento_monto) : '—',
    motivo: f.descuento_motivo || '',
    devuelto: f.devolucion_monto != null ? plata(f.devolucion_monto) : '—',
    estado: ROTULOS[estadoVisible(f)] || f.estado,
  });

  // ---- PDF con el mismo diseño de los demás informes de Tomass ----------------
  // Reutiliza dibujarEncabezado / dibujarPiePdf / asegurarEscudo y las
  // tarjetas con foto del informe de encomiendas. Informe y comprobante
  // comparten encabezado, colores, tipografías y pie.
  const GRIS_T = [107, 114, 128];
  const TEXTO_T = [26, 26, 46];
  const BORDE_T = [229, 231, 235];

  // Baja una imagen del bucket privado (URL firmada) y la achica; null si falla.
  function imagenDeBucket(bucket, ruta, maxLado, calidad) {
    if (!ruta) return Promise.resolve(null);
    return api.urlFoto(bucket, ruta).then(fetchComoDataUrl)
      .then((u) => achicarImagen(u, maxLado, calidad)).catch(() => null);
  }

  // Tarjeta: marco + franja grafito con título a la izquierda y chip a la derecha.
  function tarjetaPdf(doc, x, y, ancho, alto, titulo, chip) {
    doc.setDrawColor(...BORDE_T);
    doc.setLineWidth(0.3);
    doc.roundedRect(x, y, ancho, alto, 2, 2);
    doc.setFillColor(...COLOR_GRAFITO_RGB);
    doc.roundedRect(x, y, ancho, 10, 2, 2, 'F');
    doc.rect(x, y + 5, ancho, 5, 'F');
    doc.setTextColor(255);
    doc.setFont('helvetica', 'bold'); doc.setFontSize(11);
    doc.text(titulo, x + 4, y + 7);
    if (chip) {
      doc.setFont('helvetica', 'normal'); doc.setFontSize(8);
      doc.text(chip, x + ancho - 4, y + 7, { align: 'right' });
    }
  }

  // Líneas "Etiqueta: valor" de la tarjeta (etiqueta gris en negrita, valor oscuro).
  function lineasPdf(doc, x, y, pares, anchoValor = 60) {
    let yy = y;
    pares.forEach(([label, valor]) => {
      doc.setFontSize(9);
      doc.setTextColor(...GRIS_T); doc.setFont('helvetica', 'bold');
      doc.text(label, x + 4, yy);
      doc.setTextColor(...TEXTO_T); doc.setFont('helvetica', 'normal');
      const ls = doc.splitTextToSize(String(valor || '—'), anchoValor).slice(0, 2);
      doc.text(ls, x + 44, yy);
      yy += 5 * ls.length;
    });
    return yy;
  }

  function pieDeImagen(doc, texto, x, y) {
    doc.setFontSize(7); doc.setTextColor(...GRIS_T); doc.setFont('helvetica', 'normal');
    doc.text(texto, x, y);
  }

  function estadoChip(f) {
    return (ROTULOS[estadoVisible(f)] || f.estado || '').toUpperCase();
  }

  async function exportarPdf(boton) {
    const d = datosExport();
    if (!d.filas.length) return aviso('No hay arriendos para exportar con esos filtros.', 'err');
    const t0 = boton.textContent; boton.disabled = true; boton.textContent = 'Generando…';
    try {
      await asegurarEscudo();
      const { jsPDF } = window.jspdf;
      const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
      const anchoHoja = doc.internal.pageSize.getWidth();
      const subt = `${d.nombreInst} · ${d.rotuloPeriodo}`;
      dibujarEncabezado(doc, anchoHoja, 'Informe de arriendos', subt);

      const cabeza = { fillColor: COLOR_GRAFITO_RGB, textColor: 255, fontStyle: 'bold' };
      const pieTabla = { fillColor: [235, 238, 244], textColor: [26, 26, 46], fontStyle: 'bold' };

      // --- Resumen por espacio (primer bloque, como en los otros informes) ---
      const porEsp = new Map();
      d.filas.filter((f) => f.estado !== 'cancelado').forEach((f) => {
        const k = `${nombreEspacio(f)}${d.nombreInst === 'Todas mis instalaciones' ? ' · ' + nombreInstalacion(f.instalacion_id) : ''}`;
        const r = porEsp.get(k) || { n: 0, g: 0, d: 0, v: 0 };
        r.n++; r.g += garantiaRecibida(f); r.d += Number(f.descuento_monto) || 0; r.v += Number(f.devolucion_monto) || 0;
        porEsp.set(k, r);
      });
      const resumen = [...porEsp.entries()].sort((a, b) => a[0].localeCompare(b[0], 'es'));
      doc.autoTable({
        startY: 34,
        head: [['Espacio', 'Arriendos', 'Garantías recibidas', 'Descuentos aplicados', 'Total devuelto']],
        body: resumen.map(([k, r]) => [k, r.n, plata(r.g), plata(r.d), plata(r.v)]),
        foot: [['TOTAL', d.tot.cantidad, plata(d.tot.garantias), plata(d.tot.descuentos), plata(d.tot.devuelto)]],
        showFoot: 'lastPage',
        styles: { font: 'helvetica', fontSize: 9.5, cellPadding: 2.4 },
        headStyles: cabeza, footStyles: pieTabla,
        didParseCell: (data) => { if (data.column.index > 0) data.cell.styles.halign = 'center'; },
        margin: { left: 14, right: 14 },
      });
      let y = doc.lastAutoTable.finalY + 6;
      if (d.tot.canceladas) {
        doc.setFont('helvetica', 'normal'); doc.setFontSize(9); doc.setTextColor(...GRIS_T);
        doc.text(`${d.tot.canceladas} reserva${d.tot.canceladas === 1 ? '' : 's'} cancelada${d.tot.canceladas === 1 ? '' : 's'}: aparece${d.tot.canceladas === 1 ? '' : 'n'} en el detalle, pero no en los totales. Horas de Chile (America/Santiago).`, 14, y);
        y += 4;
      } else {
        doc.setFont('helvetica', 'normal'); doc.setFontSize(9); doc.setTextColor(...GRIS_T);
        doc.text('Horas de Chile (America/Santiago).', 14, y);
        y += 4;
      }

      // --- Detalle ---
      y += 8;
      if (y > doc.internal.pageSize.getHeight() - 40) { doc.addPage(); dibujarEncabezado(doc, anchoHoja, 'Informe de arriendos', subt); y = 38; }
      doc.setFont('helvetica', 'bold'); doc.setFontSize(12); doc.setTextColor(...COLOR_GRAFITO_RGB);
      doc.text(`Detalle de arriendos (${d.filas.length})`, 14, y);
      const conEncabezado = new Set([doc.internal.getCurrentPageInfo().pageNumber]);
      const der = { halign: 'right' };
      doc.autoTable({
        startY: y + 3,
        head: [['Espacio', 'Residente', 'Ocupante', 'Depto', 'Inicio', 'Término', 'Llaves entregadas', 'Llaves devueltas', 'Entregó', 'Recibió',
          'Garantía recibida', 'Descuento', 'Motivo', 'Devuelto', 'Estado']],
        body: d.filas.map((f) => {
          const r = fila(f);
          return [r.espacio, r.residente, r.ocupante, r.depto, r.inicio, r.termino, r.llavesEnt, r.llavesDev, r.entrego, r.recibio,
            r.garantia, r.descuento, r.motivo, r.devuelto, r.estado];
        }),
        foot: [[
          { content: `TOTALES · ${d.tot.cantidad} arriendo${d.tot.cantidad === 1 ? '' : 's'}`, colSpan: 10 },
          { content: plata(d.tot.garantias), styles: der },
          { content: plata(d.tot.descuentos), styles: der },
          '',
          { content: plata(d.tot.devuelto), styles: der },
          '',
        ]],
        showFoot: 'lastPage',
        styles: { font: 'helvetica', fontSize: 7, cellPadding: 1.5, overflow: 'linebreak' },
        headStyles: cabeza, footStyles: pieTabla,
        columnStyles: {
          0: { cellWidth: 17 }, 1: { cellWidth: 22 }, 2: { cellWidth: 22 }, 3: { cellWidth: 11 },
          4: { cellWidth: 19 }, 5: { cellWidth: 16 }, 6: { cellWidth: 19 }, 7: { cellWidth: 19 },
          8: { cellWidth: 18 }, 9: { cellWidth: 18 },
          10: { cellWidth: 16, halign: 'right' }, 11: { cellWidth: 17, halign: 'right' },
          12: { cellWidth: 20 }, 13: { cellWidth: 15, halign: 'right' }, 14: { cellWidth: 'auto' },
        },
        margin: { left: 14, right: 14, top: 34, bottom: 16 },
        // Las hojas siguientes llevan el mismo encabezado con escudo.
        didDrawPage: (data) => {
          if (!conEncabezado.has(data.pageNumber)) {
            conEncabezado.add(data.pageNumber);
            dibujarEncabezado(doc, anchoHoja, 'Informe de arriendos', subt);
          }
        },
      });
      dibujarPiePdf(doc);
      doc.save(`${d.archivo}.pdf`);
    } catch (e) {
      console.error(e); aviso('No se pudo generar el PDF: ' + (e.message || e), 'err');
    } finally { boton.disabled = false; boton.textContent = t0; }
  }

  // ---- Comprobante de un arriendo (lo saca el administrador desde el panel) ----
  async function sacarComprobante(id, boton) {
    const f = S.filas.find((x) => x.id === id);
    if (!f) return;
    const t0 = boton.textContent; boton.disabled = true; boton.textContent = 'Bajando fotos…';
    try {
      const fotosRev = await fotosDe(f);
      const conGarantia = Number(f.garantia_monto) > 0;
      // Las imágenes se bajan en paralelo; si una falla, ese recuadro sale sin ella.
      const [dineroEnt, dineroDev, firma, revision] = await Promise.all([
        conGarantia ? imagenDeBucket(BUCKET_FOTOS, f.garantia_foto_ruta, 900, 0.72) : null,
        conGarantia ? imagenDeBucket(BUCKET_FOTOS, f.devolucion_foto_ruta, 900, 0.72) : null,
        conGarantia ? imagenDeBucket(BUCKET_FIRMAS, f.devolucion_firma_ruta, 700, 0.85) : null,
        Promise.all(fotosRev.map(async (ft) => ({ ft, img: await imagenDeBucket(BUCKET_FOTOS, ft.ruta, 900, 0.72) }))),
      ]);
      boton.textContent = 'Armando el PDF…';
      await asegurarEscudo();
      const { jsPDF } = window.jspdf;
      const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
      const anchoHoja = doc.internal.pageSize.getWidth();
      const altoHoja = doc.internal.pageSize.getHeight();
      const inst = f.instalacion_nombre || nombreInstalacion(f.instalacion_id) || '';
      const subt = `${inst} · ${nombreEspacio(f)} · ${fechaLarga(f.inicio)}`;
      const nuevaHoja = () => { doc.addPage(); dibujarEncabezado(doc, anchoHoja, 'Comprobante de arriendo', subt); return 34; };
      dibujarEncabezado(doc, anchoHoja, 'Comprobante de arriendo', subt);
      let y = 34;
      const X = 10, W = anchoHoja - 20, LIM = altoHoja - 18;
      const asegurar = (alto) => { if (y + alto > LIM) y = nuevaHoja(); };
      const dev = f.estado === 'devuelto';

      // --- Tarjeta 1: datos del arriendo (+ foto del dinero en garantía) ---
      {
        const alto = dineroEnt ? 80 : 69;
        asegurar(alto);
        tarjetaPdf(doc, X, y, W, alto, `${nombreEspacio(f)} · ${f.residente_nombre || ''}`, estadoChip(f));
        const yc = y + 15;
        lineasPdf(doc, X, yc, [
          ['Instalación:', inst],
          ['Espacio:', nombreEspacio(f)],
          ['Residente:', f.residente_nombre],
          ['Depto:', f.depto],
          ['Ocupante:', f.ocupante_nombre],
          ['Horario:', `${fechaLarga(f.inicio)} a ${terminoTxt(f)}`],
          ['Entregó (guardia):', f.entrega_guardia],
          ['Recibió (guardia):', f.devolucion_guardia],
          ['Llaves entregadas:', f.llaves_entregadas_en ? fechaLarga(f.llaves_entregadas_en) : '—'],
          ['Llaves devueltas:', f.llaves_devueltas_en ? fechaLarga(f.llaves_devueltas_en) : '—'],
        ]);
        const xd = X + 108, ad = W - 112;
        if (conGarantia) {
          if (dineroEnt) {
            dibujarImagenAjustada(doc, dineroEnt, xd, yc, ad, 55);
            pieDeImagen(doc, `Foto del dinero en garantía · ${plata(f.garantia_monto)}`, xd, yc + 58);
          } else {
            pieDeImagen(doc, `Garantía recibida: ${plata(f.garantia_monto)} (sin foto del dinero)`, xd, yc + 3);
          }
        } else {
          doc.setFontSize(9); doc.setFont('helvetica', 'normal'); doc.setTextColor(...GRIS_T);
          doc.text(doc.splitTextToSize('Este espacio no lleva garantía: no hay fotos de dinero ni firma.', ad), xd, yc + 3);
        }
        y += alto + 6;
      }

      // --- Tarjeta 2: garantía, descuento, devolución y firma de conformidad ---
      if (conGarantia) {
        const hayDesc = Number(f.descuento_monto) > 0;
        const lineas = [['Garantía recibida:', plata(f.garantia_monto)]];
        lineas.push(['Descuento:', hayDesc ? plata(f.descuento_monto) : 'Sin descuento']);
        if (hayDesc) lineas.push(['Motivo:', f.descuento_motivo || '—']);
        lineas.push(['Monto devuelto:', f.devolucion_monto != null ? plata(f.devolucion_monto) : 'Pendiente de devolución']);
        if (f.devolucion_en) lineas.push(['Devuelto el:', fechaLarga(f.devolucion_en)]);
        const altoLineas = 5 * lineas.length;
        const altoFirma = firma ? 40 : 0;
        const alto = Math.max(15 + altoLineas + (firma ? altoFirma + 8 : 4), dineroDev ? 15 + 55 + 8 : 0);
        asegurar(alto);
        tarjetaPdf(doc, X, y, W, alto, 'Garantía y devolución', dev ? 'DEVUELTA' : 'PENDIENTE DE DEVOLUCIÓN');
        const yc = y + 15;
        const yf = lineasPdf(doc, X, yc, lineas);
        if (firma) {
          const yFirma = yf + 3;
          dibujarImagenAjustada(doc, firma, X + 4, yFirma, 96, altoFirma);
          pieDeImagen(doc, 'Firma del residente en conformidad con la devolución', X + 4, yFirma + altoFirma + 3);
        }
        if (dineroDev) {
          const xd = X + 108, ad = W - 112;
          dibujarImagenAjustada(doc, dineroDev, xd, yc, ad, 55);
          pieDeImagen(doc, `Foto del dinero devuelto · ${plata(f.devolucion_monto)}`, xd, yc + 58);
        }
        y += alto + 6;
      }

      // --- Fotos de la revisión: entrada y salida (tarjetas con foto) ---
      const seccionFotos = (titulo, lista) => {
        if (!lista.length) return;
        const gap = 6, wT = (W - gap) / 2, hT = 68;
        asegurar(14 + hT);
        doc.setFont('helvetica', 'bold'); doc.setFontSize(12); doc.setTextColor(...COLOR_GRAFITO_RGB);
        doc.text(`${titulo} (${lista.length})`, X, y + 4);
        y += 8;
        lista.forEach((it, i) => {
          if (i % 2 === 0) asegurar(hT);
          const x = X + (i % 2) * (wT + gap);
          doc.setDrawColor(...BORDE_T); doc.setLineWidth(0.3);
          doc.roundedRect(x, y, wT, hT, 2, 2);
          if (it.img) dibujarImagenAjustada(doc, it.img, x + 2, y + 2, wT - 4, hT - 14);
          else recuadroVacio(doc, x + 2, y + 2, wT - 4, hT - 14, 'Foto no disponible');
          doc.setFont('helvetica', 'bold'); doc.setFontSize(8); doc.setTextColor(...TEXTO_T);
          const coment = (it.ft.comentario || '').trim();
          doc.text(doc.splitTextToSize(coment || titulo, wT - 6)[0], x + 3, y + hT - 6);
          doc.setFont('helvetica', 'normal'); doc.setFontSize(7); doc.setTextColor(...GRIS_T);
          doc.text(`${it.ft.momento === 'salida' ? 'Salida' : 'Entrada'} · foto ${i + 1} de ${lista.length}`, x + 3, y + hT - 2.5);
          if (i % 2 === 1 || i === lista.length - 1) y += hT + gap;
        });
        y += 2;
      };
      seccionFotos('Revisión de entrada', revision.filter((r) => r.ft.momento !== 'salida'));
      seccionFotos('Revisión de salida', revision.filter((r) => r.ft.momento === 'salida'));

      dibujarPiePdf(doc);
      doc.save(`comprobante-arriendo-${nombreArchivoSeguro(`${nombreEspacio(f)}-${f.residente_nombre || ''}`)}-${ymdSantiago(new Date(f.inicio))}.pdf`);
      aviso('Comprobante listo.', 'ok');
    } catch (e) {
      console.error(e); aviso('No se pudo sacar el comprobante: ' + (e.message || e), 'err');
    } finally { boton.disabled = false; boton.textContent = t0; }
  }

  async function exportarExcel(boton) {
    const d = datosExport();
    if (!d.filas.length) return aviso('No hay arriendos para exportar con esos filtros.', 'err');
    const t0 = boton.textContent; boton.disabled = true; boton.textContent = 'Generando…';
    try {
      await cargarLibreriaExcel();
      const XLSX = window.XLSX;
      const libro = XLSX.utils.book_new();
      const cab = ['Espacio', 'Residente', 'Ocupante', 'Depto', 'Inicio', 'Término', 'Llaves entregadas', 'Llaves devueltas', 'Entregó (guardia)',
        'Recibió (guardia)', 'Garantía recibida ($)', 'Descuento ($)', 'Motivo del descuento',
        'Garantía devuelta ($)', 'Estado'];
      const FILA_CAB = 4;                                   // fila 5 de la hoja
      const aoa = [
        [d.titulo], [`Período: ${d.rotuloPeriodo} · Generado el ${new Date().toLocaleString('es-CL', { timeZone: TZ })}`],
        [], cab,
        ...d.filas.map((f) => {
          const r = fila(f);
          return [r.espacio, r.residente, r.ocupante, r.depto, r.inicio, r.termino, r.llavesEnt, r.llavesDev, r.entrego, r.recibio,
            garantiaRecibida(f), Number(f.descuento_monto) || 0, r.motivo,
            f.devolucion_monto != null ? Number(f.devolucion_monto) : '', r.estado];
        }),
      ];
      const ultima = aoa.length;                            // última fila de datos (1-based)
      aoa.push([`TOTALES · ${d.tot.cantidad} arriendo${d.tot.cantidad === 1 ? '' : 's'}` +
        (d.tot.canceladas ? ` (sin ${d.tot.canceladas} cancelada${d.tot.canceladas === 1 ? '' : 's'})` : ''),
        '', '', '', '', '', '', '', '', '', d.tot.garantias, d.tot.descuentos, '', d.tot.devuelto, '']);
      const hoja = XLSX.utils.aoa_to_sheet(aoa);
      const filaTot = aoa.length;                           // 1-based
      ['K', 'L', 'N'].forEach((col) => {
        for (let r = FILA_CAB + 1; r <= filaTot; r++) {
          const c = hoja[`${col}${r}`];
          if (c && typeof c.v === 'number') c.z = '#,##0';
        }
      });
      hoja['!cols'] = [18, 26, 24, 8, 17, 17, 17, 17, 24, 24, 18, 14, 30, 18, 14].map((w) => ({ wch: w }));
      hoja['!autofilter'] = { ref: `A${FILA_CAB}:O${ultima}` };
      hoja['!merges'] = [{ s: { r: 0, c: 0 }, e: { r: 0, c: 14 } }, { s: { r: 1, c: 0 }, e: { r: 1, c: 14 } }];
      XLSX.utils.book_append_sheet(libro, hoja, 'Arriendos');
      XLSX.writeFile(libro, `${d.archivo}.xlsx`);
    } catch (e) {
      console.error(e); aviso('No se pudo generar el Excel: ' + (e.message || e), 'err');
    } finally { boton.disabled = false; boton.textContent = t0; }
  }

  // ---- Selector de período (Día / Semana / Mes) ---------------------------
  function pintarPeriodo() {
    document.querySelectorAll('#arrPeriodo [data-modo]').forEach((b) => {
      const on = b.dataset.modo === S.modo;
      b.classList.toggle('activo', on);
      b.setAttribute('aria-pressed', on ? 'true' : 'false');
    });
    const rot = $('arrPeriodoRotulo');
    if (rot) rot.textContent = rotuloRango(S.modo, $('arrDesde').value, $('arrHasta').value);
    if ($('arrRef') && S.ref) $('arrRef').value = S.ref;
  }
  // Fija Desde/Hasta según modo + referencia y recarga la lista.
  function aplicarPeriodo(modo, ref, recargar = true) {
    S.modo = modo; S.ref = ref;
    const r = rangoDe(modo, ref);
    $('arrDesde').value = r.desde; $('arrHasta').value = r.hasta;
    pintarPeriodo();
    if (recargar) cargar();
  }
  function moverPeriodo(dir) {
    const modo = S.modo === 'rango' ? 'mes' : S.modo;
    let ref = S.ref || hoySantiago();
    if (modo === 'dia') ref = sumarDias(ref, dir);
    else if (modo === 'semana') ref = sumarDias(ref, 7 * dir);
    else {
      const [y, m] = partesYmd(ref);
      const d = new Date(Date.UTC(y, m - 1 + dir, 1));
      ref = ymdUtc(d);
    }
    aplicarPeriodo(modo, ref);
  }

  // ---- Arranque ----------------------------------------------------------
  function iniciar() {
    // Por defecto: el mes en curso (hora de Chile).
    aplicarPeriodo('mes', hoySantiago(), false);

    // Período: Día / Semana / Mes + anterior / hoy / siguiente + fecha de referencia.
    document.querySelectorAll('#arrPeriodo [data-modo]').forEach((b) =>
      b.addEventListener('click', () => aplicarPeriodo(b.dataset.modo, S.ref || hoySantiago())));
    $('arrPrev').addEventListener('click', () => moverPeriodo(-1));
    $('arrNext').addEventListener('click', () => moverPeriodo(1));
    $('arrHoy').addEventListener('click', () =>
      aplicarPeriodo(S.modo === 'rango' ? 'dia' : S.modo, hoySantiago()));
    $('arrRef').addEventListener('change', () => {
      if ($('arrRef').value) aplicarPeriodo(S.modo === 'rango' ? 'dia' : S.modo, $('arrRef').value);
    });
    // Fechas manuales: siguen funcionando; dejan el período en "rango".
    ['arrDesde', 'arrHasta'].forEach((id) => $(id).addEventListener('change', () => {
      S.modo = 'rango'; pintarPeriodo();
    }));

    $('btnBuscarArriendos').addEventListener('click', cargar);
    $('arrEstado').addEventListener('change', () => { dibujarTabla(); });
    $('arrEspacio').addEventListener('change', cargar);
    $('btnNuevaReserva').addEventListener('click', abrirReserva);
    $('btnPdfArriendos').addEventListener('click', (e) => exportarPdf(e.currentTarget));
    $('btnExcelArriendos').addEventListener('click', (e) => exportarExcel(e.currentTarget));

    $('arrTbody').addEventListener('click', (ev) => {
      const tr = ev.target.closest('tr[data-id]');
      if (!tr) return;
      S.seleccion = tr.dataset.id;
      dibujarTabla(); dibujarDetalle();
    });
    $('arrTbody').addEventListener('keydown', (ev) => {
      if (ev.key !== 'Enter') return;
      ev.target.closest('tr[data-id]')?.click();
    });
    $('arrDetalle').addEventListener('click', (ev) => {
      const c = ev.target.closest('[data-cancelar]');
      if (c) return cancelarReserva(c.dataset.cancelar);
      const comp = ev.target.closest('[data-comprobante]');
      if (comp) return sacarComprobante(comp.dataset.comprobante, comp);
      const img = ev.target.closest('[data-ruta]');
      if (img && typeof mostrarImagenEnModal === 'function') {
        mostrarImagenEnModal(img.dataset.bucket, img.dataset.ruta, img.dataset.tit);
      }
    });

    // Pestaña, botón Actualizar y selectores de instalación (los gestiona panel.js).
    const activa = () => document.querySelector('.pestana.activa')?.dataset.tab === 'arriendos';
    document.querySelector('.pestana[data-tab="arriendos"]')
      .addEventListener('click', () => setTimeout(cargar, 0));
    $('btnActualizar')?.addEventListener('click', () => { if (activa()) setTimeout(cargar, 0); });
    $('arrCondo').addEventListener('change', () => setTimeout(cargar, 0));
    $('selectorInstalacion')?.addEventListener('change', () => { if (activa()) setTimeout(cargar, 0); });
  }

  if (document.querySelector('.pestana[data-tab="arriendos"]') && $('arrTbody')) iniciar();
  return { cargar };
})();
