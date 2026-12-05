-- ============================================================================
-- Tomass Seguridad — 50 · Informe de encomiendas con foto y firma
-- ============================================================================
-- PARA QUÉ
--
--   Manuel pidió (2026-12-05) que el Informe de encomiendas del panel web
--   traiga la FOTO de cada encomienda y la FIRMA de quien la retiró.
--   La función de la 49 solo decía "tiene foto / tiene firma" (sí o no);
--   para poner las imágenes en el PDF el panel necesita la ubicación de cada
--   archivo. Esta es la misma función de la 49 más esas 4 columnas al final:
--   foto_url, foto_entrega_url, firma_url y fotos_borradas_en (para mostrar
--   "Foto borrada" en las que ya se borraron con el botón del panel).
--
--   Postgres no deja agregar columnas con "create or replace", así que va
--   con nombre nuevo (_v2). La de la 49 queda igual.
--
--   Mismas reglas: solo administrador o mandante, solo sus instalaciones.
--   SOLO LECTURA: no cambia ningún dato. Las imágenes en sí siguen protegidas
--   por Storage (migración 44: el admin ve fotos y firmas de sus instalaciones).
--
--   CÓMO APLICARLO: pegar este archivo completo en Supabase > SQL Editor del
--   proyecto "condoaccess-pro" (organización "mmg seguridad") y Run.
-- ============================================================================

create or replace function public.web_informe_encomiendas_v2(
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
  tiene_firma boolean, tiene_foto boolean,
  foto_url text, foto_entrega_url text, firma_url text,
  fotos_borradas_en timestamptz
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
      coalesce(p.foto_entrega_url, p.foto_url) IS NOT NULL),
    p.foto_url, p.foto_entrega_url, p.firma_url, p.fotos_borradas_en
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

revoke all on function public.web_informe_encomiendas_v2(uuid, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.web_informe_encomiendas_v2(uuid, timestamptz, timestamptz)
  to authenticated, service_role;

-- Revisión (desde el SQL Editor devuelve 0 filas; lo importante es que no dé error):
-- select * from public.web_informe_encomiendas_v2(null, now() - interval '30 days', now());

-- ============================================================================
-- FIN DEL ARCHIVO 50
-- ============================================================================
