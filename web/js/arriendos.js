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
  const RPC_PAGADO = 'arriendo_marcar_pagado';   // migración 61
  // Espacios que cobran el uso ($15.000 por turno, se paga a la administración).
  // La base no tiene una columna que lo diga: se asume por tipo (migración 61).
  const TIPOS_QUE_COBRAN = ['quincho', 'sala_multiuso'];

  const S = {
    cargado: false,
    espacios: [],
    filas: [],
    seleccion: null,
    cache: {},       // id arriendo -> { fotos }
    cargando: false,
  };

  const $ = (id) => document.getElementById(id);
  const esc = (t) => (typeof escapar === 'function' ? escapar(t) : String(t ?? ''));
  const dos = (n) => String(n).padStart(2, '0');

  const plata = (n) => (n == null || isNaN(n) ? '—' :
    '$' + Math.round(Number(n)).toLocaleString('es-CL'));
  const fechaCorta = (iso) => {
    if (!iso) return '—';
    const d = new Date(iso);
    return `${dos(d.getDate())}-${dos(d.getMonth() + 1)} ${dos(d.getHours())}:${dos(d.getMinutes())}`;
  };
  const fechaLarga = (iso) => {
    if (!iso) return '—';
    const d = new Date(iso);
    return `${dos(d.getDate())}-${dos(d.getMonth() + 1)}-${d.getFullYear()} ${dos(d.getHours())}:${dos(d.getMinutes())}`;
  };
  const soloHora = (iso) => {
    const d = new Date(iso);
    return `${dos(d.getHours())}:${dos(d.getMinutes())}`;
  };
  const ymd = (d) => `${d.getFullYear()}-${dos(d.getMonth() + 1)}-${dos(d.getDate())}`;
  const aInputLocal = (d) => `${ymd(d)}T${dos(d.getHours())}:${dos(d.getMinutes())}`;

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

  const cobraUso = (f) => TIPOS_QUE_COBRAN.includes(f.espacio_tipo);
  // Pago del uso: solo informativo, nunca bloquea la entrega ni la devolución.
  function pagoVisible(f) {
    if (!cobraUso(f) || f.estado === 'cancelado') return null;
    return f.pagado_en ? 'pagado' : 'pendiente';
  }
  const ROTULOS_PAGO = { pagado: 'Pagado', pendiente: 'Pendiente' };
  const chipPago = (f) => {
    const pv = pagoVisible(f);
    return pv ? `<span class="arr-chip arr-pago-${pv}">${ROTULOS_PAGO[pv]}</span>` : '—';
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
    if (S.cargando) return;
    S.cargando = true;
    const tbody = $('arrTbody');
    tbody.innerHTML = '<tr><td colspan="8" class="cargando">Cargando…</td></tr>';
    try {
      if (!S.cargado) { await cargarEspacios(); S.cargado = true; }
      else llenarSelectorEspacios();

      const d = $('arrDesde').value, h = $('arrHasta').value;
      const desde = d ? new Date(`${d}T00:00:00`).toISOString() : null;
      const hasta = h ? new Date(`${h}T23:59:59`).toISOString() : null;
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
      tbody.innerHTML = `<tr><td colspan="8" class="vacio">No pudimos cargar los arriendos: ${esc(e.message || e)}</td></tr>`;
      dibujarResumen();
    } finally {
      S.cargando = false;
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
      tbody.innerHTML = '<tr><td colspan="8" class="vacio">No hay arriendos para esos filtros.</td></tr>';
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
        <td>${garantia}</td>
        <td>${chipPago(f)}</td>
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
      <div id="arrDetCuerpo"><div class="cargando">Cargando fotos…</div></div>
      ${pagoVisible(f) ? `<div class="arr-pago-det">
        <div class="arr-fila-monto"><span>Pago del uso</span>${chipPago(f)}</div>
        ${f.pagado_en ? `<div class="arr-pago-nota">Pagado a la administración el ${fechaLarga(f.pagado_en)}.</div>` : '<div class="arr-pago-nota">El uso se paga a la administración. No bloquea la entrega ni la devolución.</div>'}
        <button class="btn-descargar arr-btn-pago" data-pagar="${esc(f.id)}" data-pagado="${f.pagado_en ? '0' : '1'}">${f.pagado_en ? 'Quitar pago' : 'Marcar pagado'}</button>
      </div>` : ''}
      ${f.estado === 'reservado' ? `<button class="btn-descargar btn-pdf arr-cancelar" data-cancelar="${esc(f.id)}">Cancelar reserva</button>` : ''}`;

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
      ${comprobante(f.entrega_firma_ruta, BUCKET_FIRMAS, 'Firma al entregar')}
      ${comprobante(f.devolucion_foto_ruta, BUCKET_FOTOS, 'Devolución (foto)')}
      ${comprobante(f.devolucion_firma_ruta, BUCKET_FIRMAS, 'Firma al devolver')}
    </div>`;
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
          <label class="arr-check"><input id="arrFVispera" type="checkbox"> Víspera de festivo</label>
          <div id="arrFTurnos" class="arr-turnos" aria-live="polite"></div>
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
    $('arrFIni').addEventListener('change', mostrarTurnos);
    $('arrFVispera').addEventListener('change', mostrarTurnos);
    $('arrFTurnos').addEventListener('click', elegirTurno);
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

  // Turnos del reglamento de Milagros (solo quincho y sala multiuso). El servidor
  // (arriendo_crear, migración 61) es quien manda; esto solo orienta a quien reserva.
  const DIAS = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
  function turnosDelDia(tipo, fechaYmd, vispera) {
    if (!TIPOS_QUE_COBRAN.includes(tipo) || !fechaYmd) return null;
    const [y, m, d] = fechaYmd.split('-').map(Number);
    const dow = new Date(y, m - 1, d).getDay();           // 0 = domingo … 6 = sábado
    if (dow === 1 && !vispera) return { dia: DIAS[dow], turnos: [] };
    const largo = vispera || dow === 5 || dow === 6;
    return { dia: DIAS[dow], turnos: [['10:00', '15:00'], ['16:00', largo ? '24:00' : '22:00']] };
  }
  function mostrarTurnos() {
    const cont = $('arrFTurnos');
    if (!cont) return;
    const e = S.espacios.find((x) => x.id === $('arrFEsp').value);
    const fecha = ($('arrFIni').value || '').slice(0, 10);
    const t = e ? turnosDelDia(e.tipo, fecha, $('arrFVispera').checked) : null;
    if (!t) { cont.innerHTML = ''; return; }
    if (!t.turnos.length) {
      cont.innerHTML = `<div class="arr-turnos-txt arr-turnos-no">El lunes no se arrienda ${e.tipo === 'quincho' ? 'el quincho' : 'la sala multiuso'}. Si es víspera de festivo, marca la casilla.</div>`;
      return;
    }
    cont.innerHTML = `<div class="arr-turnos-txt">Turnos de ${esc(e.nombre)} el ${t.dia}${$('arrFVispera').checked ? ' (víspera de festivo)' : ''}: ` +
      t.turnos.map((x) => `${x[0]}–${x[1]}`).join(' y ') +
      `. La reserva debe quedar completa dentro de un turno.</div>
      <div class="arr-turnos-btns">${t.turnos.map((x) =>
        `<button type="button" class="btn-neutro arr-turno-btn" data-desde="${x[0]}" data-hasta="${x[1]}">${x[0]}–${x[1]}</button>`).join('')}</div>`;
  }
  function elegirTurno(ev) {
    const b = ev.target.closest('.arr-turno-btn');
    if (!b) return;
    const fecha = ($('arrFIni').value || '').slice(0, 10);
    if (!fecha) return;
    $('arrFIni').value = `${fecha}T${b.dataset.desde}`;
    if (b.dataset.hasta === '24:00') {
      const [y, m, d] = fecha.split('-').map(Number);
      $('arrFFin').value = `${ymd(new Date(y, m - 1, d + 1))}T00:00`;
    } else {
      $('arrFFin').value = `${fecha}T${b.dataset.hasta}`;
    }
  }
  function mostrarInfoEspacio() {
    const e = S.espacios.find((x) => x.id === $('arrFEsp').value);
    $('arrFInfo').textContent = !e ? '' :
      [e.requiere_garantia ? `Garantía en efectivo: ${plata(e.monto_garantia)}` : 'Sin garantía',
        e.hora_desde && e.hora_hasta ? `Horario permitido ${String(e.hora_desde).slice(0, 5)}–${String(e.hora_hasta).slice(0, 5)}` : '']
        .filter(Boolean).join(' · ');
    mostrarTurnos();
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
        p_vispera: $('arrFVispera').checked,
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

  async function marcarPagado(id, pagado) {
    const f = S.filas.find((x) => x.id === id);
    if (!f) return;
    try {
      const { error } = await supabaseClient.rpc(RPC_PAGADO, { p_id: id, p_pagado: pagado });
      if (error) throw error;
      aviso(pagado ? 'Pago del uso marcado como pagado.' : 'Se quitó la marca de pago.', 'ok');
      await cargar();
    } catch (e) {
      aviso('No se pudo cambiar el pago: ' + (e.message || e), 'err');
    }
  }

  // ---- Exportar --------------------------------------------------------
  function datosExport() {
    const filas = filasFiltradas();
    const nombreInst = estado.condominioFiltro
      ? nombreInstalacion(estado.condominioFiltro) : 'Todas mis instalaciones';
    return { filas, nombreInst, desde: $('arrDesde').value, hasta: $('arrHasta').value };
  }
  const f2 = (s) => (s ? `${s.slice(8, 10)}-${s.slice(5, 7)}-${s.slice(0, 4)}` : '…');
  const fila = (f) => ({
    espacio: nombreEspacio(f), residente: f.residente_nombre || '', depto: f.depto || '',
    inicio: fechaLarga(f.inicio), termino: fechaLarga(f.termino),
    garantia: Number(f.garantia_monto) > 0 ? plata(f.garantia_monto) : 'Sin garantía',
    descuento: Number(f.descuento_monto) > 0 ? plata(f.descuento_monto) : '',
    motivo: f.descuento_motivo || '',
    devuelto: f.devolucion_monto != null ? plata(f.devolucion_monto) : '',
    estado: ROTULOS[estadoVisible(f)] || f.estado,
    pago: ROTULOS_PAGO[pagoVisible(f)] || '—',
  });

  async function exportarPdf(boton) {
    const d = datosExport();
    if (!d.filas.length) return aviso('No hay arriendos para exportar con esos filtros.', 'err');
    const t0 = boton.textContent; boton.disabled = true; boton.textContent = 'Generando…';
    try {
      await asegurarEscudo();
      const { jsPDF } = window.jspdf;
      const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
      dibujarCabeceraPdf(doc, 'Arriendo de espacios comunes',
        `${d.nombreInst} · Del ${f2(d.desde)} al ${f2(d.hasta)}`);
      const vivas = d.filas.filter((f) => f.estado !== 'cancelado');
      const ret = vivas.filter((f) => f.estado === 'entregado');
      const sumaRet = ret.reduce((a, f) => a + Number(f.garantia_monto || 0), 0);
      const sumaDesc = vivas.reduce((a, f) => a + Number(f.descuento_monto || 0), 0);
      doc.setFontSize(9); doc.setTextColor(60, 60, 70);
      doc.text(`Arriendos: ${vivas.length}   ·   Garantías retenidas: ${plata(sumaRet)} (${ret.length})   ·   ` +
        `Descuentos aplicados: ${plata(sumaDesc)}`, 14, 44);
      doc.autoTable({
        startY: 48,
        head: [['Espacio', 'Residente', 'Depto', 'Inicio', 'Término', 'Garantía', 'Pago', 'Descuento', 'Motivo', 'Devuelto', 'Estado']],
        body: d.filas.map((f) => { const r = fila(f); return [r.espacio, r.residente, r.depto, r.inicio, r.termino, r.garantia, r.pago, r.descuento, r.motivo, r.devuelto, r.estado]; }),
        styles: { font: 'helvetica', fontSize: 8, cellPadding: 1.8, overflow: 'linebreak' },
        headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255, fontStyle: 'bold' },
        alternateRowStyles: { fillColor: [248, 250, 252] },
        margin: { left: 14, right: 14 },
      });
      dibujarPiePdf(doc);
      doc.save(`arriendos-${nombreArchivoSeguro(d.nombreInst)}-${d.desde}-al-${d.hasta}.pdf`);
    } catch (e) {
      console.error(e); aviso('No se pudo generar el PDF: ' + (e.message || e), 'err');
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
      const hoja = XLSX.utils.json_to_sheet(d.filas.map((f) => {
        const r = fila(f);
        return {
          'Espacio': r.espacio, 'Residente': r.residente, 'Depto': r.depto,
          'Inicio': r.inicio, 'Término': r.termino,
          'Garantía recibida ($)': Number(f.garantia_monto) || 0,
          'Pago del uso': r.pago,
          'Descuento ($)': Number(f.descuento_monto) || 0, 'Motivo del descuento': r.motivo,
          'Garantía devuelta ($)': f.devolucion_monto != null ? Number(f.devolucion_monto) : '',
          'Estado': r.estado,
        };
      }));
      hoja['!cols'] = [18, 26, 8, 17, 17, 18, 13, 14, 30, 18, 14].map((w) => ({ wch: w }));
      hoja['!autofilter'] = { ref: hoja['!ref'] };
      XLSX.utils.book_append_sheet(libro, hoja, 'Arriendos');
      XLSX.writeFile(libro, `arriendos-${nombreArchivoSeguro(d.nombreInst)}-${d.desde}-al-${d.hasta}.xlsx`);
    } catch (e) {
      console.error(e); aviso('No se pudo generar el Excel: ' + (e.message || e), 'err');
    } finally { boton.disabled = false; boton.textContent = t0; }
  }

  // ---- Arranque ----------------------------------------------------------
  function iniciar() {
    const hoy = new Date();
    $('arrDesde').value = ymd(new Date(hoy.getFullYear(), hoy.getMonth(), 1));
    $('arrHasta').value = ymd(new Date(hoy.getTime() + 30 * 86400000));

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
      const pg = ev.target.closest('[data-pagar]');
      if (pg) return marcarPagado(pg.dataset.pagar, pg.dataset.pagado === '1');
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
