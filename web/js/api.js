// ============================================================================
// Wrappers de las RPCs del dashboard
// ============================================================================
// Cada función es un async que llama a una RPC web_* y devuelve data o
// lanza un error con el mensaje de Supabase. Ninguna hace cache: siempre
// pega al servidor para que el dato sea fresco (el admin de la instalación
// quiere ver lo último).
// ============================================================================

const api = {
  async perfil() {
    const { data: { user } } = await supabaseClient.auth.getUser();
    if (!user) return null;
    const { data, error } = await supabaseClient
      .from('usuarios')
      .select('id, nombre_completo, rol, foto_url')
      .eq('id', user.id)
      .maybeSingle();
    if (error) throw error;
    return data;
  },

  async misInstalaciones() {
    const { data, error } = await supabaseClient.rpc('mis_instalaciones');
    if (error) throw error;
    return data || [];
  },

  async resumen() {
    const { data, error } = await supabaseClient.rpc('web_mi_resumen');
    if (error) throw error;
    return data || [];
  },

  async ingresos({ desde, hasta, condominioId }) {
    const { data, error } = await supabaseClient.rpc('web_mis_ingresos', {
      p_desde: desde,
      p_hasta: hasta,
      p_condominio_id: condominioId || null,
    });
    if (error) throw error;
    return data || [];
  },

  async novedades({ estado, condominioId }) {
    const { data, error } = await supabaseClient.rpc('web_mis_novedades', {
      p_estado: estado || null,
      p_condominio_id: condominioId || null,
    });
    if (error) throw error;
    return data || [];
  },

  async paquetes({ condominioId, estado = 'en_porteria' }) {
    const parametros = {
      p_condominio_id: condominioId || null,
      // estado puede ser 'en_porteria', 'entregado' o null (todos)
      p_estado: estado,
    };
    // La v2 (migración 43) trae además fotos_borradas_en. Si no existiera,
    // se usa la original: el panel funciona igual, sin el aviso de borrada.
    let { data, error } = await supabaseClient.rpc('web_mis_paquetes_v2', parametros);
    if (error) {
      ({ data, error } = await supabaseClient.rpc('web_mis_paquetes', parametros));
    }
    if (error) throw error;
    return data || [];
  },

  /// Informe de encomiendas: todo lo recibido o entregado entre `desde` y
  /// `hasta` (ISO), más lo que sigue en portería, con la ubicación de la foto
  /// y la firma de cada una. Usa web_informe_encomiendas_v2 (migración 50).
  /// Si todavía no existe, arma lo mismo con la lista vieja (tope 1000
  /// entregadas) y devuelve posibleIncompleto=true si el período es más largo
  /// que lo que esa lista alcanza a traer.
  async informeEncomiendas({ condominioId, desde, hasta }) {
    const { data, error } = await supabaseClient.rpc('web_informe_encomiendas_v2', {
      p_condominio_id: condominioId || null,
      p_desde: desde,
      p_hasta: hasta,
    });
    if (!error) return { filas: data || [], posibleIncompleto: false };

    const [entregadas, pendientes] = await Promise.all([
      api.paquetes({ condominioId, estado: 'entregado' }),
      api.paquetes({ condominioId, estado: 'en_porteria' }),
    ]);
    const tDesde = new Date(desde).getTime();
    const tHasta = new Date(hasta).getTime();
    const ms = (iso) => (iso ? new Date(iso).getTime() : null);
    const enRango = (iso) => iso && ms(iso) >= tDesde && ms(iso) <= tHasta;
    const normalizar = (f) => ({
      ...f,
      tiene_firma: !!f.firma_url,
      tiene_foto: !f.fotos_borradas_en && !!(f.foto_entrega_url || f.foto_url),
    });
    const filas = [
      ...entregadas.filter((f) => enRango(f.recibido_en) || enRango(f.entregado_en)),
      ...pendientes,
    ].map(normalizar);
    // La lista vieja trae las 1000 entregas más recientes: si llegó al tope y
    // la más vieja que trajo es posterior al inicio del período, faltan datos.
    const fechas = entregadas.map((f) => ms(f.entregado_en)).filter(Boolean);
    const masVieja = fechas.length ? Math.min(...fechas) : null;
    const posibleIncompleto = entregadas.length >= 1000 && masVieja > tDesde;
    return { filas, posibleIncompleto };
  },

  // ----- Chat por instalación (migración 52) -----
  async chatLeer(condominioId, limite = 100) {
    const { data, error } = await supabaseClient.rpc('chat_leer', {
      p_condominio_id: condominioId,
      p_limite: limite,
    });
    if (error) throw error;
    return (data || []).slice().reverse(); // del más viejo al más nuevo
  },

  async chatEnviar(condominioId, texto) {
    const { error } = await supabaseClient.rpc('chat_enviar', {
      p_condominio_id: condominioId,
      p_texto: texto,
    });
    if (error) throw error;
  },

  async chatReacciones(condominioId) {
    const { data, error } = await supabaseClient.rpc('chat_reacciones_de',
      { p_condominio_id: condominioId });
    if (error) return []; // la migración 54 puede no estar aplicada todavía
    return data || [];
  },

  async chatReaccionar(mensajeId, emoji) {
    const { error } = await supabaseClient.rpc('chat_reaccionar',
      { p_mensaje_id: mensajeId, p_emoji: emoji });
    if (error) throw error;
  },

  async chatBorrar(id) {
    const { error } = await supabaseClient.rpc('chat_borrar', { p_mensaje_id: id });
    if (error) throw error;
  },

  async guardiasDeTurno({ condominioId }) {
    const { data, error } = await supabaseClient.rpc('web_guardias_de_turno', {
      p_condominio_id: condominioId || null,
    });
    if (error) throw error;
    return data || [];
  },

  /// URL firmada para ver una foto almacenada en storage. Vale 1 hora.
  async urlFoto(bucket, path) {
    if (!path) return null;
    const { data, error } = await supabaseClient.storage
      .from(bucket)
      .createSignedUrl(path, 3600);
    if (error) return null;
    return data.signedUrl;
  },

  /// Borra las fotos (no la firma, no el registro) de encomiendas ENTREGADAS
  /// que ya quedaron en un PDF. Lo hace la función del servidor
  /// borrar-fotos-informadas, que vuelve a comprobar todo por su cuenta.
  async borrarFotosInformadas(ids) {
    const { data, error } = await supabaseClient.functions.invoke(
      'borrar-fotos-informadas', { body: { ids } });
    if (error) {
      // El servidor manda un mensaje para personas en el cuerpo; se intenta
      // leerlo antes de caer al mensaje genérico.
      let mensaje = 'No se pudieron borrar las fotos.';
      try {
        const cuerpo = await error.context?.json?.();
        if (cuerpo?.mensaje) mensaje = cuerpo.mensaje;
      } catch (_) { /* sin cuerpo legible */ }
      throw new Error(mensaje);
    }
    return data;
  },

  async salir() {
    await supabaseClient.auth.signOut();
    window.location.replace('index.html');
  },

  // ========================================================================
  // INFORMES
  // ========================================================================

  async garitasDelCondominio(condominioId) {
    const { data, error } = await supabaseClient.rpc('web_garitas_del_condominio', {
      p_condominio_id: condominioId,
    });
    if (error) throw error;
    return data || [];
  },

  async guardiasDelCondominio(condominioId) {
    const { data, error } = await supabaseClient.rpc('web_guardias_del_condominio', {
      p_condominio_id: condominioId,
    });
    if (error) throw error;
    return data || [];
  },

  async puntosDeControl({ condominioId, garitaId = null }) {
    const { data, error } = await supabaseClient.rpc('web_puntos_de_control', {
      p_condominio_id: condominioId,
      p_garita_id: garitaId,
    });
    if (error) throw error;
    return data || [];
  },

  async informeDeRondas({ condominioId, desde, hasta, guardiaId = null, garitaId = null }) {
    const { data, error } = await supabaseClient.rpc('web_informe_de_rondas', {
      p_condominio_id: condominioId,
      p_desde: desde,
      p_hasta: hasta,
      p_guardia_id: guardiaId,
      p_garita_id: garitaId,
    });
    if (error) throw error;
    return data || [];
  },

  async detalleDeRondas({ condominioId, desde, hasta, guardiaId = null, garitaId = null }) {
    const { data, error } = await supabaseClient.rpc('web_detalle_de_rondas', {
      p_condominio_id: condominioId,
      p_desde: desde,
      p_hasta: hasta,
      p_guardia_id: guardiaId,
      p_garita_id: garitaId,
    });
    if (error) throw error;
    return data || [];
  },

  async turnosDelCondominio({ condominioId, desde, hasta }) {
    const { data, error } = await supabaseClient.rpc('web_turnos_del_condominio', {
      p_condominio_id: condominioId,
      p_desde: desde,
      p_hasta: hasta,
    });
    if (error) throw error;
    return data || [];
  },

  async recorridoGpsTurno(turnoId) {
    const { data, error } = await supabaseClient.rpc('web_recorrido_gps_turno', {
      p_turno_id: turnoId,
    });
    if (error) throw error;
    return data || [];
  },

  /// Qué APK, modelo y Android tiene cada guardia (migración 51).
  async versionesDeApp() {
    const { data, error } = await supabaseClient.rpc('web_versiones_de_app');
    if (error) throw error;
    return data || [];
  },

  /// Eventos que anotó la app del guardia durante el turno (segundo plano,
  /// sin internet, posiciones descartadas…). Migración 51. Si todavía no está
  /// aplicada, devuelve [] y el informe sale igual, sin explicar los huecos.
  async eventosRastreoTurno(turnoId) {
    const { data, error } = await supabaseClient.rpc('web_eventos_rastreo_turno', {
      p_turno_id: turnoId,
    });
    if (error) return [];
    return data || [];
  },

  async resumenDelPeriodo({ desde, hasta, condominioId = null }) {
    const { data, error } = await supabaseClient.rpc('web_resumen_del_periodo', {
      p_desde: desde,
      p_hasta: hasta,
      p_condominio_id: condominioId,
    });
    if (error) throw error;
    return data || [];
  },

  async paquetesAtrasados({ diasUmbral = 7, condominioId = null }) {
    const { data, error } = await supabaseClient.rpc('web_paquetes_pendientes_atrasados', {
      p_dias_umbral: diasUmbral,
      p_condominio_id: condominioId,
    });
    if (error) throw error;
    return data || [];
  },
};
