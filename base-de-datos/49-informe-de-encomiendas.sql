-- ============================================================================
-- Tomass Seguridad — 49 · Informe de encomiendas (recibidas, entregadas y
--                         pendientes) para el panel web
-- ============================================================================
-- PARA QUÉ
--
--   En el panel web, Informes > "Informe de encomiendas" arma un PDF y un
--   Excel con las encomiendas RECIBIDAS y ENTREGADAS entre dos fechas, y las
--   PENDIENTES de retiro al día de hoy.
--
--   La lista que ya usa la pestaña Paquetes (web_mis_paquetes_v2) no sirve
--   para esto: no filtra por fecha y corta en 1000 filas (al 2026-12-05 ya
--   hay más de 1100 entregadas). Esta función nueva:
--     · trae solo lo que toca al período (recibida o entregada entre las
--       fechas) más todo lo que sigue en portería,
--     · no corta en 1000 (tope de seguridad 20000),
--     · trae además courier, número de seguimiento y motivo de devolución.
--
--   Mismas reglas de acceso que el resto del panel: solo administrador o
--   mandante, solo sus instalaciones. Es SOLO LECTURA: no cambia ningún dato.
--
--   Si esta función todavía no existe, el panel igual arma el informe con la
--   lista vieja (y avisa si el período es tan largo que pudo quedar corto).
--
--   CÓMO APLICARLO: pegar este archivo completo en Supabase > SQL Editor del
--   proyecto "condoaccess-pro" (organización "mmg seguridad") y Run.
-- ============================================================================

create or replace function public.web_informe_encomiendas(
  p_condominio_id uuid default null,
  p_desde timestamptz default null,
  p_hasta timestamptz default null
)
returns table(
  id uuid, condominio_id uuid, condominio_nombre text, estado text,
  recibido_en timestamptz, dias_en_porteria integer, descripcion text,
  destinatario text, unidad text, empresa_courier text,
  numero_seguimiento text, guardia_receptor text,
  entregado_en timestamptz, retirado_por text, identidad_validada boolean,
  guardia_entrega text, motivo_devolucion text,
  tiene_firma boolean, tiene_foto boolean
)
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  SELECT
    p.id, p.condominio_id, c.nombre, p.estado,
    p.recibido_en,
    EXTRACT(DAY FROM (NOW() - p.recibido_en))::int,
    p.descripcion, p.destinatario_texto, p.unidad_texto,
    p.empresa_courier, p.numero_seguimiento,
    gr.nombre_completo,
    p.entregado_en, p.retirado_por, p.identidad_validada,
    ge.nombre_completo, p.motivo_devolucion,
    (p.firma_url IS NOT NULL),
    (p.fotos_borradas_en IS NULL AND
      coalesce(p.foto_entrega_url, p.foto_url) IS NOT NULL)
  FROM public.paquetes p
  JOIN public.condominios c              ON c.id  = p.condominio_id
  LEFT JOIN public.usuarios gr           ON gr.id = p.guardia_receptor_id
  LEFT JOIN public.usuarios ge           ON ge.id = p.guardia_entrega_id
  WHERE public.es_admin_o_mandante()
    AND p.condominio_id IN (SELECT id FROM public.mis_instalaciones())
    AND (p_condominio_id IS NULL OR p.condominio_id = p_condominio_id)
    AND (
          p.estado = 'en_porteria'
       OR (p.recibido_en  >= coalesce(p_desde, '-infinity'::timestamptz)
           AND p.recibido_en  <= coalesce(p_hasta, 'infinity'::timestamptz))
       OR (p.entregado_en >= coalesce(p_desde, '-infinity'::timestamptz)
           AND p.entregado_en <= coalesce(p_hasta, 'infinity'::timestamptz))
    )
  ORDER BY c.nombre, p.recibido_en
  LIMIT 20000;
$function$;

revoke all on function public.web_informe_encomiendas(uuid, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.web_informe_encomiendas(uuid, timestamptz, timestamptz)
  to authenticated, service_role;

-- Revisión (desde el SQL Editor devuelve 0 filas porque ahí no hay usuario
-- del panel; lo importante es que no dé error):
-- select * from public.web_informe_encomiendas(null, now() - interval '30 days', now());

-- ============================================================================
-- FIN DEL ARCHIVO 49
-- ============================================================================
