// ============================================================================
// Panel — lógica de la SPA (tabs + render)
// ============================================================================
// No usamos framework. Cada vista tiene su propia función de render que
// escribe HTML directo al DOM. Las vistas se cargan on-demand (al cambiar
// de pestaña) para no sumar latencia inicial.
// ============================================================================

const estado = {
  perfil: null,
  instalaciones: [],
  condominioFiltro: null, // null = todas
  mapa: null,
  mapaMarkers: [],
  // Últimas filas cargadas por vista: las guardamos para que los botones
  // "Descargar CSV" / "Descargar PDF" exporten exactamente lo que el usuario
  // está viendo sin re-pegarle al servidor.
  ultimasFilas: {
    resumen: [],
    ingresos: [],
    novedades: [],
    paquetes: [],
  },
  // Estado seleccionado en la pestaña Paquetes (afecta render + CSV).
  paquetesEstadoActual: 'en_porteria',
  // Encomiendas cuya foto quedó en el ÚLTIMO PDF descargado. Es la lista
  // exacta que ofrece borrar el botón "Ya guardé el PDF — borrar esas fotos":
  // ni una más ni una menos. Se vacía si se vuelve a filtrar.
  fotosParaBorrar: null,
};

// ============================================================================
// Arranque
// ============================================================================

(async function arrancar() {
  // Si no hay sesión, al login.
  const { data: { session } } = await supabaseClient.auth.getSession();
  if (!session) {
    window.location.replace('index.html');
    return;
  }

  // Perfil + instalaciones.
  try {
    estado.perfil = await api.perfil();
    estado.instalaciones = await api.misInstalaciones();
  } catch (e) {
    alert('No pudimos cargar tu perfil: ' + (e.message || e));
    await api.salir();
    return;
  }

  document.getElementById('rolUsuario').textContent =
    `${estado.perfil?.nombre_completo || 'Usuario'} · ${rotuloRol(estado.perfil?.rol)}`;

  llenarSelectorInstalacion();

  // Fechas por defecto del filtro de ingresos (últimos 7 días).
  const hoy = new Date();
  const hace7 = new Date(hoy.getTime() - 7 * 24 * 60 * 60 * 1000);
  document.getElementById('ingresosDesde').value = aYMD(hace7);
  document.getElementById('ingresosHasta').value = aYMD(hoy);

  // Listeners generales.
  document.getElementById('btnSalir').addEventListener('click', api.salir);
  document.getElementById('btnActualizar').addEventListener('click', () => {
    renderVistaActiva();
  });
  document.getElementById('selectorInstalacion')
    .addEventListener('change', (ev) => {
      estado.condominioFiltro = ev.target.value || null;
      sincronizarSelectoresDeInstalacion();
      renderVistaActiva();
    });
  document.querySelectorAll('.filtro-condo').forEach((sel) => {
    sel.addEventListener('change', (ev) => {
      estado.condominioFiltro = ev.target.value || null;
      sincronizarSelectoresDeInstalacion();
      renderVistaActiva();
    });
  });

  document.querySelectorAll('.pestana').forEach((btn) => {
    btn.addEventListener('click', () => cambiarTab(btn.dataset.tab));
  });

  document.getElementById('btnFiltrarIngresos').addEventListener('click',
    renderIngresos);
  document.getElementById('btnFiltrarNovedades').addEventListener('click',
    renderNovedades);
  document.getElementById('btnFiltrarPaquetes').addEventListener('click',
    renderPaquetes);
  document.getElementById('cerrarModal').addEventListener('click', cerrarModal);
  iniciarChat();

  // Descargas CSV.
  document.getElementById('btnCsvIngresos').addEventListener('click',
    descargarCsvIngresos);
  document.getElementById('btnCsvNovedades').addEventListener('click',
    descargarCsvNovedades);
  document.getElementById('btnCsvPaquetes').addEventListener('click',
    descargarCsvPaquetes);

  // Descargas PDF.
  document.getElementById('btnPdfResumen').addEventListener('click',
    descargarPdfResumenHandler);
  document.getElementById('btnPdfIngresos').addEventListener('click',
    descargarPdfIngresos);
  document.getElementById('btnPdfNovedades').addEventListener('click',
    descargarPdfNovedades);
  document.getElementById('btnPdfPaquetes').addEventListener('click',
    descargarPdfPaquetes);
  document.getElementById('btnBorrarFotosPaquetes').addEventListener('click',
    pedirConfirmacionBorrarFotos);

  // Informes: catalogo de PDFs. Lo cablea una sola vez al cargar — cada
  // card abre su propio panel de filtros al clickearse, y el boton Volver
  // vuelve al catalogo.
  iniciarInformes();

  // Vista inicial.
  await renderResumen();
})();

// ============================================================================
// Barra superior + selector de instalación
// ============================================================================

function llenarSelectorInstalacion() {
  const sel = document.getElementById('selectorInstalacion');
  sel.innerHTML = '';
  const opcionTodas = document.createElement('option');
  opcionTodas.value = '';
  opcionTodas.textContent = estado.instalaciones.length > 1
    ? 'Todas mis instalaciones'
    : (estado.instalaciones[0]?.nombre || 'Sin instalación');
  sel.appendChild(opcionTodas);

  if (estado.instalaciones.length > 1) {
    for (const i of estado.instalaciones) {
      const op = document.createElement('option');
      op.value = i.id;
      op.textContent = i.nombre;
      sel.appendChild(op);
    }
  }
  llenarSelectoresDeInstalacionPorPestana();
}

/** Los filtros de Ingresos, Novedades y Paquetes tienen su propio selector de
 *  instalación. Todos comparten el valor con el de la barra superior
 *  (estado.condominioFiltro), así que cambiarlo en un lugar lo cambia en todos. */
function llenarSelectoresDeInstalacionPorPestana() {
  document.querySelectorAll('.filtro-condo').forEach((sel) => {
    sel.innerHTML = '';
    if (estado.instalaciones.length > 1) {
      sel.add(new Option('Todas mis instalaciones', ''));
      for (const i of estado.instalaciones) sel.add(new Option(i.nombre, i.id));
    } else {
      sel.add(new Option(estado.instalaciones[0]?.nombre || 'Sin instalación', ''));
    }
    sel.value = estado.condominioFiltro || '';
  });
}

function sincronizarSelectoresDeInstalacion() {
  const v = estado.condominioFiltro || '';
  document.getElementById('selectorInstalacion').value = v;
  document.querySelectorAll('.filtro-condo').forEach((sel) => { sel.value = v; });
}

/** Lee fecha + hora de una pestaña y devuelve el rango como objetos Date.
 *  Hora vacía = todo el día (00:00 al inicio, 23:59 al final). Una hora sin
 *  fecha se ignora, porque sola no define un momento. */
function rangoFechaHora(prefijo) {
  const val = (id) => document.getElementById(prefijo + id).value;
  const fd = val('Desde');
  const fh = val('Hasta');
  return {
    desde: fd ? new Date(`${fd}T${val('HoraDesde') || '00:00'}:00`) : null,
    hasta: fh ? new Date(`${fh}T${val('HoraHasta') || '23:59'}:59`) : null,
  };
}

function filtrarPorRango(filas, campoFecha, rango) {
  if (!rango.desde && !rango.hasta) return filas;
  return filas.filter((f) => {
    const t = new Date(f[campoFecha]);
    if (isNaN(t)) return false;
    if (rango.desde && t < rango.desde) return false;
    if (rango.hasta && t > rango.hasta) return false;
    return true;
  });
}

function rotuloRol(rol) {
  if (rol === 'administrador') return 'Administrador';
  if (rol === 'mandante') return 'Mandante';
  return rol || '—';
}

// ============================================================================
// Switch de pestañas
// ============================================================================

function cambiarTab(tabId) {
  document.querySelectorAll('.pestana').forEach((b) => {
    b.classList.toggle('activa', b.dataset.tab === tabId);
  });
  document.querySelectorAll('.vista').forEach((v) => {
    v.classList.toggle('oculta', v.dataset.vista !== tabId);
  });
  renderVistaActiva();
}

function tabActivo() {
  return document.querySelector('.pestana.activa')?.dataset.tab || 'resumen';
}

function renderVistaActiva() {
  const t = tabActivo();
  if (t === 'resumen') return renderResumen();
  if (t === 'ingresos') return renderIngresos();
  if (t === 'novedades') return renderNovedades();
  if (t === 'paquetes') return renderPaquetes();
  if (t === 'mapa') return renderMapa();
  if (t === 'chat') return renderChat();
  if (t === 'informes') return renderInformes();
}

// Volvemos al catalogo de informes cada vez que se abre la pestaña,
// para no dejar un panel abierto con filtros obsoletos.
function renderInformes() {
  const grid = document.getElementById('informesGrid');
  const panel = document.getElementById('informePanel');
  if (grid && grid.classList.contains('oculto') && panel) {
    panel.classList.add('oculto');
    grid.classList.remove('oculto');
    document.getElementById('informePanelContenido').innerHTML = '';
  }
}

// ============================================================================
// Vista RESUMEN
// ============================================================================

async function renderResumen() {
  const cont = document.getElementById('resumenCards');
  cont.innerHTML = '<div class="cargando">Cargando resumen…</div>';
  try {
    const filas = await api.resumen();
    const visibles = estado.condominioFiltro
      ? filas.filter((f) => f.condominio_id === estado.condominioFiltro)
      : filas;
    estado.ultimasFilas.resumen = visibles;
    if (visibles.length === 0) {
      cont.innerHTML = '<div class="vacio">No hay instalaciones para mostrar.</div>';
      return;
    }
    cont.innerHTML = visibles.map((f) => `
      <div class="card ${f.novedades_criticas > 0 ? 'card-critica' : ''}">
        <div class="card-head">
          <h3>${escapar(f.condominio_nombre)}</h3>
          <span class="chip chip-${f.condominio_tipo}">${rotuloTipo(f.condominio_tipo)}</span>
        </div>
        <div class="kpis">
          <div class="kpi">
            <div class="kpi-num ${f.guardias_de_turno > 0 ? 'ok' : 'warn'}">
              ${f.guardias_de_turno}
            </div>
            <div class="kpi-lbl">Guardias de turno</div>
          </div>
          <div class="kpi">
            <div class="kpi-num ${f.novedades_abiertas > 0 ? 'warn' : ''}">
              ${f.novedades_abiertas}
            </div>
            <div class="kpi-lbl">Novedades abiertas</div>
          </div>
          <div class="kpi">
            <div class="kpi-num ${f.novedades_criticas > 0 ? 'danger' : ''}">
              ${f.novedades_criticas}
            </div>
            <div class="kpi-lbl">Críticas</div>
          </div>
          <div class="kpi">
            <div class="kpi-num ${f.paquetes_en_porteria > 0 ? 'warn' : ''}">
              ${f.paquetes_en_porteria}
            </div>
            <div class="kpi-lbl">Paquetes en portería</div>
          </div>
          <div class="kpi">
            <div class="kpi-num">${f.accesos_hoy}</div>
            <div class="kpi-lbl">Accesos hoy</div>
          </div>
        </div>
      </div>
    `).join('');
  } catch (e) {
    cont.innerHTML = `<div class="vacio error">Error: ${escapar(e.message || String(e))}</div>`;
  }
}

// ============================================================================
// Vista INGRESOS
// ============================================================================

async function renderIngresos() {
  const tbody = document.getElementById('ingresosTbody');
  tbody.innerHTML = '<tr><td colspan="9" class="cargando">Cargando…</td></tr>';
  const rango = rangoFechaHora('ingresos');
  try {
    const filas = await api.ingresos({
      desde: rango.desde ? rango.desde.toISOString() : undefined,
      hasta: rango.hasta ? rango.hasta.toISOString() : undefined,
      condominioId: estado.condominioFiltro,
    });
    estado.ultimasFilas.ingresos = filas;
    if (filas.length === 0) {
      tbody.innerHTML = '<tr><td colspan="9" class="vacio">No hay ingresos en el período.</td></tr>';
      return;
    }
    tbody.innerHTML = filas.map((f) => `
      <tr class="${f.estado === 'denegado' ? 'fila-denegada' : ''}">
        <td>${formatearFecha(f.ocurrido_en)}</td>
        <td>${escapar(f.condominio_nombre)}</td>
        <td>${escapar(f.nombre || '—')}</td>
        <td>${rotuloTipoAcceso(f.tipo_acceso)}</td>
        <td class="${f.sentido === 'entrada' ? 'entrada' : 'salida'}">
          ${f.sentido === 'entrada' ? '→ Entrada' : '← Salida'}
          ${f.estado === 'denegado' ? '<span class="badge-rojo">DENEGADO</span>' : ''}
        </td>
        <td>${escapar(f.unidad || '—')}</td>
        <td><strong>${escapar(f.patente || '—')}</strong></td>
        <td>${escapar(f.autorizado_por || '—')}</td>
        <td>${escapar(f.guardia_nombre || '—')}</td>
      </tr>
    `).join('');
  } catch (e) {
    tbody.innerHTML = `<tr><td colspan="9" class="vacio error">Error: ${escapar(e.message || String(e))}</td></tr>`;
  }
}

// ============================================================================
// Vista NOVEDADES
// ============================================================================

async function renderNovedades() {
  const cont = document.getElementById('novedadesLista');
  cont.innerHTML = '<div class="cargando">Cargando…</div>';
  const estadoFiltro = document.getElementById('novedadesEstado').value;
  try {
    const todas = await api.novedades({
      estado: estadoFiltro || null,
      condominioId: estado.condominioFiltro,
    });
    const filas = filtrarPorRango(todas, 'ocurrido_en', rangoFechaHora('novedades'));
    estado.ultimasFilas.novedades = filas;
    if (filas.length === 0) {
      cont.innerHTML = '<div class="vacio">Sin novedades en este filtro.</div>';
      return;
    }
    cont.innerHTML = filas.map((f, i) => `
      <div class="card novedad gravedad-${f.gravedad}" data-i="${i}">
        <div class="card-head">
          <h3>${escapar(f.titulo)}</h3>
          <span class="chip chip-${f.gravedad}">${rotuloGravedad(f.gravedad)}</span>
        </div>
        <div class="meta">
          <span>${formatearFecha(f.ocurrido_en)}</span>
          <span>${escapar(f.condominio_nombre)}</span>
          <span>${escapar(f.reportado_por_nombre || 'Sistema')}</span>
          <span class="chip-estado chip-estado-${escapar(f.estado)}">${escapar(f.estado)}</span>
        </div>
        ${f.descripcion ? `<p>${escapar(f.descripcion)}</p>` : ''}
        ${(f.fotos && f.fotos.length) ? `<div class="mini-fotos" data-fotos='${encodeURIComponent(JSON.stringify(f.fotos))}'>📷 ${f.fotos.length} foto${f.fotos.length > 1 ? 's' : ''} (click para ver)</div>` : ''}
      </div>
    `).join('');

    cont.querySelectorAll('.mini-fotos').forEach((el) => {
      el.addEventListener('click', async () => {
        const fotos = JSON.parse(decodeURIComponent(el.dataset.fotos));
        await mostrarFotosEnModal(fotos);
      });
    });
  } catch (e) {
    cont.innerHTML = `<div class="vacio error">Error: ${escapar(e.message || String(e))}</div>`;
  }
}

async function mostrarFotosEnModal(paths) {
  const mod = document.getElementById('modalContenido');
  mod.innerHTML = '<div class="cargando">Cargando fotos…</div>';
  abrirModal();
  const urls = await Promise.all(paths.map((p) => api.urlFoto('paquetes', p)));
  mod.innerHTML = urls
    .filter(Boolean)
    .map((u) => `<img src="${u}" alt="Foto de novedad" class="foto-modal">`)
    .join('') || '<div class="vacio">No pudimos cargar las fotos.</div>';
}

// ============================================================================
// Vista PAQUETES
// ============================================================================

async function renderPaquetes() {
  const cont = document.getElementById('paquetesLista');
  cont.innerHTML = '<div class="cargando">Cargando…</div>';
  const estadoSel = document.getElementById('paquetesEstado').value;
  // Lo que se filtre ahora ya no es lo que quedó en el último PDF.
  ocultarAvisoBorrarFotos();
  // "" = todos; 'en_porteria' | 'entregado' = filtro específico
  estado.paquetesEstadoActual = estadoSel || null;
  try {
    const todas = await api.paquetes({
      condominioId: estado.condominioFiltro,
      estado: estadoSel === '' ? null : estadoSel,
    });
    // Fecha usada: la de entrega si se miran los ya entregados; si no, la de
    // recepción en portería.
    const rangoPaq = rangoFechaHora('paquetes');
    const filas = estadoSel === 'entregado'
      ? filtrarPorRango(todas, 'entregado_en', rangoPaq)
      : filtrarPorRango(todas, 'recibido_en', rangoPaq);
    estado.ultimasFilas.paquetes = filas;
    if (filas.length === 0) {
      const msg = estadoSel === 'entregado'
        ? 'Sin paquetes entregados en el histórico.'
        : estadoSel === 'en_porteria'
          ? 'No hay paquetes pendientes de retiro.'
          : 'Sin paquetes para mostrar.';
      cont.innerHTML = `<div class="vacio">${msg}</div>`;
      return;
    }
    cont.innerHTML = filas.map((f) => renderCardPaquete(f)).join('');

    // Click en firma/foto abre modal con la imagen a tamaño grande.
    cont.querySelectorAll('.mini-firma, .mini-foto-paquete').forEach((el) => {
      el.addEventListener('click', async () => {
        const path = el.dataset.path;
        const bucket = el.dataset.bucket;
        const titulo = el.dataset.titulo;
        await mostrarImagenEnModal(bucket, path, titulo);
      });
    });
  } catch (e) {
    cont.innerHTML = `<div class="vacio error">Error: ${escapar(e.message || String(e))}</div>`;
  }
}

/** Renderiza una tarjeta de paquete, con columnas distintas según su estado. */
function renderCardPaquete(f) {
  const entregado = f.estado === 'entregado';
  const chipEstado = entregado
    ? '<span class="chip chip-ok">ENTREGADO</span>'
    : (f.dias_en_porteria > 7
        ? `<span class="chip chip-critica">${f.dias_en_porteria} día${f.dias_en_porteria === 1 ? '' : 's'} atrasado</span>`
        : `<span class="chip chip-info">${f.dias_en_porteria} día${f.dias_en_porteria === 1 ? '' : 's'}</span>`);

  const metaEntrega = entregado ? `
    <div class="meta meta-entrega">
      <span><strong>Retiró:</strong> ${escapar(f.retirado_por || f.destinatario || '—')}</span>
      <span><strong>Entregado:</strong> ${formatearFecha(f.entregado_en)}</span>
      <span><strong>Por:</strong> ${escapar(f.guardia_entrega || '—')}</span>
      <span>${f.identidad_validada ? '✓ Identidad validada' : '⚠ Sin validar'}</span>
    </div>
    <div class="mini-pruebas">
      ${f.firma_url ? `<button class="mini-firma" data-bucket="firmas" data-path="${escapar(f.firma_url)}" data-titulo="Firma del residente">✍ Ver firma</button>` : '<span class="sin-prueba">Sin firma</span>'}
      ${f.fotos_borradas_en
        ? `<span class="sin-prueba">Foto borrada (ya informada) · ${formatearFecha(f.fotos_borradas_en)}</span>`
        : (f.foto_entrega_url || f.foto_url) ? `<button class="mini-foto-paquete" data-bucket="paquetes" data-path="${escapar(f.foto_entrega_url || f.foto_url)}" data-titulo="Foto del paquete">📷 Ver foto del paquete</button>` : ''}
    </div>
  ` : '';

  return `
    <div class="card paquete ${!entregado && f.dias_en_porteria > 7 ? 'card-atrasado' : ''} ${entregado ? 'card-entregado' : ''}">
      <div class="card-head">
        <h3>${escapar(f.destinatario || 'Sin destinatario')}</h3>
        ${chipEstado}
      </div>
      <div class="meta">
        <span>Unidad ${escapar(f.unidad || '—')}</span>
        <span>${escapar(f.condominio_nombre)}</span>
        <span>Recibido ${formatearFecha(f.recibido_en)}</span>
        <span>por ${escapar(f.guardia_receptor || '—')}</span>
      </div>
      ${f.descripcion ? `<p>${escapar(f.descripcion)}</p>` : ''}
      ${metaEntrega}
    </div>
  `;
}

/** Muestra una sola imagen (firma o foto) a tamaño grande en el modal. */
async function mostrarImagenEnModal(bucket, path, titulo) {
  const mod = document.getElementById('modalContenido');
  mod.innerHTML = '<div class="cargando">Cargando…</div>';
  abrirModal();
  const url = await api.urlFoto(bucket, path);
  if (!url) {
    mod.innerHTML = '<div class="vacio">No pudimos cargar la imagen.</div>';
    return;
  }
  mod.innerHTML = `
    <h3 class="titulo-modal">${escapar(titulo || '')}</h3>
    <img src="${url}" alt="${escapar(titulo || '')}" class="foto-modal">
  `;
}

// ============================================================================
// Vista MAPA (guardias en vivo)
// ============================================================================

async function renderMapa() {
  const lista = document.getElementById('mapaLista');
  lista.innerHTML = '<div class="cargando">Cargando guardias de turno…</div>';
  try {
    const guardias = await api.guardiasDeTurno({
      condominioId: estado.condominioFiltro,
    });

    // Inicializar mapa si todavía no.
    if (!estado.mapa) {
      estado.mapa = L.map('mapa').setView([-33.4489, -70.6693], 12);
      // Satelital de Esri con labels de calles encima. Antes usábamos OSM
      // (tile.openstreetmap.org) pero a veces fallaba cargando los tiles y
      // el mapa quedaba en blanco — Manuel lo reportó el 10/11/2026 al
      // mirar el PDF de la ronda de Encomenderos. Esri es más estable y
      // muestra la imagen aérea con los nombres de las calles arriba.
      L.tileLayer(
        'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
        { attribution: '© Esri', maxZoom: 19 }
      ).addTo(estado.mapa);
      L.tileLayer(
        'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}',
        { maxZoom: 19 }
      ).addTo(estado.mapa);
      L.tileLayer(
        'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
        { maxZoom: 19 }
      ).addTo(estado.mapa);
    }

    // Limpiar markers anteriores.
    estado.mapaMarkers.forEach((m) => estado.mapa.removeLayer(m));
    estado.mapaMarkers = [];

    const puntos = [];
    for (const g of guardias) {
      if (g.ultima_lat == null || g.ultima_lng == null) continue;
      const latlng = [parseFloat(g.ultima_lat), parseFloat(g.ultima_lng)];
      const est = estadoSenal(g);
      const icono = L.divIcon({
        className: `marker-guardia senal-${est.clase}`,
        html: '<div class="pulso"></div><div class="pin"></div>',
        iconSize: [24, 24],
        iconAnchor: [12, 12],
      });
      const m = L.marker(latlng, { icon: icono }).addTo(estado.mapa);
      m.bindPopup(`
        <strong>${escapar(g.guardia_nombre)}</strong><br>
        ${escapar(g.condominio_nombre)}<br>
        ${g.punto_acceso ? escapar(g.punto_acceso) + '<br>' : ''}
        ${est.texto} · última señal ${g.ultima_ubicacion_en ? haceCuanto(g.ultima_ubicacion_en) : 'nunca'}
      `);
      estado.mapaMarkers.push(m);
      puntos.push(latlng);
    }

    if (puntos.length > 0) {
      estado.mapa.fitBounds(puntos, { padding: [40, 40], maxZoom: 15 });
    }
    // Forzar un resize por si el div estaba oculto cuando se creó.
    setTimeout(() => estado.mapa.invalidateSize(), 50);

    if (guardias.length === 0) {
      lista.innerHTML = '<div class="vacio">No hay guardias con turno abierto en este momento.</div>';
      return;
    }
    lista.innerHTML = guardias.map((g) => {
      const est = estadoSenal(g);
      return `
      <div class="card guardia-vivo senal-${est.clase}">
        <div class="card-head">
          <h3>${escapar(g.guardia_nombre)}</h3>
          <span class="chip chip-senal-${est.clase}" title="Última señal GPS: ${escapar(g.ultima_ubicacion_en ? haceCuanto(g.ultima_ubicacion_en) : 'nunca')}">
            ${escapar(est.texto)}${g.ultima_ubicacion_en && est.clase !== 'vivo' ? ' · ' + haceCuanto(g.ultima_ubicacion_en) : ''}
          </span>
        </div>
        <div class="meta">
          <span>${escapar(g.condominio_nombre)}</span>
          ${g.punto_acceso ? `<span>${escapar(g.punto_acceso)}</span>` : ''}
          <span>Turno abierto ${formatearFecha(g.inicio)}</span>
          ${g.guardia_telefono ? `<a href="tel:${escapar(String(g.guardia_telefono).replace(/[^0-9+]/g, ''))}" class="link-telefono">📞 ${escapar(g.guardia_telefono)}</a>` : ''}
        </div>
      </div>
    `;
    }).join('');
  } catch (e) {
    lista.innerHTML = `<div class="vacio error">Error: ${escapar(e.message || String(e))}</div>`;
  }
}

// Qué tan "en línea" está un guardia según su último GPS. Mismas reglas que
// la app del administrador: <10 min en línea, 10-30 min demorado, más de
// 30 min sin señal (probablemente ya se fue o se le apagó el teléfono).
// Los turnos que quedan sin señal se cierran solos (migración 45).
function estadoSenal(g) {
  const minDesdeInicio = (Date.now() - new Date(g.inicio).getTime()) / 60000;
  if (!g.ultima_ubicacion_en) {
    if (minDesdeInicio < 5) return { clase: 'esperando', texto: 'Buscando GPS…' };
    return { clase: 'frio', texto: 'Sin señal' };
  }
  const min = (Date.now() - new Date(g.ultima_ubicacion_en).getTime()) / 60000;
  if (min < 10) return { clase: 'vivo', texto: 'En línea' };
  if (min < 30) return { clase: 'demorado', texto: 'Señal demorada' };
  return { clase: 'frio', texto: 'Sin señal' };
}

// ============================================================================
// Modal
// ============================================================================

function abrirModal() {
  document.getElementById('modalDetalle').classList.remove('oculto');
}
function cerrarModal() {
  document.getElementById('modalDetalle').classList.add('oculto');
}

// ============================================================================
// Vista CHAT (una sala por instalación)
// ============================================================================

const chat = { sala: null, canal: null, timer: null, ultimoId: null };

function iniciarChat() {
  const sel = document.getElementById('chatCondo');
  sel.innerHTML = estado.instalaciones
    .map((i) => `<option value="${escapar(i.id)}">${escapar(i.nombre)}</option>`)
    .join('');
  sel.addEventListener('change', () => abrirSalaChat(sel.value));
  const barra = document.getElementById('chatStickers');
  barra.innerHTML = STICKERS_WEB.map(([e, t], k) =>
    `<button type="button" class="chat-sticker-btn ${STICKER_CLASE[e] || ''}" data-k="${k}" title="${escapar(t)}"><span class="e">${e}</span>${escapar(t)}</button>`).join('');
  barra.addEventListener('click', async (ev) => {
    const b = ev.target.closest('.chat-sticker-btn');
    if (!b || !chat.sala) return;
    const [e, t] = STICKERS_WEB[Number(b.dataset.k)];
    try {
      await api.chatEnviar(chat.sala, `::sticker::${e} ${t}`);
      await cargarMensajesChat();
    } catch (err) { alert('No se pudo enviar: ' + (err.message || err)); }
  });
  document.getElementById('chatForm').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const caja = document.getElementById('chatTexto');
    const texto = caja.value.trim();
    if (!texto || !chat.sala) return;
    const boton = document.getElementById('chatEnviar');
    boton.disabled = true;
    try {
      await api.chatEnviar(chat.sala, texto);
      caja.value = '';
      await cargarMensajesChat();
    } catch (e) {
      alert('No se pudo enviar: ' + (e.message || e));
    } finally {
      boton.disabled = false;
      caja.focus();
    }
  });
}

function renderChat() {
  if (estado.instalaciones.length === 0) {
    document.getElementById('chatMensajes').innerHTML =
      '<div class="vacio">No tienes instalaciones.</div>';
    return;
  }
  const sel = document.getElementById('chatCondo');
  if (estado.condominioFiltro) sel.value = estado.condominioFiltro;
  abrirSalaChat(sel.value);
}

function abrirSalaChat(condominioId) {
  if (chat.sala === condominioId && chat.canal) {
    cargarMensajesChat();
    return;
  }
  cerrarSalaChat();
  chat.sala = condominioId;
  chat.ultimoId = null;
  document.getElementById('chatMensajes').innerHTML =
    '<div class="cargando">Cargando mensajes…</div>';
  cargarMensajesChat();
  chat.canal = supabaseClient
    .channel('chat_' + condominioId)
    .on('postgres_changes', {
      event: '*', schema: 'public', table: 'chat_mensajes',
      filter: 'condominio_id=eq.' + condominioId,
    }, () => cargarMensajesChat())
    .on('postgres_changes', {
      event: '*', schema: 'public', table: 'chat_reacciones',
      filter: 'condominio_id=eq.' + condominioId,
    }, () => cargarMensajesChat())
    .subscribe();
  // Red de seguridad si se cae la conexión en vivo.
  chat.timer = setInterval(() => {
    if (tabActivo() === 'chat') cargarMensajesChat();
  }, 20000);
}

// Los stickers viajan como texto con la marca ::sticker:: al principio.
// Clase de color de cada sticker (solo para dibujarlo).
const STICKER_CLASE = {
  '👍': 'st-recibido', '✅': 'st-ronda', '🟢': 'st-sin-novedad', '🕔': 'st-llego',
  '🚨': 'st-apoyo', '📦': 'st-encomienda', '🚗': 'st-vehiculo', '🙏': 'st-gracias',
};

const STICKERS_WEB = [
  ['👍', 'Recibido'], ['✅', 'Ronda OK'], ['🟢', 'Sin novedad'],
  ['🕔', 'Llego en 5 min'], ['🚨', 'Necesito apoyo'],
  ['📦', 'Llegó encomienda'], ['🚗', 'Vehículo en portería'], ['🙏', 'Gracias'],
];

function stickerHtml(texto) {
  const i = texto.indexOf(' ');
  const emoji = i < 0 ? texto : texto.slice(0, i);
  const frase = i < 0 ? '' : texto.slice(i + 1);
  return `<div class="chat-sticker ${STICKER_CLASE[emoji] || ''}"><div class="chat-sticker-emoji">${escapar(emoji)}</div>` +
    `<div class="chat-sticker-frase">${escapar(frase)}</div></div>`;
}

function cerrarSalaChat() {
  if (chat.canal) supabaseClient.removeChannel(chat.canal);
  if (chat.timer) clearInterval(chat.timer);
  chat.canal = null;
  chat.timer = null;
  chat.sala = null;
}

async function cargarMensajesChat() {
  const sala = chat.sala;
  if (!sala) return;
  const cont = document.getElementById('chatMensajes');
  try {
    const [ms, reacs] = await Promise.all([api.chatLeer(sala), api.chatReacciones(sala)]);
    if (sala !== chat.sala) return; // cambió de sala mientras cargaba
    if (ms.length === 0) {
      cont.innerHTML = '<div class="vacio">Aún no hay mensajes. Escribe el primero.</div>';
      return;
    }
    const alFinal = cont.scrollTop + cont.clientHeight >= cont.scrollHeight - 40;
    const soyAdmin = estado.perfil?.rol === 'administrador';
    let dia = '';
    cont.innerHTML = ms.map((m) => {
      const cuando = new Date(m.creado_en);
      const d = cuando.toLocaleDateString('es-CL',
        { weekday: 'long', day: 'numeric', month: 'long' });
      const sep = d !== dia ? `<div class="chat-dia">${escapar(d)}</div>` : '';
      dia = d;
      const mio = m.autor_id === estado.perfil?.id;
      const rol = m.autor_rol === 'administrador' ? 'Administración'
        : m.autor_rol === 'mandante' ? 'Cliente' : 'Guardia';
      const hora = cuando.toLocaleTimeString('es-CL',
        { hour: '2-digit', minute: '2-digit' });
      const borrar = soyAdmin
        ? `<button class="chat-borrar" data-id="${escapar(m.id)}" title="Borrar">×</button>` : '';
      const fichas = ['👍', '✅'].map((e) => {
        const rs = reacs.filter((r) => r.mensaje_id === m.id && r.emoji === e);
        const mia = rs.some((r) => r.usuario_id === estado.perfil?.id);
        const quienes = rs.map((r) => r.usuario_nombre).join(', ');
        return `<button class="chat-reac ${mia ? 'mia' : ''}" data-id="${escapar(m.id)}" data-e="${e}" title="${escapar(quienes)}">${e}${rs.length ? ' ' + rs.length : ''}</button>`;
      }).join('');
      return `${sep}
        <div class="chat-msg ${mio ? 'mio' : ''} ${m.tipo === 'texto' && (m.texto || '').startsWith('::sticker::') ? 'sticker' : ''}">
          ${mio ? '' : `<div class="chat-autor rol-${escapar(m.autor_rol)}">${escapar(m.autor_nombre)} · ${rol}</div>`}
          ${m.tipo === 'foto'
            ? `<div class="chat-adjunto" data-tipo="foto" data-ruta="${escapar(m.foto_ruta)}">Cargando foto…</div>`
            : m.tipo === 'audio'
              ? `<div class="chat-adjunto" data-tipo="audio" data-ruta="${escapar(m.audio_ruta)}">Cargando audio…</div>`
              : (m.texto || '').startsWith('::sticker::')
                ? stickerHtml(m.texto.slice(11))
                : `<div class="chat-texto">${escapar(m.texto || '')}</div>`}
          <div class="chat-reacs">${fichas}</div>
          <div class="chat-hora">${hora} ${borrar}</div>
        </div>`;
    }).join('');
    cont.querySelectorAll('.chat-reac').forEach((b) => {
      b.addEventListener('click', async () => {
        try {
          await api.chatReaccionar(b.dataset.id, b.dataset.e);
          cargarMensajesChat();
        } catch (e) { alert('No se pudo reaccionar: ' + (e.message || e)); }
      });
    });
    cont.querySelectorAll('.chat-borrar').forEach((b) => {
      b.addEventListener('click', async () => {
        if (!confirm('¿Borrar este mensaje?')) return;
        try {
          await api.chatBorrar(b.dataset.id);
          cargarMensajesChat();
        } catch (e) { alert('No se pudo borrar: ' + (e.message || e)); }
      });
    });
    cont.querySelectorAll('.chat-adjunto').forEach(async (el) => {
      const url = await api.urlFoto('chat', el.dataset.ruta);
      if (!url) { el.textContent = 'Archivo no disponible'; return; }
      if (el.dataset.tipo === 'foto') {
        el.innerHTML = '';
        const a = document.createElement('a');
        a.href = url; a.target = '_blank'; a.rel = 'noopener';
        const img = document.createElement('img');
        img.src = url; img.className = 'chat-foto';
        img.addEventListener('load', () => { if (alFinal) cont.scrollTop = cont.scrollHeight; });
        a.appendChild(img);
        el.appendChild(a);
      } else {
        el.innerHTML = '';
        const au = document.createElement('audio');
        au.controls = true; au.preload = 'none'; au.src = url;
        el.appendChild(au);
      }
    });
    if (alFinal || chat.ultimoId === null) cont.scrollTop = cont.scrollHeight;
    chat.ultimoId = ms[ms.length - 1].id;
  } catch (e) {
    cont.innerHTML = `<div class="vacio error">No se pudo cargar el chat: ${escapar(e.message || e)}</div>`;
  }
}

// ============================================================================
// Helpers
// ============================================================================

function escapar(txt) {
  if (txt == null) return '';
  return String(txt)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#039;');
}

function formatearFecha(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  const hoy = new Date();
  const ayer = new Date(hoy.getTime() - 24 * 60 * 60 * 1000);
  const esHoy = d.toDateString() === hoy.toDateString();
  const esAyer = d.toDateString() === ayer.toDateString();
  const hora = d.toLocaleTimeString('es-CL', { hour: '2-digit', minute: '2-digit' });
  if (esHoy) return `Hoy ${hora}`;
  if (esAyer) return `Ayer ${hora}`;
  return d.toLocaleDateString('es-CL', { day: '2-digit', month: 'short' }) + ' ' + hora;
}

function haceCuanto(iso) {
  if (!iso) return 'sin señal';
  const ahora = Date.now();
  const t = new Date(iso).getTime();
  const dif = Math.round((ahora - t) / 1000); // segundos
  if (dif < 60) return 'hace segundos';
  if (dif < 3600) return `hace ${Math.floor(dif / 60)} min`;
  if (dif < 86400) return `hace ${Math.floor(dif / 3600)} h`;
  return `hace ${Math.floor(dif / 86400)} d`;
}

function aYMD(d) {
  return d.toISOString().substring(0, 10);
}

function rotuloTipo(tipo) {
  if (tipo === 'condominio') return 'Condominio';
  if (tipo === 'empresa') return 'Empresa';
  return 'Otro';
}

function rotuloTipoAcceso(t) {
  if (t === 'peatonal') return '🚶 Peatonal';
  if (t === 'vehicular') return '🚗 Vehicular';
  return t || '—';
}

function rotuloGravedad(g) {
  if (g === 'critica') return 'Crítica';
  if (g === 'alta') return 'Alta';
  if (g === 'media') return 'Media';
  if (g === 'baja') return 'Baja';
  return g || '—';
}

// ============================================================================
// Descarga CSV — una función por vista
// ============================================================================
// Cada botón exporta EXACTAMENTE las filas que el usuario está viendo
// (incluyendo el filtro aplicado). El nombre del archivo incluye la fecha
// y la instalación para que no se pisen entre descargas.

function nombreBaseArchivo(seccion) {
  const inst = estado.condominioFiltro
    ? (estado.instalaciones.find((i) => i.id === estado.condominioFiltro)
        ?.nombre_corto || 'instalacion')
    : 'todas';
  const hoy = new Date();
  const stamp = `${hoy.getFullYear()}-${String(hoy.getMonth() + 1).padStart(2, '0')}-${String(hoy.getDate()).padStart(2, '0')}`;
  return `tomass-${seccion}-${nombreArchivoSeguro(inst)}-${stamp}.csv`;
}

function descargarCsvIngresos() {
  const filas = estado.ultimasFilas.ingresos || [];
  if (filas.length === 0) {
    alert('No hay ingresos cargados para descargar. Filtrá primero.');
    return;
  }
  descargarCSV(
    nombreBaseArchivo('ingresos'),
    [
      { campo: 'ocurrido_en',       titulo: 'Fecha y hora' },
      { campo: 'condominio_nombre', titulo: 'Instalación' },
      { campo: 'nombre',            titulo: 'Persona' },
      { campo: 'tipo_acceso',       titulo: 'Tipo' },
      { campo: 'sentido',           titulo: 'Sentido' },
      { campo: 'estado',            titulo: 'Estado' },
      { campo: 'unidad',            titulo: 'Unidad' },
      { campo: 'patente',           titulo: 'Patente' },
      { campo: 'a_donde_va',        titulo: 'Destino' },
      { campo: 'autorizado_por',    titulo: 'Autorizó' },
      { campo: 'guardia_nombre',    titulo: 'Guardia' },
    ],
    filas,
  );
}

function descargarCsvNovedades() {
  const filas = estado.ultimasFilas.novedades || [];
  if (filas.length === 0) {
    alert('No hay novedades cargadas para descargar. Filtrá primero.');
    return;
  }
  descargarCSV(
    nombreBaseArchivo('novedades'),
    [
      { campo: 'ocurrido_en',           titulo: 'Fecha y hora' },
      { campo: 'condominio_nombre',     titulo: 'Instalación' },
      { campo: 'tipo',                  titulo: 'Tipo' },
      { campo: 'gravedad',              titulo: 'Gravedad' },
      { campo: 'titulo',                titulo: 'Título' },
      { campo: 'descripcion',           titulo: 'Descripción' },
      { campo: 'estado',                titulo: 'Estado' },
      { campo: 'reportado_por_nombre',  titulo: 'Reportó' },
    ],
    filas,
  );
}

function descargarCsvPaquetes() {
  const filas = estado.ultimasFilas.paquetes || [];
  if (filas.length === 0) {
    alert('No hay paquetes cargados para descargar. Filtrá primero.');
    return;
  }
  // Columnas que varían según el filtro: si solo son pendientes no tiene sentido
  // exportar 'entregado_en' porque viene null; si solo son entregados no tiene
  // sentido 'días en portería'. Para el filtro Todos exportamos todo.
  const esSoloEntregados = estado.paquetesEstadoActual === 'entregado';
  const esSoloPendientes = estado.paquetesEstadoActual === 'en_porteria';

  const cols = [
    { campo: 'condominio_nombre', titulo: 'Instalación' },
    { campo: 'destinatario',      titulo: 'Destinatario' },
    { campo: 'unidad',            titulo: 'Unidad' },
    { campo: 'descripcion',       titulo: 'Descripción' },
    { campo: 'recibido_en',       titulo: 'Recibido' },
    { campo: 'guardia_receptor',  titulo: 'Recibido por' },
  ];
  if (!esSoloEntregados) {
    cols.push({ campo: 'dias_en_porteria', titulo: 'Días en portería' });
  }
  if (!esSoloPendientes) {
    cols.push(
      { campo: 'estado',            titulo: 'Estado' },
      { campo: 'entregado_en',      titulo: 'Entregado' },
      { campo: 'retirado_por',      titulo: 'Retiró' },
      { campo: 'identidad_validada',titulo: 'Identidad validada' },
      { campo: 'guardia_entrega',   titulo: 'Entregado por' },
    );
  }

  descargarCSV(nombreBaseArchivo('paquetes'), cols, filas);
}

// ============================================================================
// Descarga PDF
// ============================================================================

function tituloConInstalacion(base) {
  if (!estado.condominioFiltro) return `${base} — Todas mis instalaciones`;
  const inst = estado.instalaciones.find((i) => i.id === estado.condominioFiltro);
  return `${base} — ${inst?.nombre || 'Instalación'}`;
}

function nombreBaseArchivoPdf(seccion) {
  // Igual que nombreBaseArchivo pero con extensión pdf en vez de csv.
  return nombreBaseArchivo(seccion).replace(/\.csv$/, '.pdf');
}

async function descargarPdfResumenHandler() {
  const filas = estado.ultimasFilas.resumen || [];
  if (filas.length === 0) {
    alert('No hay resumen cargado. Esperá a que termine de cargar.');
    return;
  }
  await descargarPdfResumen({
    filas,
    instalacionNombre: estado.condominioFiltro
      ? (estado.instalaciones.find((i) => i.id === estado.condominioFiltro)
          ?.nombre || 'Instalación')
      : 'Todas mis instalaciones',
  });
}

async function descargarPdfIngresos() {
  const filas = estado.ultimasFilas.ingresos || [];
  if (filas.length === 0) {
    alert('No hay ingresos cargados. Filtrá primero.');
    return;
  }
  const desde = document.getElementById('ingresosDesde').value;
  const hasta = document.getElementById('ingresosHasta').value;
  await descargarPDF({
    nombreArchivo: nombreBaseArchivoPdf('ingresos'),
    titulo: tituloConInstalacion('Informe de Ingresos'),
    subtitulo: desde && hasta
      ? `Del ${formatearFechaCorta(desde)} al ${formatearFechaCorta(hasta)}`
      : '',
    orientacion: 'landscape',
    columnas: [
      { campo: 'ocurrido_en',        titulo: 'Fecha y hora',  ancho: 32 },
      { campo: 'condominio_nombre',  titulo: 'Instalación',   ancho: 40 },
      { campo: 'nombre',             titulo: 'Persona',       ancho: 40 },
      { campo: 'tipo_acceso',        titulo: 'Tipo',          ancho: 20 },
      { campo: 'sentido',            titulo: 'Sentido',       ancho: 20 },
      { campo: 'unidad',             titulo: 'Unidad',        ancho: 18 },
      { campo: 'patente',            titulo: 'Patente',       ancho: 20 },
      { campo: 'autorizado_por',     titulo: 'Autorizó',      ancho: 35 },
      { campo: 'guardia_nombre',     titulo: 'Guardia',       ancho: 35 },
    ],
    filas,
  });
}

async function descargarPdfNovedades() {
  const filas = estado.ultimasFilas.novedades || [];
  if (filas.length === 0) {
    alert('No hay novedades cargadas. Filtrá primero.');
    return;
  }
  await descargarPDF({
    nombreArchivo: nombreBaseArchivoPdf('novedades'),
    titulo: tituloConInstalacion('Informe de Novedades'),
    subtitulo: '',
    orientacion: 'portrait',
    columnas: [
      { campo: 'ocurrido_en',          titulo: 'Fecha y hora', ancho: 32 },
      { campo: 'condominio_nombre',    titulo: 'Instalación',  ancho: 35 },
      { campo: 'tipo',                 titulo: 'Tipo',         ancho: 22 },
      { campo: 'gravedad',             titulo: 'Gravedad',     ancho: 20 },
      { campo: 'titulo',               titulo: 'Título' },
      { campo: 'estado',               titulo: 'Estado',       ancho: 20 },
      { campo: 'reportado_por_nombre', titulo: 'Reportó',      ancho: 30 },
    ],
    filas,
  });
}

async function descargarPdfPaquetes() {
  const filas = estado.ultimasFilas.paquetes || [];
  if (filas.length === 0) {
    alert('No hay paquetes cargados. Filtrá primero.');
    return;
  }
  const esSoloEntregados = estado.paquetesEstadoActual === 'entregado';
  const esSoloPendientes = estado.paquetesEstadoActual === 'en_porteria';

  const subtituloEstado =
    esSoloPendientes ? 'Pendientes de retiro'
      : esSoloEntregados ? 'Entregados (histórico)'
        : 'Todos';

  // Si el filtro es "pendientes de retiro" solamente, mantener el PDF
  // tabular — no hay foto de entrega ni firma todavía para esos paquetes.
  if (esSoloPendientes) {
    await descargarPDF({
      nombreArchivo: nombreBaseArchivoPdf('paquetes'),
      titulo: tituloConInstalacion('Informe de Paquetes'),
      subtitulo: subtituloEstado,
      orientacion: 'landscape',
      columnas: [
        { campo: 'condominio_nombre', titulo: 'Instalación',  ancho: 38 },
        { campo: 'destinatario',      titulo: 'Destinatario', ancho: 38 },
        { campo: 'unidad',            titulo: 'Unidad',       ancho: 18 },
        { campo: 'descripcion',       titulo: 'Descripción',  ancho: 50 },
        { campo: 'recibido_en',       titulo: 'Recibido',     ancho: 28 },
        { campo: 'guardia_receptor',  titulo: 'Recibido por', ancho: 32 },
        { campo: 'dias_en_porteria',  titulo: 'Días',         ancho: 14 },
      ],
      filas,
    });
    return;
  }

  // Para "Entregados" o "Todos" generamos el PDF detallado con tarjetas
  // que incluyen foto de la entrega + firma del residente.
  // Confirmar porque va a tardar unos segundos (bajar las imágenes).
  const cantidadConPruebas = filas.filter(
    (f) => f.foto_entrega_url || f.firma_url).length;
  const confirmar = confirm(
    `El PDF va a incluir las fotos y firmas de ${cantidadConPruebas} ` +
    `entregas. Esto puede tardar unos ${Math.ceil(cantidadConPruebas / 5)} ` +
    `segundos descargando las imágenes. ¿Continuar?`);
  if (!confirmar) return;

  mostrarProgresoPdf('Bajando fotos y firmas…', 0, filas.length);
  let idsConFotoEnPdf = [];
  try {
    idsConFotoEnPdf = await descargarPdfPaquetesConPruebas({
      filas,
      nombreArchivo: nombreBaseArchivoPdf('paquetes'),
      titulo: tituloConInstalacion('Informe de Paquetes'),
      subtitulo: subtituloEstado,
      alProgresar: (hechos, total) => {
        mostrarProgresoPdf('Bajando fotos y firmas…', hechos, total);
      },
    });
  } finally {
    cerrarProgresoPdf();
  }

  // Recién con el PDF ya descargado aparece la opción de borrar sus fotos.
  ofrecerBorrarFotos(filas, idsConFotoEnPdf || []);
}

// ============================================================================
// Borrar las fotos que ya quedaron en el PDF
// ============================================================================
// Solo el administrador, solo encomiendas ENTREGADAS (las que siguen en
// portería conservan su foto como prueba), y solo las que de verdad salieron
// con foto en el PDF. La firma y el registro escrito no se tocan nunca.
// El servidor (borrar-fotos-informadas) vuelve a comprobar todo esto.
// ============================================================================

function ofrecerBorrarFotos(filas, idsConFotoEnPdf) {
  if (estado.perfil?.rol !== 'administrador') return;
  const enPdf = new Set(idsConFotoEnPdf);
  const candidatas = filas.filter((f) =>
    f.estado === 'entregado' && !f.fotos_borradas_en && enPdf.has(f.id));
  if (candidatas.length === 0) return;

  const instalaciones = [...new Set(candidatas.map((f) => f.condominio_nombre))];
  estado.fotosParaBorrar = {
    ids: candidatas.map((f) => f.id),
    instalaciones,
  };

  const n = candidatas.length;
  document.getElementById('avisoBorrarFotosTexto').textContent =
    `El PDF incluye las fotos de ${n} ${n === 1 ? 'encomienda entregada' : 'encomiendas entregadas'} ` +
    `(${instalaciones.join(', ')}). Cuando lo tengas guardado, podés borrar ` +
    'esas fotos para liberar espacio. Las firmas y el registro quedan.';
  document.getElementById('btnBorrarFotosPaquetes').disabled = false;
  document.getElementById('avisoBorrarFotos').classList.remove('oculto');
}

function ocultarAvisoBorrarFotos() {
  estado.fotosParaBorrar = null;
  document.getElementById('avisoBorrarFotos')?.classList.add('oculto');
}

/** Ventana de confirmación: hay que escribir BORRAR, porque no tiene vuelta. */
function pedirConfirmacionBorrarFotos() {
  const pendiente = estado.fotosParaBorrar;
  if (!pendiente || pendiente.ids.length === 0) return;
  const n = pendiente.ids.length;

  const mod = document.getElementById('modalContenido');
  mod.innerHTML = `
    <h3 class="titulo-modal">¿Borrar las fotos de este informe?</h3>
    <p style="font-size:14px;line-height:1.5;margin:0 0 10px">
      Se van a borrar <strong>PARA SIEMPRE</strong> las fotos de
      <strong>${n} ${n === 1 ? 'encomienda' : 'encomiendas'}</strong>
      de ${escapar(pendiente.instalaciones.join(', '))}: las mismas que
      quedaron en el PDF que acabás de descargar.
    </p>
    <p style="font-size:14px;line-height:1.5;margin:0 0 10px">
      La <strong>firma</strong> del residente y el registro escrito (quién
      recibió, quién retiró, cuándo) <strong>no se tocan</strong>.
    </p>
    <p style="font-size:14px;line-height:1.5;margin:0 0 14px">
      Asegurate de tener el PDF guardado antes de seguir. Para confirmar,
      escribí <strong>BORRAR</strong>:
    </p>
    <input id="confirmarBorrarTexto" type="text" autocomplete="off"
      style="width:100%;padding:9px 10px;border:1px solid #ccc;border-radius:6px;font-size:14px;margin-bottom:14px">
    <div style="display:flex;gap:10px;justify-content:flex-end;flex-wrap:wrap">
      <button class="btn-primario" id="cancelarBorrarFotos">Cancelar</button>
      <button class="btn-borrar-fotos" id="confirmarBorrarFotos" disabled
        style="margin-left:0">Borrar ${n} ${n === 1 ? 'foto' : 'fotos'}</button>
    </div>
    <div id="resultadoBorrarFotos" style="margin-top:12px;font-size:13px"></div>
  `;
  abrirModal();

  const entrada = document.getElementById('confirmarBorrarTexto');
  const confirmar = document.getElementById('confirmarBorrarFotos');
  entrada.addEventListener('input', () => {
    confirmar.disabled = entrada.value.trim().toUpperCase() !== 'BORRAR';
  });
  entrada.focus();
  document.getElementById('cancelarBorrarFotos')
    .addEventListener('click', cerrarModal);
  confirmar.addEventListener('click', () => borrarFotosConfirmado(pendiente));
}

async function borrarFotosConfirmado(pendiente) {
  const confirmar = document.getElementById('confirmarBorrarFotos');
  const cancelar = document.getElementById('cancelarBorrarFotos');
  const resultado = document.getElementById('resultadoBorrarFotos');
  confirmar.disabled = true;
  cancelar.disabled = true;
  confirmar.textContent = 'Borrando fotos…';
  try {
    const r = await api.borrarFotosInformadas(pendiente.ids);
    ocultarAvisoBorrarFotos();
    resultado.style.color = '#065F46';
    resultado.textContent = r?.mensaje || 'Fotos borradas.';
    confirmar.style.display = 'none';
    cancelar.disabled = false;
    cancelar.textContent = 'Cerrar';
    // Volver a cargar la lista para que muestre "Foto borrada".
    renderPaquetes();
  } catch (e) {
    resultado.style.color = '#991B1B';
    resultado.textContent = e.message || 'No se pudieron borrar las fotos.';
    confirmar.disabled = false;
    cancelar.disabled = false;
    confirmar.textContent = 'Reintentar';
  }
}

// ============================================================================
// Overlay de progreso para descargas de PDF que tardan
// ============================================================================

function mostrarProgresoPdf(mensaje, hechos, total) {
  let overlay = document.getElementById('progresoPdf');
  if (!overlay) {
    overlay = document.createElement('div');
    overlay.id = 'progresoPdf';
    overlay.className = 'overlay-progreso';
    overlay.innerHTML = `
      <div class="caja-progreso">
        <div class="spinner-grande"></div>
        <div class="mensaje-progreso" id="mensajeProgreso"></div>
        <div class="barra-progreso-wrap">
          <div class="barra-progreso" id="barraProgreso"></div>
        </div>
        <div class="contador-progreso" id="contadorProgreso"></div>
      </div>
    `;
    document.body.appendChild(overlay);
  }
  document.getElementById('mensajeProgreso').textContent = mensaje;
  const pct = total > 0 ? Math.round((hechos / total) * 100) : 0;
  document.getElementById('barraProgreso').style.width = pct + '%';
  document.getElementById('contadorProgreso').textContent =
    `${hechos} de ${total}`;
}

function cerrarProgresoPdf() {
  const overlay = document.getElementById('progresoPdf');
  if (overlay) overlay.remove();
}

function formatearFechaCorta(ymd) {
  // "2026-09-01" -> "01/09/2026"
  if (!ymd || ymd.length !== 10) return ymd;
  const [a, m, d] = ymd.split('-');
  return `${d}/${m}/${a}`;
}
