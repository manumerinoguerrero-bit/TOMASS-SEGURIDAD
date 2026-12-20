// ============================================================================
// Tomass Seguridad — Generadores de informes del dashboard web
// ============================================================================
// Un dict `Informes` donde cada entrada es un informe distinto. Cada informe
// sabe dibujar su panel de filtros y generar su PDF.
//
// POR QUÉ SE GENERA ACÁ Y NO EN EL CELU
//   El PDF que generaba la app Flutter pedía el mapa satelital a Mapbox desde
//   la red del celular, y esa red a veces bloqueaba la respuesta — los PDFs
//   salían con "plano abstracto" en vez del mapa satelital. En la web usamos
//   Leaflet con tiles de Esri (sin API key), que es mucho más estable, y
//   capturamos el mapa con html2canvas para meterlo en el PDF. El PDF del
//   celular queda como respaldo cuando no hay computadora a mano.
// ============================================================================

const COLOR_GRAFITO_RGB = [13, 43, 94];
const COLOR_ROJO_RGB    = [198, 40, 40];
const COLOR_VERDE_RGB   = [39, 174, 96];
const COLOR_NARANJA_RGB = [245, 158, 11];
const COLOR_GRIS_RGB    = [107, 114, 128];

// --------------------------------------------------------------------------
// HELPERS COMPARTIDOS
// --------------------------------------------------------------------------

function fmtFechaHora(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  return d.toLocaleString('es-CL', {
    day: '2-digit', month: '2-digit', year: 'numeric',
    hour: '2-digit', minute: '2-digit',
  });
}

function fmtFecha(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  return d.toLocaleDateString('es-CL',
    { day: '2-digit', month: '2-digit', year: 'numeric' });
}

function fmtHora(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  return d.toLocaleTimeString('es-CL',
    { hour: '2-digit', minute: '2-digit' });
}

function primeroDelMes() {
  const d = new Date();
  d.setDate(1); d.setHours(0, 0, 0, 0);
  return d.toISOString().slice(0, 10);
}

function hoyIso() {
  return new Date().toISOString().slice(0, 10);
}

function haceDiasIso(dias) {
  const d = new Date();
  d.setDate(d.getDate() - dias);
  return d.toISOString().slice(0, 10);
}

// Ensancha un rango YYYY-MM-DD a timestamp UTC completo (00:00 a 23:59:59)
// para que las queries agarren todo el día en la zona local del usuario.
function rangoAConsulta(desde, hasta, horaDesde = '', horaHasta = '') {
  return {
    desde: new Date(`${desde}T${horaDesde || '00:00'}:00`).toISOString(),
    hasta: new Date(`${hasta}T${horaHasta || '23:59'}:59`).toISOString(),
  };
}

function nombreCondominioActual() {
  return estado.instalaciones.find((i) => i.id === estado.condominioFiltro)?.nombre
    || 'Todas';
}

function instalacionesAccesibles() {
  return estado.instalaciones.filter((i) => !!i.id);
}

// Bota un mensaje de error/éxito en el panel del informe activo.
function avisoEnPanel(texto, tono = 'ok') {
  const cont = document.getElementById('informePanelContenido');
  if (!cont) return;
  const d = document.createElement('div');
  d.className = tono === 'err' ? 'aviso-err' : 'aviso-ok';
  d.style.marginTop = '12px';
  d.style.padding = '10px 12px';
  d.style.borderRadius = '6px';
  d.style.fontSize = '13px';
  d.style.background = tono === 'err' ? '#FEE2E2' : '#D1FAE5';
  d.style.color = tono === 'err' ? '#991B1B' : '#065F46';
  d.textContent = texto;
  cont.appendChild(d);
  setTimeout(() => d.remove(), 6000);
}

// --------------------------------------------------------------------------
// PDF HEADER ESTÁNDAR
// --------------------------------------------------------------------------

function dibujarCabeceraPdf(doc, titulo, subtitulo) {
  const ancho = doc.internal.pageSize.getWidth();
  doc.setFillColor(...COLOR_GRAFITO_RGB);
  doc.rect(0, 0, ancho, 22, 'F');
  // El escudo de la empresa (ver dibujarEscudo en pdf.js). Si no cargó, el
  // texto vuelve a su lugar de siempre.
  const anchoEscudo = dibujarEscudo(doc, 14, 2.5, 17);
  const xTexto = anchoEscudo ? 14 + anchoEscudo + 4 : 14;
  doc.setTextColor(255, 255, 255);
  doc.setFontSize(10);
  doc.setFont('helvetica', 'bold');
  doc.text('TOMASS SEGURIDAD', xTexto, 10);
  doc.setFont('helvetica', 'normal');
  doc.setFontSize(8);
  doc.text('Informe generado desde el panel web', xTexto, 15);

  doc.setTextColor(26, 26, 46);
  doc.setFontSize(15);
  doc.setFont('helvetica', 'bold');
  doc.text(titulo, 14, 32);
  if (subtitulo) {
    doc.setFontSize(10);
    doc.setFont('helvetica', 'normal');
    doc.setTextColor(...COLOR_GRIS_RGB);
    doc.text(subtitulo, 14, 38);
  }
}

function dibujarPiePdf(doc) {
  const paginas = doc.getNumberOfPages();
  for (let i = 1; i <= paginas; i++) {
    doc.setPage(i);
    const ancho = doc.internal.pageSize.getWidth();
    const alto = doc.internal.pageSize.getHeight();
    doc.setFontSize(7.5);
    doc.setFont('helvetica', 'normal');
    doc.setTextColor(...COLOR_GRIS_RGB);
    const ts = new Date().toLocaleString('es-CL');
    doc.text(`Generado el ${ts} · Tomass Seguridad Privada`, 14, alto - 8);
    doc.text(`Página ${i} de ${paginas}`, ancho - 14, alto - 8,
      { align: 'right' });
  }
}

// --------------------------------------------------------------------------
// MAPA LEAFLET OCULTO: dibuja puntos + marcas y devuelve PNG via html2canvas.
// --------------------------------------------------------------------------

async function capturarMapaComoPng({ puntos, marcas = [], rastro = [], pins = [] }) {
  const divId = 'informeMapaOculto';
  const div = document.getElementById(divId);
  if (!div) return null;
  div.innerHTML = '';
  div.style.width = '900px';
  div.style.height = '600px';

  const mapa = L.map(div, {
    zoomControl: false, attributionControl: false, preferCanvas: true,
  });
  L.tileLayer(
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    { maxZoom: 19 }
  ).addTo(mapa);
  L.tileLayer(
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}',
    { maxZoom: 19 }
  ).addTo(mapa);
  L.tileLayer(
    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
    { maxZoom: 19 }
  ).addTo(mapa);

  const bounds = [];
  // Puntos de control (circulos grandes con número). Si el punto trae el flag
  // _marcado = true (lo marcó el guardia en esa ronda), va en VERDE; si no, en
  // grafito. Así se ve de un vistazo qué sectores cubrió y cuáles quedaron sin
  // marcar, dentro de la garita que le tocaba.
  for (const p of (puntos || [])) {
    if (!p.latitud || !p.longitud) continue;
    const latlng = [p.latitud, p.longitud];
    const col = p._marcado ? '#1E8449' : '#0D2B5E';
    L.circle(latlng, {
      radius: p.metros_de_tolerancia || 20,
      color: col, weight: 1, fillColor: col, fillOpacity: 0.12,
    }).addTo(mapa);
    L.marker(latlng, {
      icon: L.divIcon({
        className: 'pin-sector',
        html: `<div style="background:${col};color:white;border-radius:50%;width:26px;height:26px;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:12px;border:2px solid white;box-shadow:0 1px 3px rgba(0,0,0,.4)">${p.orden ?? ''}</div>`,
        iconSize: [26, 26], iconAnchor: [13, 13],
      }),
    }).addTo(mapa);
    bounds.push(latlng);
  }
  // Marcas (puntos chicos verdes o rojos según distancia)
  for (const m of (marcas || [])) {
    if (!m.marca_lat || !m.marca_lng) continue;
    const color = m.lejos ? '#C62828' : '#27AE60';
    L.circleMarker([m.marca_lat, m.marca_lng], {
      radius: 5, color: color, fillColor: color, fillOpacity: 0.9, weight: 1.5,
    }).addTo(mapa);
    bounds.push([m.marca_lat, m.marca_lng]);
  }
  // Rastro GPS (polyline)
  if (rastro.length > 1) {
    L.polyline(rastro, {
      color: '#C62828', weight: 3, opacity: 0.75,
    }).addTo(mapa);
    rastro.forEach((p) => bounds.push(p));
  }
  // Pins arbitrarios
  for (const p of pins) {
    L.circleMarker([p.lat, p.lng], {
      radius: 6, color: p.color || '#0D2B5E', fillColor: p.color || '#0D2B5E',
      fillOpacity: 0.9, weight: 2,
    }).addTo(mapa);
    if (p.etiqueta) {
      L.marker([p.lat, p.lng], {
        icon: L.divIcon({
          className: 'pin-hora',
          html: `<div style="background:rgba(255,255,255,.92);color:#0D2B5E;border-radius:4px;padding:1px 4px;font-weight:700;font-size:11px;white-space:nowrap;box-shadow:0 1px 3px rgba(0,0,0,.5);transform:translate(8px,-18px)">${p.etiqueta}</div>`,
          iconSize: [0, 0],
        }),
      }).addTo(mapa);
    }
    bounds.push([p.lat, p.lng]);
  }

  if (bounds.length === 0) {
    mapa.setView([-33.4489, -70.6693], 12);
  } else if (bounds.length === 1) {
    mapa.setView(bounds[0], 18);
  } else {
    mapa.fitBounds(bounds, { padding: [30, 30] });
  }

  // Esperar que los tiles estén listos — crucial: si capturamos antes, el
  // mapa sale a medio cargar y aparecen cuadros grises en el PDF.
  await new Promise((resolve) => {
    let listos = 0;
    const total = 3;
    mapa.eachLayer((l) => {
      if (l instanceof L.TileLayer) {
        l.on('load', () => { listos++; if (listos >= total) resolve(); });
      }
    });
    setTimeout(resolve, 4500); // red timeout de seguridad
  });
  // Una pequeña pausa adicional para que termine el repaint final.
  await new Promise((r) => setTimeout(r, 400));

  let dataUrl = null;
  try {
    const canvas = await html2canvas(div, {
      useCORS: true, allowTaint: true, backgroundColor: null, logging: false,
    });
    dataUrl = canvas.toDataURL('image/jpeg', 0.85);
  } catch (e) {
    console.error('html2canvas falló:', e);
  }
  mapa.remove();
  div.innerHTML = '';
  return dataUrl;
}

// --------------------------------------------------------------------------
// INFORME 1: RONDAS CON MAPA SATELITAL
// --------------------------------------------------------------------------

// ¿La hora de inicio de la ronda cae dentro del horario pedido?
// hd y hh son "HH:MM". Soporta ventanas que cruzan medianoche (ej. 22:00 a 06:00).
function rondaDentroDeHorario(iso, hd, hh) {
  if (!hd && !hh) return true;
  const d = new Date(iso);
  const min = d.getHours() * 60 + d.getMinutes();
  const [h1, m1] = (hd || '00:00').split(':').map(Number);
  const [h2, m2] = (hh || '23:59').split(':').map(Number);
  const desde = h1 * 60 + m1;
  const hasta = h2 * 60 + m2;
  if (desde <= hasta) return min >= desde && min <= hasta;
  return min >= desde || min <= hasta; // cruza medianoche
}

const InformeRondas = {
  nombre: 'Informe de rondas',

  async render() {
    const condos = instalacionesAccesibles();
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Informe de rondas con mapa satelital</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        PDF con la tabla de rondas del período y un mapa satelital por cada
        ronda mostrando los sectores y las marcaciones del guardia.
      </p>
      <div class="informe-filtros">
        <label>Instalación
          <select id="rndCondo">
            ${condos.map((c) => `<option value="${escapar(c.id)}">${escapar(c.nombre)}</option>`).join('')}
          </select>
        </label>
        <label>Desde
          <input type="date" id="rndDesde" value="${haceDiasIso(7)}">
        </label>
        <label>Hasta
          <input type="date" id="rndHasta" value="${hoyIso()}">
        </label>
        <label>Hora desde (opcional)
          <input type="time" id="rndHoraDesde">
        </label>
        <label>Hora hasta (opcional)
          <input type="time" id="rndHoraHasta">
        </label>
        <label>Guardia (opcional)
          <select id="rndGuardia"><option value="">— Todos —</option></select>
        </label>
        <label>Garita (opcional)
          <select id="rndGarita"><option value="">— Todas —</option></select>
        </label>
      </div>
      <div class="informe-botones">
        <button class="btn-primario" id="rndGenerar">Generar PDF</button>
      </div>
    `;
    const refreshFiltros = async () => {
      const condo = document.getElementById('rndCondo').value;
      if (!condo) return;
      const [guardias, garitas] = await Promise.all([
        api.guardiasDelCondominio(condo).catch(() => []),
        api.garitasDelCondominio(condo).catch(() => []),
      ]);
      document.getElementById('rndGuardia').innerHTML =
        '<option value="">— Todos —</option>' +
        guardias.map((g) =>
          `<option value="${escapar(g.id)}">${escapar(g.nombre_completo)}</option>`).join('');
      document.getElementById('rndGarita').innerHTML =
        '<option value="">— Todas —</option>' +
        garitas.map((g) => `<option value="${escapar(g.id)}">${escapar(g.nombre)}</option>`).join('');
    };
    document.getElementById('rndCondo').addEventListener('change', refreshFiltros);
    await refreshFiltros();
    document.getElementById('rndGenerar').addEventListener('click', () =>
      InformeRondas.generar());
  },

  async generar() {
    const boton = document.getElementById('rndGenerar');
    boton.disabled = true; boton.textContent = 'Generando…';
    try {
      const condoId = document.getElementById('rndCondo').value;
      const desdeStr = document.getElementById('rndDesde').value;
      const hastaStr = document.getElementById('rndHasta').value;
      const guardiaId = document.getElementById('rndGuardia').value || null;
      const garitaId = document.getElementById('rndGarita').value || null;
      const horaDesde = document.getElementById('rndHoraDesde').value || null;
      const horaHasta = document.getElementById('rndHoraHasta').value || null;
      if (!condoId || !desdeStr || !hastaStr) {
        throw new Error('Completá instalación y fechas.');
      }
      const { desde, hasta } = rangoAConsulta(desdeStr, hastaStr);
      const condoNombre = estado.instalaciones.find((i) => i.id === condoId)?.nombre
        || 'Instalación';

      let [rondas, marcas] = await Promise.all([
        api.informeDeRondas({ condominioId: condoId, desde, hasta, guardiaId, garitaId }),
        api.detalleDeRondas({ condominioId: condoId, desde, hasta, guardiaId, garitaId }),
      ]);
      const puntos = await api.puntosDeControl({ condominioId: condoId, garitaId });

      // Filtro de horario: dejar solo las rondas que empezaron dentro del
      // rango de hora pedido (y sus marcas).
      if (horaDesde || horaHasta) {
        rondas = rondas.filter((r) => rondaDentroDeHorario(r.inicio, horaDesde, horaHasta));
        const ids = new Set(rondas.map((r) => r.ronda_id));
        marcas = marcas.filter((m) => ids.has(m.ronda_id));
      }

      if (rondas.length === 0) {
        throw new Error('No hay rondas en ese período/horario con esos filtros.');
      }

      const { jsPDF } = window.jspdf;
      await asegurarEscudo();
      const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
      dibujarCabeceraPdf(doc,
        `Informe de rondas — ${condoNombre}`,
        `Del ${fmtFecha(desde)} al ${fmtFecha(hasta)}` +
        ((horaDesde || horaHasta) ? ` · ${horaDesde || '00:00'}–${horaHasta || '23:59'} hrs` : '') +
        (guardiaId ? ` · ${rondas[0].guardia}` : '') +
        (garitaId && puntos[0]?.garita_nombre ? ` · ${puntos[0].garita_nombre}` : ''));

      // Tabla resumen
      doc.autoTable({
        startY: 44,
        head: [['Día', 'Hora', 'Guardia', 'Garita', 'Marcados', 'Duración', 'Completa']],
        body: rondas.map((r) => [
          fmtFecha(r.inicio), fmtHora(r.inicio),
          r.guardia || '—', r.garita || '— cubre todo —',
          `${r.marcados} / ${r.total}`, `${r.minutos} min`,
          r.completa ? '✓' : (r.cerrada_en ? '✗' : 'En curso'),
        ]),
        styles: { font: 'helvetica', fontSize: 8.5, cellPadding: 2.2 },
        headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255 },
      });

      // Un mapa general del período con TODAS las marcas superpuestas
      doc.addPage();
      doc.setFontSize(13); doc.setFont('helvetica', 'bold');
      doc.setTextColor(26, 26, 46);
      doc.text('Mapa general del período', 14, 20);
      doc.setFont('helvetica', 'normal');
      doc.setFontSize(9); doc.setTextColor(...COLOR_GRIS_RGB);
      doc.text('Cada círculo es un sector con su número de orden. ' +
               'Cada punto verde es una marca hecha en el lugar; rojo = marca desde lejos. ' +
               'Solo se muestran las garitas que tuvieron rondas en el período.',
        14, 26, { maxWidth: 180 });
      // El mapa general solo muestra las garitas que efectivamente tuvieron
      // rondas en el período (no todas las de la instalación).
      const garitasConRonda = new Set(rondas.map((r) => r.garita_id).filter(Boolean));
      const puntosGeneral = garitasConRonda.size
        ? puntos.filter((p) => p.garita_id == null || garitasConRonda.has(p.garita_id))
        : puntos;
      const pngGeneral = await capturarMapaComoPng({ puntos: puntosGeneral, marcas });
      if (pngGeneral) {
        doc.addImage(pngGeneral, 'JPEG', 14, 34, 180, 120);
      } else {
        doc.setTextColor(...COLOR_ROJO_RGB);
        doc.text('(No se pudo generar el mapa)', 14, 60);
      }

      // Detalle por ronda
      for (const r of rondas) {
        doc.addPage();
        doc.setTextColor(26, 26, 46);
        doc.setFontSize(12); doc.setFont('helvetica', 'bold');
        doc.text(`${fmtFecha(r.inicio)} · ${fmtHora(r.inicio)}` +
                 (r.cerrada_en ? ` a ${fmtHora(r.cerrada_en)}` : ' · en curso'), 14, 18);
        doc.setFontSize(9.5); doc.setFont('helvetica', 'normal');
        doc.setTextColor(...COLOR_GRIS_RGB);
        doc.text(`Guardia: ${r.guardia}  ·  ${r.garita || '— cubre todo —'}`, 14, 24);

        const suyas = marcas.filter((m) => m.ronda_id === r.ronda_id);
        doc.autoTable({
          startY: 30,
          head: [['Orden', 'Sector', 'Hora', 'A metros']],
          body: suyas.map((m) => [
            m.sector_orden ?? '', m.sector || '', fmtHora(m.marcado_en),
            m.metros_de_lejos == null ? 'sin GPS' : `${Math.round(m.metros_de_lejos)} m`,
          ]),
          styles: { font: 'helvetica', fontSize: 8.5, cellPadding: 2 },
          headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255 },
        });
        const yFin = doc.lastAutoTable.finalY || 40;
        if (suyas.length < r.total) {
          doc.setFontSize(9); doc.setTextColor(...COLOR_NARANJA_RGB);
          doc.setFont('helvetica', 'bold');
          doc.text(`Quedaron ${r.total - suyas.length} sectores sin marcar.`,
            14, yFin + 7);
        }
        if (r.notas) {
          doc.setFont('helvetica', 'normal');
          doc.setTextColor(26, 26, 46);
          doc.setFontSize(9);
          doc.text(`Notas: ${r.notas}`, 14, yFin + 14, { maxWidth: 180 });
        }

        // Mapa por ronda: SOLO los puntos de la garita que le tocó a esta
        // ronda (no las otras garitas). Los puntos que marcó van en verde.
        const ordenesMarcados = new Set(suyas.map((m) => m.sector_orden));
        const puntosDeRonda = puntos
          .filter((p) => (r.garita_id == null
            ? true
            : (p.garita_id === r.garita_id || p.garita_id == null)))
          .map((p) => ({ ...p, _marcado: ordenesMarcados.has(p.orden) }));
        const png = await capturarMapaComoPng({ puntos: puntosDeRonda, marcas: suyas });
        if (png) {
          const leyenda = 'Verde = sector marcado por el guardia · Azul = sin marcar · ' +
            'el punto verde/rojo es la posición GPS de la marca (rojo = marca lejana).';
          const y = Math.max(yFin + 22, 78);
          const espacio = 290 - y - 12;
          doc.setFont('helvetica', 'normal'); doc.setFontSize(8);
          doc.setTextColor(...COLOR_GRIS_RGB);
          if (espacio > 60) {
            doc.text(leyenda, 14, y - 3, { maxWidth: 180 });
            doc.addImage(png, 'JPEG', 14, y, 180, Math.min(120, espacio));
          } else {
            doc.addPage();
            doc.text(leyenda, 14, 16, { maxWidth: 180 });
            doc.addImage(png, 'JPEG', 14, 20, 180, 150);
          }
        }
      }

      dibujarPiePdf(doc);
      doc.save(`rondas-${condoNombre.replace(/\s+/g, '-').toLowerCase()}-${desdeStr}.pdf`);
      avisoEnPanel('Informe listo.', 'ok');
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar el informe.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = 'Generar PDF';
    }
  },
};

// --------------------------------------------------------------------------
// INFORME 2: RESUMEN MENSUAL CONSOLIDADO
// --------------------------------------------------------------------------

const InformeResumenMensual = {
  nombre: 'Resumen mensual consolidado',

  async render() {
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Resumen mensual consolidado</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        PDF con una fila por instalación del mes: turnos, horas, rondas,
        novedades, paquetes y guardias activos. Útil para enviar al directorio
        o al cliente mandante.
      </p>
      <div class="informe-filtros">
        <label>Instalación
          <select id="rmCondo">
            ${instalacionesAccesibles().length > 1
              ? `<option value="">Todas mis instalaciones</option>` : ''}
            ${instalacionesAccesibles().map((c) =>
              `<option value="${c.id}"${c.id === estado.condominioFiltro ? ' selected' : ''}>${escapar(c.nombre)}</option>`).join('')}
          </select>
        </label>
        <label>Desde
          <input type="date" id="rmDesde" value="${primeroDelMes()}">
        </label>
        <label>Hora desde
          <input type="time" id="rmHoraDesde" title="Vacío = desde las 00:00">
        </label>
        <label>Hasta
          <input type="date" id="rmHasta" value="${hoyIso()}">
        </label>
        <label>Hora hasta
          <input type="time" id="rmHoraHasta" title="Vacío = hasta las 23:59">
        </label>
      </div>
      <div class="informe-botones">
        <button class="btn-primario" id="rmGenerar">Generar PDF</button>
      </div>
    `;
    document.getElementById('rmGenerar').addEventListener('click', () =>
      InformeResumenMensual.generar());
  },

  async generar() {
    const boton = document.getElementById('rmGenerar');
    boton.disabled = true; boton.textContent = 'Generando…';
    try {
      const desdeStr = document.getElementById('rmDesde').value;
      const hastaStr = document.getElementById('rmHasta').value;
      if (!desdeStr || !hastaStr) throw new Error('Completá las fechas.');
      const { desde, hasta } = rangoAConsulta(
        desdeStr, hastaStr,
        document.getElementById('rmHoraDesde').value,
        document.getElementById('rmHoraHasta').value);
      const condoId = document.getElementById('rmCondo').value || null;
      const filas = await api.resumenDelPeriodo({ desde, hasta, condominioId: condoId });
      if (filas.length === 0) throw new Error('No hay datos en ese período.');

      const totales = filas.reduce((acc, f) => ({
        turnos_abiertos: acc.turnos_abiertos + (f.turnos_abiertos || 0),
        horas_turno: acc.horas_turno + Number(f.horas_turno || 0),
        rondas: acc.rondas + (f.rondas || 0),
        rondas_completas: acc.rondas_completas + (f.rondas_completas || 0),
        marcas_lejanas: acc.marcas_lejanas + (f.marcas_lejanas || 0),
        novedades: acc.novedades + (f.novedades || 0),
        novedades_criticas: acc.novedades_criticas + (f.novedades_criticas || 0),
        paquetes_recibidos: acc.paquetes_recibidos + (f.paquetes_recibidos || 0),
        paquetes_entregados: acc.paquetes_entregados + (f.paquetes_entregados || 0),
        paquetes_pendientes: acc.paquetes_pendientes + (f.paquetes_pendientes || 0),
        movimientos: acc.movimientos + (f.movimientos || 0),
        guardias_activos: acc.guardias_activos + (f.guardias_activos || 0),
      }), {
        turnos_abiertos: 0, horas_turno: 0, rondas: 0, rondas_completas: 0,
        marcas_lejanas: 0, novedades: 0, novedades_criticas: 0,
        paquetes_recibidos: 0, paquetes_entregados: 0, paquetes_pendientes: 0,
        movimientos: 0, guardias_activos: 0,
      });

      const { jsPDF } = window.jspdf;
      await asegurarEscudo();
      const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
      dibujarCabeceraPdf(doc, 'Resumen consolidado del período',
        `Del ${fmtFechaHora(desde)} al ${fmtFechaHora(hasta)} · ${filas.length} instalaci${filas.length === 1 ? 'ón' : 'ones'}`);

      doc.autoTable({
        startY: 44,
        head: [[
          'Instalación', 'Turnos', 'Horas', 'Rondas', 'Compl.', 'Lejanas',
          'Novedades', 'Críticas', 'Paq. in', 'Paq. out', 'Pend.',
          'Accesos', 'Guardias',
        ]],
        body: filas.map((f) => [
          f.condominio_nombre, f.turnos_abiertos, Number(f.horas_turno).toFixed(0),
          f.rondas, f.rondas_completas, f.marcas_lejanas,
          f.novedades, f.novedades_criticas,
          f.paquetes_recibidos, f.paquetes_entregados, f.paquetes_pendientes,
          f.movimientos, f.guardias_activos,
        ]),
        foot: [[
          'TOTAL', totales.turnos_abiertos, totales.horas_turno.toFixed(0),
          totales.rondas, totales.rondas_completas, totales.marcas_lejanas,
          totales.novedades, totales.novedades_criticas,
          totales.paquetes_recibidos, totales.paquetes_entregados,
          totales.paquetes_pendientes, totales.movimientos,
          totales.guardias_activos,
        ]],
        styles: { font: 'helvetica', fontSize: 9, cellPadding: 2.5 },
        headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255 },
        footStyles: { fillColor: [240, 242, 245], textColor: COLOR_GRAFITO_RGB, fontStyle: 'bold' },
      });

      dibujarPiePdf(doc);
      doc.save(`resumen-${desdeStr}-${hastaStr}.pdf`);
      avisoEnPanel('Resumen listo.', 'ok');
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar el resumen.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = 'Generar PDF';
    }
  },
};

// --------------------------------------------------------------------------
// INFORME 3: MAPA DE RECORRIDO GPS DEL TURNO
// --------------------------------------------------------------------------

/** Frase en español para un evento que anotó la app del guardia. */
function textoEventoRastreo(e, inicioTurno) {
  const d = e.detalle || {};
  const si = (v) => (v === true ? 'sí' : v === false ? 'NO' : '?');
  switch (e.tipo) {
    case 'inicio_rastreo': {
      const tarde = inicioTurno &&
        (new Date(e.cuando) - new Date(inicioTurno)) > 5 * 60 * 1000;
      return `${tarde ? 'La app se volvió a abrir (se había cerrado). ' : 'La app arrancó el rastreo. '}` +
        `Batería sin restricciones: ${si(d.bateria_sin_restricciones)}; ` +
        `ubicación "siempre": ${si(d.ubicacion_siempre)}; ` +
        `notificaciones: ${si(d.notificaciones)}; GPS encendido: ${si(d.gps_encendido)}`;
    }
    case 'segundo_plano': return 'El guardia dejó la app en segundo plano';
    case 'primer_plano': return 'El guardia volvió a la app';
    case 'fix_descartado_precision':
      return `${d.cantidad} posiciones descartadas por mala precisión (peor: ${d.peor_precision_m} m)`;
    case 'fix_descartado_viejo': return `${d.cantidad} posiciones descartadas por antiguas`;
    case 'stream_reabierto': return `La app reinició el GPS tras ${d.silencio_min} min sin señal`;
    case 'sin_posicion': return `El GPS no entregó posición (${d.silencio_min} min)`;
    case 'sin_red': return 'El teléfono se quedó sin internet';
    case 'red_recuperada': return `Volvió el internet (${d.en_espera ?? 0} posiciones en espera)`;
    case 'ubicacion_apagada': return 'La ubicación (GPS) del teléfono se apagó';
    case 'ubicacion_encendida': return 'La ubicación (GPS) del teléfono se encendió';
    default: return e.tipo;
  }
}

/** Huecos de más de 10 min entre posiciones GPS, con lo que anotó la app. */
function huecosDelRecorrido(puntos, eventos, inicioTurno) {
  const gps = puntos.filter((p) => p.tipo === 'ping' || p.tipo === 'apertura');
  const MARGEN = 2 * 60 * 1000;
  const huecos = [];
  for (let i = 1; i < gps.length; i++) {
    const a = new Date(gps[i - 1].cuando);
    const b = new Date(gps[i].cuando);
    const min = Math.round((b - a) / 60000);
    if (min <= 10) continue;
    const dentro = eventos.filter((e) => {
      const t = new Date(e.cuando);
      return t >= a - MARGEN && t <= +b + MARGEN;
    });
    huecos.push({
      desde: a, hasta: b, min,
      causa: dentro.length
        ? dentro.map((e) => `${fmtHora(e.cuando)} ${textoEventoRastreo(e, inicioTurno)}`).join('\n')
        : 'Sin registro de la app en ese lapso (posible cierre de la app por Android o teléfono apagado)',
    });
  }
  return huecos.sort((x, y) => y.min - x.min).slice(0, 15)
    .sort((x, y) => x.desde - y.desde);
}

// --------------------------------------------------------------------------
// VERSIÓN DE LA APP POR GUARDIA (solo en pantalla)
// --------------------------------------------------------------------------

const InformeVersionesApp = {
  nombre: 'Versión de la app por guardia',

  async render() {
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Versión de la app por guardia</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        La última versión que informó cada teléfono al abrir la app. El número
        es el mismo de "APK #N" en GitHub. Verde = la más nueva.
      </p>
      <div id="vaTabla"><em>Cargando…</em></div>`;
    const div = document.getElementById('vaTabla');
    try {
      const filas = await api.versionesDeApp();
      if (!filas.length) { div.innerHTML = '<em>No hay guardias con turnos en los últimos 60 días.</em>'; return; }
      const nums = filas.map((f) => parseInt(f.apk, 10)).filter((n) => !isNaN(n));
      const maxima = nums.length ? Math.max(...nums) : null;
      div.innerHTML = `<table class="tabla" style="width:100%;font-size:12.5px">
        <thead><tr><th>Guardia</th><th>Versión</th><th>Teléfono</th><th>Android</th><th>Última vez que abrió la app</th></tr></thead>
        <tbody>${filas.map((f) => {
          const n = parseInt(f.apk, 10);
          const al_dia = maxima !== null && n === maxima;
          const rotulo = f.apk ? `APK #${escapar(f.apk)}` : 'Sin informar (versión antigua)';
          return `<tr>
            <td>${escapar(f.guardia_nombre)}</td>
            <td><span class="chip ${al_dia ? 'chip-estado-resuelto' : ''}">${rotulo}</span></td>
            <td>${escapar(f.modelo || '—')}</td>
            <td>${escapar(f.sistema || '—')}</td>
            <td>${f.visto_en ? fmtFechaHora(f.visto_en) : '—'}</td>
          </tr>`;
        }).join('')}</tbody></table>`;
    } catch (e) {
      console.error(e);
      div.innerHTML = '<em>No se pudo cargar. ¿Está aplicada la migración 51?</em>';
    }
  },
};

const InformeRecorridoTurno = {
  nombre: 'Mapa de recorrido del turno',

  async render() {
    const condos = instalacionesAccesibles();
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Mapa de recorrido GPS del turno</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        Elegí un turno del período y te armo un PDF con el rastro completo del
        guardia (pings cada 3 min + marcas de ronda + accesos) sobre el mapa
        satelital. Permite ver si recorrió todos los sectores o si se quedó
        solo en garita.
      </p>
      <div class="informe-filtros">
        <label>Instalación
          <select id="rtCondo">
            ${condos.map((c) => `<option value="${c.id}">${c.nombre}</option>`).join('')}
          </select>
        </label>
        <label>Desde
          <input type="date" id="rtDesde" value="${haceDiasIso(7)}">
        </label>
        <label>Hora desde
          <input type="time" id="rtHoraDesde" title="Vacío = desde las 00:00">
        </label>
        <label>Hasta
          <input type="date" id="rtHasta" value="${hoyIso()}">
        </label>
        <label>Hora hasta
          <input type="time" id="rtHoraHasta" title="Vacío = hasta las 23:59">
        </label>
      </div>
      <button class="btn-primario" id="rtListar">Buscar turnos</button>
      <div class="informe-vista-previa oculto" id="rtListaTurnos" style="margin-top:12px"></div>
    `;
    document.getElementById('rtListar').addEventListener('click', () =>
      InformeRecorridoTurno.listar());
  },

  async listar() {
    const boton = document.getElementById('rtListar');
    boton.disabled = true; boton.textContent = 'Buscando…';
    try {
      const condoId = document.getElementById('rtCondo').value;
      const desdeStr = document.getElementById('rtDesde').value;
      const hastaStr = document.getElementById('rtHasta').value;
      const { desde, hasta } = rangoAConsulta(
        desdeStr, hastaStr,
        document.getElementById('rtHoraDesde').value,
        document.getElementById('rtHoraHasta').value);
      const turnos = await api.turnosDelCondominio({
        condominioId: condoId, desde, hasta,
      });
      const div = document.getElementById('rtListaTurnos');
      div.classList.remove('oculto');
      if (turnos.length === 0) {
        div.innerHTML = '<em>No hay turnos en ese período.</em>';
        return;
      }
      div.innerHTML = `<table class="tabla" style="width:100%;font-size:12.5px">
        <thead><tr><th>Inicio</th><th>Término</th><th>Guardia</th><th>Garita</th><th>Duración</th><th>Marcas</th><th>Accesos</th><th></th></tr></thead>
        <tbody>
          ${turnos.map((t) => `
            <tr>
              <td>${fmtFechaHora(t.inicio)}</td>
              <td>${t.cerrado_en ? fmtFechaHora(t.cerrado_en) : 'En curso'}</td>
              <td>${escapar(t.guardia_nombre)}</td>
              <td>${escapar(t.garita)}</td>
              <td>${escapar(t.minutos)} min${t.cierre_automatico ? `<br><span class="chip chip-senal-frio" title="El guardia no apretó Terminar turno">${escapar(rotuloCierreAutomatico(t.cierre_automatico))}</span>` : ''}</td>
              <td>${escapar(t.marcas_ronda)}</td>
              <td>${escapar(t.movimientos_acceso)}</td>
              <td><button class="btn-primario" data-turno="${escapar(t.id)}">PDF</button></td>
            </tr>`).join('')}
        </tbody>
      </table>`;
      div.querySelectorAll('button[data-turno]').forEach((b) => {
        b.addEventListener('click', () =>
          InformeRecorridoTurno.generar(b.dataset.turno));
      });
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo buscar.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = 'Buscar turnos';
    }
  },

  async generar(turnoId) {
    try {
      const puntos = await api.recorridoGpsTurno(turnoId);
      const eventosApp = await api.eventosRastreoTurno(turnoId);
      if (puntos.length === 0) {
        avisoEnPanel('Ese turno no tiene puntos GPS registrados.', 'err');
        return;
      }
      const rastro = puntos.filter((p) => p.lat && p.lng).map((p) => [p.lat, p.lng]);
      const pins = puntos.filter((p) => p.tipo !== 'ping').map((p) => ({
        lat: p.lat, lng: p.lng,
        etiqueta: p.tipo === 'marca_ronda' || p.tipo === 'apertura' ? fmtHora(p.cuando) : null,
        color: p.tipo === 'apertura' ? '#F59E0B' :
               p.tipo === 'marca_ronda' ? '#0D2B5E' : '#27AE60',
      }));
      const png = await capturarMapaComoPng({ puntos: [], rastro, pins });

      const { jsPDF } = window.jspdf;
      await asegurarEscudo();
      const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
      const t0 = puntos[0];
      const tN = puntos[puntos.length - 1];
      const eventos = puntos.filter((p) => p.tipo !== 'ping');
      dibujarCabeceraPdf(doc, 'Recorrido GPS del turno',
        `${fmtFechaHora(t0.cuando)} a ${fmtFechaHora(tN.cuando)} · ${puntos.length} puntos GPS · ${eventos.length} rondas/accesos (con su hora en el mapa)`);
      if (png) {
        doc.addImage(png, 'JPEG', 14, 44, 180, 170);
      } else {
        doc.setTextColor(...COLOR_ROJO_RGB);
        doc.text('(No se pudo generar el mapa)', 14, 60);
      }
      doc.autoTable({
        startY: 220,
        head: [['Hora', 'Tipo', 'Qué pasó']],
        body: (eventos.length ? eventos : puntos.slice(0, 40)).map((p) => [
          fmtHora(p.cuando),
          p.tipo === 'apertura' ? 'Apertura' :
          p.tipo === 'marca_ronda' ? 'Ronda' :
          p.tipo === 'acceso' ? 'Acceso' : 'GPS',
          p.descripcion,
        ]),
        styles: { font: 'helvetica', fontSize: 8, cellPadding: 1.8 },
        headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255 },
      });
      const huecos = huecosDelRecorrido(puntos, eventosApp, t0.cuando);
      if (huecos.length) {
        doc.autoTable({
          startY: doc.lastAutoTable.finalY + 8,
          head: [['Sin señal GPS desde', 'hasta', 'Min', 'Qué anotó la app del guardia']],
          body: huecos.map((h) => [fmtHora(h.desde), fmtHora(h.hasta), h.min, h.causa]),
          styles: { font: 'helvetica', fontSize: 8, cellPadding: 1.8 },
          headStyles: { fillColor: COLOR_ROJO_RGB, textColor: 255 },
          columnStyles: { 3: { cellWidth: 95 } },
        });
      }
      dibujarPiePdf(doc);
      doc.save(`recorrido-${turnoId.slice(0, 8)}.pdf`);
      avisoEnPanel('PDF listo.', 'ok');
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar.', 'err');
    }
  },
};

// --------------------------------------------------------------------------
// INFORME 4: NOVEDADES CON FOTOS
// --------------------------------------------------------------------------

const InformeNovedades = {
  nombre: 'Novedades con fotos',

  async render() {
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Novedades con fotos</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        Listado filtrable de incidentes del período con fotos y descripciones.
      </p>
      <div class="informe-filtros">
        <label>Estado
          <select id="nvEstado">
            <option value="">Todas</option>
            <option value="abierto" selected>Abiertas</option>
            <option value="resuelto">Resueltas</option>
          </select>
        </label>
      </div>
      <div class="informe-botones">
        <button class="btn-primario" id="nvGenerar">Generar PDF</button>
      </div>
    `;
    document.getElementById('nvGenerar').addEventListener('click', () =>
      InformeNovedades.generar());
  },

  async generar() {
    const boton = document.getElementById('nvGenerar');
    boton.disabled = true; boton.textContent = 'Generando…';
    try {
      const estadoFiltro = document.getElementById('nvEstado').value || null;
      const condoId = estado.condominioFiltro || null;
      const novedades = await api.novedades({
        estado: estadoFiltro, condominioId: condoId,
      });
      if (novedades.length === 0) throw new Error('No hay novedades con esos filtros.');

      const { jsPDF } = window.jspdf;
      await asegurarEscudo();
      const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
      dibujarCabeceraPdf(doc, 'Novedades',
        `${nombreCondominioActual()} · ${novedades.length} ${novedades.length === 1 ? 'novedad' : 'novedades'}` +
        (estadoFiltro ? ` · ${estadoFiltro}` : ''));

      let y = 44;
      const maxY = 280;
      for (const n of novedades) {
        if (y > maxY - 40) { doc.addPage(); y = 20; }
        doc.setFillColor(248, 249, 250);
        doc.rect(14, y, 182, 7, 'F');
        doc.setTextColor(26, 26, 46);
        doc.setFontSize(10); doc.setFont('helvetica', 'bold');
        doc.text(n.titulo || '(sin título)', 16, y + 5);
        doc.setFontSize(8); doc.setFont('helvetica', 'normal');
        doc.setTextColor(...COLOR_GRIS_RGB);
        doc.text(`${n.tipo || ''} · ${n.gravedad || ''} · ${n.estado || ''}`,
          196, y + 5, { align: 'right' });
        y += 10;
        doc.setTextColor(26, 26, 46);
        doc.setFontSize(9);
        doc.text(`${fmtFechaHora(n.ocurrido_en)}  ·  ${n.condominio_nombre || ''}  ·  ${n.reportado_por_nombre || 'Guardia'}`,
          16, y);
        y += 5;
        if (n.descripcion) {
          const lineas = doc.splitTextToSize(n.descripcion, 180);
          doc.setFontSize(9);
          doc.text(lineas, 16, y);
          y += lineas.length * 4.5 + 2;
        }

        // Fotos: la columna i.fotos viene como jsonb (array de paths).
        // El bucket se llama 'paquetes' por historia — ahí van todas las
        // fotos del guardia (paquetes y novedades juntos).
        const fotos = Array.isArray(n.fotos) ? n.fotos : [];
        for (const path of fotos.slice(0, 2)) {
          try {
            const url = await api.urlFoto('paquetes', path);
            if (!url) continue;
            const img = await cargarImagen(url);
            if (!img) continue;
            if (y + 50 > maxY) { doc.addPage(); y = 20; }
            doc.addImage(img, 'JPEG', 16, y, 70, 50);
            y += 54;
          } catch { /* saltamos la foto si falla */ }
        }
        y += 4;
        doc.setDrawColor(230, 232, 236);
        doc.line(14, y, 196, y);
        y += 6;
      }
      dibujarPiePdf(doc);
      doc.save(`novedades-${hoyIso()}.pdf`);
      avisoEnPanel('Informe listo.', 'ok');
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = 'Generar PDF';
    }
  },
};

async function cargarImagen(url) {
  return new Promise((resolve) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => resolve(img);
    img.onerror = () => resolve(null);
    img.src = url;
  });
}

// --------------------------------------------------------------------------
// INFORME 5: MOVIMIENTOS DE ACCESO
// --------------------------------------------------------------------------

const InformeMovimientos = {
  nombre: 'Movimientos de acceso',

  async render() {
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Movimientos de acceso del período</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        Entradas y salidas de personas y vehículos registradas por los guardias.
      </p>
      <div class="informe-filtros">
        <label>Instalación
          <select id="mvCondo">
            ${instalacionesAccesibles().length > 1
              ? `<option value="">Todas mis instalaciones</option>` : ''}
            ${instalacionesAccesibles().map((c) =>
              `<option value="${c.id}"${c.id === estado.condominioFiltro ? ' selected' : ''}>${escapar(c.nombre)}</option>`).join('')}
          </select>
        </label>
        <label>Desde
          <input type="date" id="mvDesde" value="${haceDiasIso(7)}">
        </label>
        <label>Hora desde
          <input type="time" id="mvHoraDesde" title="Vacío = desde las 00:00">
        </label>
        <label>Hasta
          <input type="date" id="mvHasta" value="${hoyIso()}">
        </label>
        <label>Hora hasta
          <input type="time" id="mvHoraHasta" title="Vacío = hasta las 23:59">
        </label>
      </div>
      <div class="informe-botones">
        <button class="btn-primario" id="mvGenerar">Generar PDF</button>
      </div>
    `;
    document.getElementById('mvGenerar').addEventListener('click', () =>
      InformeMovimientos.generar());
  },

  async generar() {
    const boton = document.getElementById('mvGenerar');
    boton.disabled = true; boton.textContent = 'Generando…';
    try {
      const desdeStr = document.getElementById('mvDesde').value;
      const hastaStr = document.getElementById('mvHasta').value;
      const { desde, hasta } = rangoAConsulta(
        desdeStr, hastaStr,
        document.getElementById('mvHoraDesde').value,
        document.getElementById('mvHoraHasta').value);
      const condoSel = document.getElementById('mvCondo');
      const condoId = condoSel.value || null;
      const condoNombre = condoId
        ? condoSel.options[condoSel.selectedIndex].text : 'Todas mis instalaciones';
      const filas = await api.ingresos({
        desde, hasta, condominioId: condoId,
      });
      if (filas.length === 0) throw new Error('No hay movimientos en ese período.');

      const { jsPDF } = window.jspdf;
      await asegurarEscudo();
      const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
      dibujarCabeceraPdf(doc, 'Movimientos de acceso',
        `${condoNombre} · Del ${fmtFechaHora(desde)} al ${fmtFechaHora(hasta)} · ${filas.length} registros`);
      doc.autoTable({
        startY: 44,
        head: [['Fecha y hora', 'Instalación', 'Persona', 'Tipo', 'Sentido', 'Unidad', 'Autorizó', 'Guardia']],
        body: filas.map((f) => [
          fmtFechaHora(f.ocurrido_en), f.condominio_nombre || '',
          f.nombre || '', f.tipo_acceso || '', f.sentido || '',
          f.unidad || '', f.autorizado_por || '', f.guardia_nombre || '',
        ]),
        styles: { font: 'helvetica', fontSize: 8, cellPadding: 1.8 },
        headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255 },
      });
      dibujarPiePdf(doc);
      doc.save(`movimientos-${desdeStr}-${hastaStr}.pdf`);
      avisoEnPanel('Informe listo.', 'ok');
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = 'Generar PDF';
    }
  },
};

// --------------------------------------------------------------------------
// INFORME 6: PAQUETES ATRASADOS
// --------------------------------------------------------------------------

const InformePaquetesAtrasados = {
  nombre: 'Paquetes atrasados',

  async render() {
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Paquetes atrasados en portería</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        Paquetes recibidos hace más de N días que no fueron retirados.
        Útil para presionar al residente o devolver al remitente.
      </p>
      <div class="informe-filtros">
        <label>Instalación
          <select id="paCondo">
            ${instalacionesAccesibles().length > 1
              ? `<option value="">Todas mis instalaciones</option>` : ''}
            ${instalacionesAccesibles().map((c) =>
              `<option value="${c.id}"${c.id === estado.condominioFiltro ? ' selected' : ''}>${escapar(c.nombre)}</option>`).join('')}
          </select>
        </label>
        <label>Más de
          <input type="number" id="paDias" value="7" min="1" max="60"> días
        </label>
        <label>Recibidos desde
          <input type="date" id="paDesde">
        </label>
        <label>Hora
          <input type="time" id="paHoraDesde" title="Vacío = desde las 00:00">
        </label>
        <label>Recibidos hasta
          <input type="date" id="paHasta">
        </label>
        <label>Hora
          <input type="time" id="paHoraHasta" title="Vacío = hasta las 23:59">
        </label>
      </div>
      <p style="color:var(--texto-suave);font-size:12px;margin:0 0 10px">
        Las fechas son opcionales: filtran por el día y la hora en que llegó el
        paquete a portería.
      </p>
      <div class="informe-botones">
        <button class="btn-primario" id="paGenerar">Generar PDF</button>
      </div>
    `;
    document.getElementById('paGenerar').addEventListener('click', () =>
      InformePaquetesAtrasados.generar());
  },

  async generar() {
    const boton = document.getElementById('paGenerar');
    boton.disabled = true; boton.textContent = 'Generando…';
    try {
      const dias = parseInt(document.getElementById('paDias').value) || 7;
      const condoSel = document.getElementById('paCondo');
      const condoId = condoSel.value || null;
      const condoNombre = condoId
        ? condoSel.options[condoSel.selectedIndex].text : 'Todas mis instalaciones';
      const todas = await api.paquetesAtrasados({
        diasUmbral: dias, condominioId: condoId,
      });
      // Rango opcional por fecha y hora de recepción (en el navegador).
      const fd = document.getElementById('paDesde').value;
      const fh = document.getElementById('paHasta').value;
      if ((document.getElementById('paHoraDesde').value && !fd) ||
          (document.getElementById('paHoraHasta').value && !fh)) {
        throw new Error('Si pones una hora, elige también la fecha correspondiente.');
      }
      const desdeR = fd ? new Date(`${fd}T${document.getElementById('paHoraDesde').value || '00:00'}:00`) : null;
      const hastaR = fh ? new Date(`${fh}T${document.getElementById('paHoraHasta').value || '23:59'}:59`) : null;
      if (desdeR && hastaR && desdeR > hastaR) {
        throw new Error('La fecha "desde" es posterior a la fecha "hasta".');
      }
      const filas = todas.filter((f) => {
        const t = new Date(f.recibido_en);
        return (!desdeR || t >= desdeR) && (!hastaR || t <= hastaR);
      });
      if (filas.length === 0) {
        throw new Error(`No hay paquetes atrasados más de ${dias} días con esos filtros.`);
      }
      const rangoTxt = (desdeR || hastaR)
        ? ` · Recibidos ${desdeR ? 'desde ' + fmtFechaHora(desdeR.toISOString()) : ''}${hastaR ? ' hasta ' + fmtFechaHora(hastaR.toISOString()) : ''}`
        : '';
      const { jsPDF } = window.jspdf;
      await asegurarEscudo();
      const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
      dibujarCabeceraPdf(doc, 'Paquetes atrasados',
        `${condoNombre} · Sin retirar hace más de ${dias} días${rangoTxt} · ${filas.length} paquetes`);
      doc.autoTable({
        startY: 44,
        head: [['Recibido (fecha y hora)', 'Días', 'Instalación', 'Destinatario', 'Unidad', 'Courier', 'Seguimiento']],
        body: filas.map((f) => [
          fmtFechaHora(f.recibido_en), f.dias_en_porteria,
          f.condominio_nombre || '', f.destinatario || '',
          f.unidad || '', f.empresa_courier || '', f.numero_seguimiento || '',
        ]),
        styles: { font: 'helvetica', fontSize: 9, cellPadding: 2 },
        headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255 },
      });
      dibujarPiePdf(doc);
      doc.save(`paquetes-atrasados-${hoyIso()}.pdf`);
      avisoEnPanel('Informe listo.', 'ok');
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = 'Generar PDF';
    }
  },
};

// --------------------------------------------------------------------------
// INFORME 7: COMPARATIVA ENTRE INSTALACIONES
// --------------------------------------------------------------------------

const InformeComparativa = {
  nombre: 'Comparativa entre instalaciones',

  async render() {
    const cont = document.getElementById('informePanelContenido');
    cont.innerHTML = `
      <h2 style="margin-top:0">Comparativa entre instalaciones</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        Para el período elegido, ordena las instalaciones por ranking (más
        rondas, más novedades, peor completitud) y señala las que necesitan
        atención.
      </p>
      <div class="informe-filtros">
        <label>Desde
          <input type="date" id="cmpDesde" value="${primeroDelMes()}">
        </label>
        <label>Hasta
          <input type="date" id="cmpHasta" value="${hoyIso()}">
        </label>
      </div>
      <div class="informe-botones">
        <button class="btn-primario" id="cmpGenerar">Generar PDF</button>
      </div>
    `;
    document.getElementById('cmpGenerar').addEventListener('click', () =>
      InformeComparativa.generar());
  },

  async generar() {
    const boton = document.getElementById('cmpGenerar');
    boton.disabled = true; boton.textContent = 'Generando…';
    try {
      const desdeStr = document.getElementById('cmpDesde').value;
      const hastaStr = document.getElementById('cmpHasta').value;
      const { desde, hasta } = rangoAConsulta(desdeStr, hastaStr);
      const filas = await api.resumenDelPeriodo({ desde, hasta });
      if (filas.length === 0) throw new Error('No hay datos en ese período.');

      // Score simple: rondas * 2 - marcas_lejanas - novedades_criticas * 3
      const rankeados = filas.map((f) => ({
        ...f,
        score: (f.rondas * 2) - (f.marcas_lejanas || 0) -
               (f.novedades_criticas || 0) * 3,
        completitud: f.rondas > 0 ? Math.round((f.rondas_completas / f.rondas) * 100) : 0,
      })).sort((a, b) => b.score - a.score);

      const { jsPDF } = window.jspdf;
      await asegurarEscudo();
      const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
      dibujarCabeceraPdf(doc, 'Comparativa entre instalaciones',
        `Del ${fmtFecha(desde)} al ${fmtFecha(hasta)} · ordenadas por índice de actividad`);

      doc.autoTable({
        startY: 44,
        head: [['#', 'Instalación', 'Rondas', 'Compl. %', 'Marcas lejanas',
                'Novedades', 'Críticas', 'Horas turno', 'Alerta']],
        body: rankeados.map((f, i) => [
          i + 1, f.condominio_nombre, f.rondas, `${f.completitud}%`,
          f.marcas_lejanas, f.novedades, f.novedades_criticas,
          Number(f.horas_turno).toFixed(0),
          f.novedades_criticas > 0 ? '⚠ crítica' :
          f.completitud < 70 ? '⚠ rondas incompletas' :
          f.marcas_lejanas > 10 ? '⚠ marcas lejanas' : '✓',
        ]),
        styles: { font: 'helvetica', fontSize: 9, cellPadding: 2 },
        headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255 },
        didParseCell: (data) => {
          if (data.section === 'body' && data.column.index === 8) {
            const texto = String(data.cell.raw || '');
            if (texto.startsWith('⚠')) {
              data.cell.styles.textColor = COLOR_ROJO_RGB;
              data.cell.styles.fontStyle = 'bold';
            } else if (texto === '✓') {
              data.cell.styles.textColor = COLOR_VERDE_RGB;
            }
          }
        },
      });

      // Mini texto final de recomendación
      const peor = rankeados[rankeados.length - 1];
      const mejor = rankeados[0];
      const yFin = doc.lastAutoTable.finalY || 100;
      doc.setFontSize(10); doc.setFont('helvetica', 'bold');
      doc.setTextColor(26, 26, 46);
      doc.text('Observaciones', 14, yFin + 10);
      doc.setFont('helvetica', 'normal'); doc.setFontSize(9);
      doc.setTextColor(...COLOR_GRIS_RGB);
      const lineas = [
        `Mejor desempeño: ${mejor.condominio_nombre} con ${mejor.rondas} rondas y ${mejor.completitud}% de completitud.`,
        `Necesita atención: ${peor.condominio_nombre} con ${peor.rondas} rondas, ${peor.completitud}% completas y ${peor.novedades_criticas} novedades críticas.`,
      ];
      doc.text(lineas, 14, yFin + 16);

      dibujarPiePdf(doc);
      doc.save(`comparativa-${desdeStr}-${hastaStr}.pdf`);
      avisoEnPanel('Informe listo.', 'ok');
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = 'Generar PDF';
    }
  },
};

// --------------------------------------------------------------------------
// INFORME 8: ENCOMIENDAS (RECIBIDAS, ENTREGADAS Y PENDIENTES) — PDF y EXCEL
// --------------------------------------------------------------------------
// Recibidas y entregadas: las del período elegido. Pendientes: las que siguen
// en portería HOY, sin importar cuándo llegaron. Arriba de todo, un resumen
// por instalación. Datos: api.informeEncomiendas (migración 49).
// --------------------------------------------------------------------------

// Hoy según el reloj del computador (no UTC: a las 22:00 en Chile en UTC ya es mañana).
function hoyLocalIso() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

// Fecha y hora en formato 24 h ("05-12-2026 14:30"): más corto que "p. m."
// y cabe en una sola línea de la tabla.
function fmtFH24(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  const dos = (n) => String(n).padStart(2, '0');
  return `${dos(d.getDate())}-${dos(d.getMonth() + 1)}-${d.getFullYear()} ${dos(d.getHours())}:${dos(d.getMinutes())}`;
}

const InformeEncomiendas = {
  nombre: 'Informe de encomiendas',

  async render() {
    const cont = document.getElementById('informePanelContenido');
    const opciones = instalacionesAccesibles().map((i) =>
      `<option value="${escapar(i.id)}" ${i.id === estado.condominioFiltro ? 'selected' : ''}>${escapar(i.nombre)}</option>`
    ).join('');
    cont.innerHTML = `
      <h2 style="margin-top:0">Informe de encomiendas</h2>
      <p style="color:var(--texto-suave);font-size:13px;margin-top:0">
        Encomiendas <strong>recibidas</strong> y <strong>entregadas</strong> en el
        período, y las <strong>pendientes</strong> de retiro al día de hoy.
        Empieza con un resumen por instalación.
      </p>
      <div class="informe-filtros">
        <label>Instalación
          <select id="encInstalacion">
            <option value="" ${!estado.condominioFiltro ? 'selected' : ''}>Todas mis instalaciones</option>
            ${opciones}
          </select>
        </label>
        <label>Desde (fecha y hora)
          <input type="datetime-local" id="encDesde" value="${primeroDelMes()}T00:00">
        </label>
        <label>Hasta (fecha y hora)
          <input type="datetime-local" id="encHasta" value="${hoyLocalIso()}T23:59">
        </label>
      </div>
      <div style="display:flex;gap:18px;flex-wrap:wrap;align-items:center;margin-bottom:14px;font-size:13.5px">
        <span style="color:var(--texto-suave);font-size:12px">Incluir:</span>
        <label style="display:flex;gap:6px;align-items:center"><input type="checkbox" id="encRecibidas" checked> Recibidas</label>
        <label style="display:flex;gap:6px;align-items:center"><input type="checkbox" id="encEntregadas" checked> Entregadas</label>
        <label style="display:flex;gap:6px;align-items:center"><input type="checkbox" id="encPendientes" checked> Pendientes de retiro</label>
      </div>
      <div style="display:flex;gap:18px;flex-wrap:wrap;align-items:center;margin-bottom:14px;font-size:13.5px">
        <label style="display:flex;gap:6px;align-items:center"><input type="checkbox" id="encConFotos" checked>
          PDF con la foto de cada encomienda y la firma de quien la retiró</label>
        <span style="color:var(--texto-suave);font-size:12px">(tarda más: baja las imágenes; 2 encomiendas por hoja)</span>
      </div>
      <div class="informe-botones">
        <button class="btn-primario" id="encPdf">📄 Descargar PDF</button>
        <button class="btn-primario" id="encExcel">📊 Descargar Excel</button>
      </div>
    `;
    document.getElementById('encPdf').addEventListener('click', () =>
      InformeEncomiendas.generar('pdf'));
    document.getElementById('encExcel').addEventListener('click', () =>
      InformeEncomiendas.generar('excel'));
  },

  /** Lee los filtros, trae los datos y los separa en las tres listas. */
  async armarDatos() {
    const desdeStr = document.getElementById('encDesde').value;
    const hastaStr = document.getElementById('encHasta').value;
    if (!desdeStr || !hastaStr) throw new Error('Elegí la fecha y hora de inicio y de término.');
    if (desdeStr > hastaStr) throw new Error('"Desde" es posterior a "Hasta".');
    const condominioId = document.getElementById('encInstalacion').value || null;
    const secciones = {
      recibidas: document.getElementById('encRecibidas').checked,
      entregadas: document.getElementById('encEntregadas').checked,
      pendientes: document.getElementById('encPendientes').checked,
    };
    if (!secciones.recibidas && !secciones.entregadas && !secciones.pendientes) {
      throw new Error('Marcá al menos una: recibidas, entregadas o pendientes.');
    }

    // datetime-local viene en hora local ("2026-12-05T08:00"): se pasa a UTC.
    // "Hasta" incluye el minuto completo (08:00 cubre hasta las 08:00:59).
    const desde = new Date(desdeStr).toISOString();
    const hasta = new Date(new Date(hastaStr).getTime() + 59999).toISOString();
    const { filas, posibleIncompleto } = await api.informeEncomiendas({
      condominioId, desde, hasta,
    });
    const tDesde = new Date(desde).getTime();
    const tHasta = new Date(hasta).getTime();
    const enRango = (iso) => {
      if (!iso) return false;
      const t = new Date(iso).getTime();
      return t >= tDesde && t <= tHasta;
    };
    const porFecha = (campo, asc = true) => (a, b) =>
      (asc ? 1 : -1) * (new Date(a[campo]) - new Date(b[campo]));

    const recibidas = filas.filter((f) => enRango(f.recibido_en))
      .sort(porFecha('recibido_en'));
    const entregadas = filas.filter((f) => f.estado === 'entregado' && enRango(f.entregado_en))
      .sort(porFecha('entregado_en'));
    const pendientes = filas.filter((f) => f.estado === 'en_porteria')
      .sort(porFecha('recibido_en'));

    // Resumen por instalación (solo las que tienen algo que contar).
    const porInst = new Map();
    const fila = (nombre) => {
      if (!porInst.has(nombre)) {
        porInst.set(nombre, { instalacion: nombre, recibidas: 0, entregadas: 0, pendientes: 0, atrasadas: 0 });
      }
      return porInst.get(nombre);
    };
    recibidas.forEach((f) => { fila(f.condominio_nombre).recibidas++; });
    entregadas.forEach((f) => { fila(f.condominio_nombre).entregadas++; });
    pendientes.forEach((f) => {
      const r = fila(f.condominio_nombre);
      r.pendientes++;
      if ((f.dias_en_porteria || 0) > 7) r.atrasadas++;
    });
    const resumen = [...porInst.values()]
      .sort((a, b) => a.instalacion.localeCompare(b.instalacion, 'es'));
    const total = resumen.reduce((t, r) => ({
      instalacion: 'TOTAL',
      recibidas: t.recibidas + r.recibidas,
      entregadas: t.entregadas + r.entregadas,
      pendientes: t.pendientes + r.pendientes,
      atrasadas: t.atrasadas + r.atrasadas,
    }), { instalacion: 'TOTAL', recibidas: 0, entregadas: 0, pendientes: 0, atrasadas: 0 });

    const nombreInst = condominioId
      ? (estado.instalaciones.find((i) => i.id === condominioId)?.nombre || 'Instalación')
      : 'Todas mis instalaciones';

    return {
      desdeStr, hastaStr, desde, hasta, nombreInst, secciones,
      recibidas, entregadas, pendientes, resumen, total, posibleIncompleto,
      conFotos: document.getElementById('encConFotos').checked,
    };
  },

  async generar(formato) {
    const boton = document.getElementById(formato === 'pdf' ? 'encPdf' : 'encExcel');
    const textoOriginal = boton.textContent;
    boton.disabled = true; boton.textContent = 'Generando…';
    try {
      const d = await InformeEncomiendas.armarDatos();
      const hay = (d.secciones.recibidas && d.recibidas.length) ||
                  (d.secciones.entregadas && d.entregadas.length) ||
                  (d.secciones.pendientes && d.pendientes.length);
      if (!hay) throw new Error('No hay encomiendas para esos filtros.');

      const stamp = (x) => x.replace('T', '_').replace(':', 'h');
      const archivo = `encomiendas-${nombreArchivoSeguro(d.nombreInst)}-${stamp(d.desdeStr)}-al-${stamp(d.hastaStr)}`;
      if (formato === 'pdf' && d.conFotos) {
        await InformeEncomiendas.pdfConFotos(d, `${archivo}.pdf`, (hechas, total) => {
          boton.textContent = `Bajando fotos y firmas ${hechas}/${total}…`;
        });
        boton.textContent = 'Armando el PDF…';
      } else if (formato === 'pdf') {
        await InformeEncomiendas.pdf(d, `${archivo}.pdf`);
      } else {
        await InformeEncomiendas.excel(d, `${archivo}.xlsx`);
      }
      if (d.posibleIncompleto) {
        avisoEnPanel('Ojo: el período es largo y puede que falten entregas antiguas. ' +
          'Para un informe completo hay que activar la actualización del servidor (migración 49).', 'err');
      } else {
        avisoEnPanel('Informe listo.', 'ok');
      }
    } catch (e) {
      console.error(e);
      avisoEnPanel(e.message || 'No se pudo generar.', 'err');
    } finally {
      boton.disabled = false; boton.textContent = textoOriginal;
    }
  },

  async pdf(d, nombreArchivo) {
    const { jsPDF } = window.jspdf;
    await asegurarEscudo();
    const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
    const periodo = `Del ${fmtFH24(d.desde)} al ${fmtFH24(d.hasta)}`;
    dibujarCabeceraPdf(doc, 'Informe de encomiendas', `${d.nombreInst} · ${periodo}`);

    const estilos = { font: 'helvetica', fontSize: 8, cellPadding: 1.8, overflow: 'linebreak' };
    const cabeza = { fillColor: COLOR_GRAFITO_RGB, textColor: 255, fontStyle: 'bold' };
    const margen = { left: 14, right: 14, top: 20, bottom: 16 };

    // --- Resumen por instalación ---
    const columnasResumen = [['Instalación']];
    if (d.secciones.recibidas) columnasResumen[0].push('Recibidas en el período');
    if (d.secciones.entregadas) columnasResumen[0].push('Entregadas en el período');
    if (d.secciones.pendientes) columnasResumen[0].push('Pendientes hoy', 'Pendientes hace más de 7 días');
    const filaResumen = (r) => {
      const v = [r.instalacion];
      if (d.secciones.recibidas) v.push(r.recibidas);
      if (d.secciones.entregadas) v.push(r.entregadas);
      if (d.secciones.pendientes) v.push(r.pendientes, r.atrasadas);
      return v;
    };
    doc.autoTable({
      startY: 44,
      head: columnasResumen,
      body: d.resumen.map(filaResumen),
      foot: d.resumen.length > 1 ? [filaResumen(d.total)] : undefined,
      styles: { ...estilos, fontSize: 9.5, cellPadding: 2.4 },
      headStyles: cabeza,
      footStyles: { fillColor: [235, 238, 244], textColor: [26, 26, 46], fontStyle: 'bold' },
      didParseCell: (data) => {
        if (data.column.index > 0) data.cell.styles.halign = 'center';
      },
      columnStyles: { 1: { halign: 'center' }, 2: { halign: 'center' }, 3: { halign: 'center' }, 4: { halign: 'center' } },
      margin: margen,
    });

    const titulo = (texto, cantidad) => {
      let y = (doc.lastAutoTable?.finalY || 44) + 12;
      if (y > doc.internal.pageSize.getHeight() - 40) { doc.addPage(); y = 20; }
      doc.setFont('helvetica', 'bold'); doc.setFontSize(12);
      doc.setTextColor(...COLOR_GRAFITO_RGB);
      doc.text(`${texto} (${cantidad})`, 14, y);
      return y + 3;
    };
    const vacio = (y, texto) => {
      doc.setFont('helvetica', 'normal'); doc.setFontSize(9);
      doc.setTextColor(...COLOR_GRIS_RGB);
      doc.text(texto, 14, y + 6);
      doc.lastAutoTable.finalY = y + 6;
    };
    const textoEstado = (f) => (f.estado === 'entregado' ? 'Entregada'
      : f.estado === 'en_porteria' ? 'En portería' : (f.estado || '—'));

    // --- Recibidas ---
    if (d.secciones.recibidas) {
      const y = titulo('Recibidas en el período', d.recibidas.length);
      if (d.recibidas.length === 0) vacio(y, 'No se recibieron encomiendas en el período.');
      else doc.autoTable({
        startY: y,
        head: [['Recibida', 'Instalación', 'Destinatario', 'Unidad', 'Descripción', 'Courier', 'Recibió', 'Estado hoy']],
        body: d.recibidas.map((f) => [
          fmtFH24(f.recibido_en), f.condominio_nombre || '', f.destinatario || '',
          f.unidad || '', f.descripcion || '', f.empresa_courier || '',
          f.guardia_receptor || '', textoEstado(f),
        ]),
        styles: estilos, headStyles: cabeza, margin: margen,
        columnStyles: { 0: { cellWidth: 27 }, 3: { cellWidth: 16 }, 7: { cellWidth: 22 } },
      });
    }

    // --- Entregadas ---
    if (d.secciones.entregadas) {
      const y = titulo('Entregadas en el período', d.entregadas.length);
      if (d.entregadas.length === 0) vacio(y, 'No se entregaron encomiendas en el período.');
      else doc.autoTable({
        startY: y,
        head: [['Entregada', 'Recibida', 'Instalación', 'Destinatario', 'Unidad', 'Retiró', 'Identidad', 'Firma', 'Entregó']],
        body: d.entregadas.map((f) => [
          fmtFH24(f.entregado_en), fmtFH24(f.recibido_en),
          f.condominio_nombre || '', f.destinatario || '', f.unidad || '',
          f.retirado_por || f.destinatario || '',
          f.identidad_validada ? 'Validada' : 'Sin validar',
          f.tiene_firma ? 'Sí' : 'No', f.guardia_entrega || '',
        ]),
        styles: estilos, headStyles: cabeza, margin: margen,
        columnStyles: { 0: { cellWidth: 27 }, 1: { cellWidth: 27 }, 4: { cellWidth: 16 }, 6: { cellWidth: 18 }, 7: { cellWidth: 12 } },
      });
    }

    // --- Pendientes ---
    if (d.secciones.pendientes) {
      const y = titulo(`Pendientes de retiro al ${fmtFecha(new Date().toISOString())}`, d.pendientes.length);
      if (d.pendientes.length === 0) vacio(y, 'No hay encomiendas pendientes de retiro.');
      else doc.autoTable({
        startY: y,
        head: [['Recibida', 'Días', 'Instalación', 'Destinatario', 'Unidad', 'Descripción', 'Courier', 'Recibió']],
        body: d.pendientes.map((f) => [
          fmtFH24(f.recibido_en), f.dias_en_porteria ?? '',
          f.condominio_nombre || '', f.destinatario || '', f.unidad || '',
          f.descripcion || '', f.empresa_courier || '', f.guardia_receptor || '',
        ]),
        styles: estilos, headStyles: cabeza, margin: margen,
        columnStyles: { 0: { cellWidth: 27 }, 1: { cellWidth: 12, halign: 'center' }, 4: { cellWidth: 16 } },
        didParseCell: (data) => {
          if (data.section === 'body' && data.column.index === 1 && Number(data.cell.raw) > 7) {
            data.cell.styles.textColor = COLOR_ROJO_RGB;
            data.cell.styles.fontStyle = 'bold';
          }
        },
      });
    }

    dibujarPiePdf(doc);
    doc.save(nombreArchivo);
  },

  /**
   * PDF con foto y firma: primera hoja con el resumen por instalación y
   * después cada sección elegida con una tarjeta por encomienda (la misma
   * tarjeta del PDF de la pestaña Paquetes): datos + foto + firma.
   * Cada imagen se baja una sola vez aunque la encomienda salga en dos
   * secciones (recibida y entregada en el mismo período), y se achica antes
   * de meterla para que el PDF no pese cientos de MB.
   */
  async pdfConFotos(d, nombreArchivo, alProgresar) {
    const secciones = [];
    if (d.secciones.recibidas) secciones.push({ titulo: 'Recibidas en el período', filas: d.recibidas });
    if (d.secciones.entregadas) secciones.push({ titulo: 'Entregadas en el período', filas: d.entregadas });
    if (d.secciones.pendientes) secciones.push({ titulo: `Pendientes de retiro al ${fmtFecha(new Date().toISOString())}`, filas: d.pendientes });

    // 1) Bajar las imágenes, de a 5 en paralelo.
    const unicas = new Map();
    secciones.forEach((sec) => sec.filas.forEach((f) => unicas.set(f.id, f)));
    const lista = [...unicas.values()];
    const imagenes = new Map();
    let hechas = 0;
    for (let i = 0; i < lista.length; i += 5) {
      await Promise.all(lista.slice(i, i + 5).map(async (f) => {
        const rutaFoto = f.fotos_borradas_en ? null : (f.foto_entrega_url || f.foto_url);
        // Si una imagen falla (red, permiso), esa tarjeta sale sin ella y el
        // PDF se arma igual con el resto.
        const [foto, firma] = await Promise.all([
          rutaFoto ? api.urlFoto('paquetes', rutaFoto).then(fetchComoDataUrl)
            .then((u) => achicarImagen(u, 900, 0.72)).catch(() => null) : null,
          f.firma_url ? api.urlFoto('firmas', f.firma_url).then(fetchComoDataUrl)
            .then((u) => achicarImagen(u, 700, 0.85)).catch(() => null) : null,
        ]);
        imagenes.set(f.id, { foto, firma });
        hechas++;
        alProgresar?.(hechas, lista.length);
      }));
    }

    // 2) Armar el PDF (vertical, 2 tarjetas por hoja).
    await asegurarEscudo();
    const { jsPDF } = window.jspdf;
    const doc = new jsPDF({ orientation: 'portrait', unit: 'mm', format: 'a4' });
    const anchoHoja = doc.internal.pageSize.getWidth();
    const periodo = `${d.nombreInst} · Del ${fmtFH24(d.desde)} al ${fmtFH24(d.hasta)}`;

    dibujarEncabezado(doc, anchoHoja, 'Informe de encomiendas', periodo);
    const columnas = ['Instalación'];
    if (d.secciones.recibidas) columnas.push('Recibidas');
    if (d.secciones.entregadas) columnas.push('Entregadas');
    if (d.secciones.pendientes) columnas.push('Pendientes hoy', 'Más de 7 días');
    const filaResumen = (r) => {
      const v = [r.instalacion];
      if (d.secciones.recibidas) v.push(r.recibidas);
      if (d.secciones.entregadas) v.push(r.entregadas);
      if (d.secciones.pendientes) v.push(r.pendientes, r.atrasadas);
      return v;
    };
    doc.autoTable({
      startY: 34,
      head: [columnas],
      body: d.resumen.map(filaResumen),
      foot: d.resumen.length > 1 ? [filaResumen(d.total)] : undefined,
      styles: { font: 'helvetica', fontSize: 9.5, cellPadding: 2.4 },
      headStyles: { fillColor: COLOR_GRAFITO_RGB, textColor: 255, fontStyle: 'bold' },
      footStyles: { fillColor: [235, 238, 244], textColor: [26, 26, 46], fontStyle: 'bold' },
      didParseCell: (data) => { if (data.column.index > 0) data.cell.styles.halign = 'center'; },
      margin: { left: 10, right: 10 },
    });
    let yNota = doc.lastAutoTable.finalY + 8;
    doc.setFont('helvetica', 'normal'); doc.setFontSize(9);
    doc.setTextColor(...COLOR_GRIS_RGB);
    doc.text(doc.splitTextToSize(
      'En las hojas siguientes va cada encomienda con su foto y, si ya se entregó, la firma de quien la retiró. ' +
      '"Foto borrada" = la foto ya se había informado y se borró desde el panel para liberar espacio.', anchoHoja - 20), 10, yNota);

    const yTarjeta = [34, 162];
    secciones.forEach((sec) => {
      const titulo = `${sec.titulo} (${sec.filas.length})`;
      if (sec.filas.length === 0) {
        doc.addPage();
        dibujarEncabezado(doc, anchoHoja, titulo, periodo);
        doc.setFontSize(10); doc.setTextColor(...COLOR_GRIS_RGB);
        doc.text('No hay encomiendas en esta sección.', 10, 44);
        return;
      }
      sec.filas.forEach((f, i) => {
        if (i % 2 === 0) {
          doc.addPage();
          dibujarEncabezado(doc, anchoHoja, titulo, periodo);
        }
        const img = imagenes.get(f.id) || {};
        dibujarTarjetaPaquete(doc, {
          x: 10, y: yTarjeta[i % 2], ancho: anchoHoja - 20, alto: 122,
          paquete: f, foto: img.foto, firma: img.firma,
        });
      });
    });

    dibujarPiePdf(doc);
    doc.save(nombreArchivo);
  },

  async excel(d, nombreArchivo) {
    await cargarLibreriaExcel();
    const XLSX = window.XLSX;
    const libro = XLSX.utils.book_new();
    const agregarHoja = (nombre, filas, anchos) => {
      const hoja = XLSX.utils.json_to_sheet(filas);
      hoja['!cols'] = anchos.map((w) => ({ wch: w }));
      if (filas.length) hoja['!autofilter'] = { ref: hoja['!ref'] };
      XLSX.utils.book_append_sheet(libro, hoja, nombre);
    };
    const textoEstado = (f) => (f.estado === 'entregado' ? 'Entregada'
      : f.estado === 'en_porteria' ? 'En portería' : (f.estado || ''));

    // Resumen
    const filaResumen = (r) => {
      const v = { 'Instalación': r.instalacion };
      if (d.secciones.recibidas) v['Recibidas en el período'] = r.recibidas;
      if (d.secciones.entregadas) v['Entregadas en el período'] = r.entregadas;
      if (d.secciones.pendientes) {
        v['Pendientes hoy'] = r.pendientes;
        v['Pendientes hace más de 7 días'] = r.atrasadas;
      }
      return v;
    };
    const hojaResumen = XLSX.utils.aoa_to_sheet([
      ['Tomass Seguridad — Informe de encomiendas'],
      [`${d.nombreInst} · Del ${fmtFH24(d.desde)} al ${fmtFH24(d.hasta)}`],
      [`Generado el ${fmtFH24(new Date().toISOString())}`],
      [],
    ]);
    XLSX.utils.sheet_add_json(hojaResumen,
      [...d.resumen.map(filaResumen), filaResumen(d.total)], { origin: 'A5' });
    hojaResumen['!cols'] = [{ wch: 38 }, { wch: 22 }, { wch: 22 }, { wch: 16 }, { wch: 28 }];
    XLSX.utils.book_append_sheet(libro, hojaResumen, 'Resumen');

    if (d.secciones.recibidas) {
      agregarHoja('Recibidas', d.recibidas.map((f) => ({
        'Recibida': fmtFH24(f.recibido_en),
        'Instalación': f.condominio_nombre || '',
        'Destinatario': f.destinatario || '',
        'Unidad': f.unidad || '',
        'Descripción': f.descripcion || '',
        'Courier': f.empresa_courier || '',
        'N° seguimiento': f.numero_seguimiento || '',
        'Recibió (guardia)': f.guardia_receptor || '',
        'Estado hoy': textoEstado(f),
        'Entregada': f.entregado_en ? fmtFH24(f.entregado_en) : '',
      })), [17, 30, 28, 10, 34, 14, 18, 24, 12, 17]);
    }
    if (d.secciones.entregadas) {
      agregarHoja('Entregadas', d.entregadas.map((f) => ({
        'Entregada': fmtFH24(f.entregado_en),
        'Recibida': fmtFH24(f.recibido_en),
        'Instalación': f.condominio_nombre || '',
        'Destinatario': f.destinatario || '',
        'Unidad': f.unidad || '',
        'Descripción': f.descripcion || '',
        'Retiró': f.retirado_por || f.destinatario || '',
        'Identidad validada': f.identidad_validada ? 'Sí' : 'No',
        'Foto': f.tiene_foto ? 'Sí' : (f.fotos_borradas_en ? 'Borrada (ya informada)' : 'No'),
        'Firma': f.tiene_firma ? 'Sí' : 'No',
        'Entregó (guardia)': f.guardia_entrega || '',
        'Recibió (guardia)': f.guardia_receptor || '',
      })), [17, 17, 30, 28, 10, 34, 28, 10, 12, 8, 24, 24]);
    }
    if (d.secciones.pendientes) {
      agregarHoja('Pendientes', d.pendientes.map((f) => ({
        'Recibida': fmtFH24(f.recibido_en),
        'Días en portería': f.dias_en_porteria ?? '',
        'Instalación': f.condominio_nombre || '',
        'Destinatario': f.destinatario || '',
        'Unidad': f.unidad || '',
        'Descripción': f.descripcion || '',
        'Courier': f.empresa_courier || '',
        'N° seguimiento': f.numero_seguimiento || '',
        'Recibió (guardia)': f.guardia_receptor || '',
      })), [17, 10, 30, 28, 10, 34, 14, 18, 24]);
    }

    XLSX.writeFile(libro, nombreArchivo, { compression: true });
  },
};

// Achica una imagen (dataURL) a un lado máximo de `maxLado` px y la pasa a
// JPEG con fondo blanco. Una foto del celular pesa ~200 KB; achicada queda en
// ~60 KB, y un informe de un mes con cientos de fotos sigue siendo liviano.
// Si algo falla devuelve la imagen original.
function achicarImagen(dataUrl, maxLado, calidad) {
  if (!dataUrl) return Promise.resolve(null);
  return new Promise((ok) => {
    const img = new Image();
    img.onload = () => {
      try {
        const escala = Math.min(1, maxLado / Math.max(img.width, img.height));
        const c = document.createElement('canvas');
        c.width = Math.max(1, Math.round(img.width * escala));
        c.height = Math.max(1, Math.round(img.height * escala));
        const ctx = c.getContext('2d');
        ctx.fillStyle = '#fff';
        ctx.fillRect(0, 0, c.width, c.height);
        ctx.drawImage(img, 0, 0, c.width, c.height);
        ok(c.toDataURL('image/jpeg', calidad));
      } catch (_) { ok(dataUrl); }
    };
    img.onerror = () => ok(null);
    img.src = dataUrl;
  });
}

// La librería de Excel (SheetJS) se baja recién la primera vez que se pide
// un Excel, para no hacer más lento el panel al abrirlo.
let cargaExcel = null;
function cargarLibreriaExcel() {
  if (window.XLSX) return Promise.resolve();
  if (!cargaExcel) {
    cargaExcel = new Promise((ok, falla) => {
      const s = document.createElement('script');
      s.src = 'https://cdnjs.cloudflare.com/ajax/libs/xlsx/0.18.5/xlsx.full.min.js';
      s.onload = () => ok();
      s.onerror = () => { cargaExcel = null; falla(new Error('No se pudo cargar el generador de Excel. Revisá la conexión.')); };
      document.head.appendChild(s);
    });
  }
  return cargaExcel;
}

// --------------------------------------------------------------------------
// CATÁLOGO + ENRUTADOR
// --------------------------------------------------------------------------

const Informes = {
  'rondas':              InformeRondas,
  'resumen-mensual':     InformeResumenMensual,
  'recorrido-turno':     InformeRecorridoTurno,
  'versiones-app':       InformeVersionesApp,
  'novedades-pdf':       InformeNovedades,
  'movimientos':         InformeMovimientos,
  'paquetes-atrasados':  InformePaquetesAtrasados,
  'comparativa':         InformeComparativa,
  'encomiendas':         InformeEncomiendas,
};

function iniciarInformes() {
  const grid = document.getElementById('informesGrid');
  const panel = document.getElementById('informePanel');
  const volver = document.getElementById('informeVolver');
  if (!grid || !panel || !volver) return;

  grid.querySelectorAll('.informe-card').forEach((card) => {
    card.addEventListener('click', () => {
      const clave = card.dataset.informe;
      const informe = Informes[clave];
      if (!informe) return;
      grid.classList.add('oculto');
      panel.classList.remove('oculto');
      Promise.resolve(informe.render()).catch((e) => {
        avisoEnPanel(e.message || 'No se pudo abrir el informe.', 'err');
      });
    });
  });
  volver.addEventListener('click', () => {
    panel.classList.add('oculto');
    grid.classList.remove('oculto');
    document.getElementById('informePanelContenido').innerHTML = '';
  });
}


// Por qué el sistema cerró un turno que el guardia dejó abierto (migración 45).
function rotuloCierreAutomatico(motivo) {
  if (motivo === 'relevo') return 'Cerrado por el sistema: entró el relevo';
  if (motivo === 'sin_senal') return 'Cerrado por el sistema: sin señal';
  if (motivo === 'tiempo_maximo') return 'Cerrado por el sistema: más de 13 h';
  return 'Cerrado por el sistema';
}
