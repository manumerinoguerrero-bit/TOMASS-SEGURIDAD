-- ============================================================================
-- Tomass Seguridad — 56 · El cierre automático respeta la actividad real
--                          del guardia (rondas, ingresos, encomiendas...)
-- ============================================================================
-- ⏳ PENDIENTE: no aplicar hasta que Manuel lo pegue en el Editor SQL.
--
-- PROBLEMA
--   Un guardia con turno real de 12 h o más, que sigue trabajando (rondas,
--   ingresos, encomiendas) pero cuyo teléfono mandó el último GPS hace poco
--   más de 2 h, podía ser cerrado por el sistema mientras trabajaba. Y el
--   cierre por "tiempo_maximo" (>13 h) cortaba siempre a las 12 h, aunque
--   hubiera actividad real después.
--
-- QUÉ CAMBIA (solo la función cerrar_turnos_olvidados; nada más)
--   a) 'sin_senal': exige turno de más de 12 h, último GPS hace más de 3 h
--      Y NINGUNA actividad (ingresos/movimientos, rondas y marcas, encomiendas,
--      chat, eventos de rastreo) en las últimas 3 h. Se cierra a la hora de la
--      última actividad o GPS (el que sea más reciente), con tope inicio+14 h.
--   b) 'tiempo_maximo' (>13 h): se cierra a la última actividad o GPS, con
--      piso inicio+12 h y tope inicio+14 h. Sin rastro alguno: inicio+12 h.
--
-- QUÉ NO CAMBIA
--   · Bloque 'se_fue' (migración 46): idéntico, carácter por carácter.
--   · Orden de evaluación: se_fue → sin_senal → tiempo_maximo.
--   · revoke execute (nadie llama la función salvo el cron y
--     expirar_registros_vencidos, que la sigue llamando; no se toca).
--   · Columnas, restricciones, cron, relevo, cerrar_turno(), panel web.
--
-- BASE: la función VIGENTE en el servidor (leída con SELECT el 2026-12-26),
--   que ya traía un sin_senal que mira rondas/ingresos/chat/encomiendas/
--   eventos_rastreo con 2 h. Esta migración conserva esas mismas fuentes de
--   actividad y agrega las horas reales de cada evento (marcas de ronda,
--   ocurrido_en, recibido_en, entregado_en).
--   OJO: el archivo 46 del repo NO es la versión vigente (le falta ese
--   sin_senal con actividad); este archivo la reemplaza por completo.
--
-- Tablas/columnas usadas (verificadas en information_schema, proyecto Tomass):
--   rondas(guardia_id, inicio, cerrada_en, creado_en)
--   marcas_de_ronda(ronda_id, marcado_en)
--   movimientos_acceso(guardia_id, ocurrido_en, creado_en)
--   paquetes(guardia_receptor_id, guardia_entrega_id, recibido_en,
--            entregado_en, creado_en)
--   chat_mensajes(autor_id, creado_en)
--   eventos_rastreo(turno_id, cuando)
--
-- PARA DESHACERLO: volver a pegar la función vigente anterior (se puede
--   obtener con: select pg_get_functiondef('public.cerrar_turnos_olvidados()'::regprocedure);
--   guardarla ANTES de aplicar esta migración).
-- ============================================================================

create or replace function public.cerrar_turnos_olvidados()
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_sin_senal int;
  v_tiempo    int;
  v_se_fue    int;
begin
  -- 0) se_fue (migración 46, SIN CAMBIOS)
  with candidatos as (
    select t.id,
           (select min(u.cuando)
              from public.ubicaciones_turno u
             where u.turno_id = t.id
               and u.precision_m < 200
               and coalesce(u.simulada, false) = false
               and u.cuando >= t.inicio + interval '7 hours'
               and public.metros_entre(t.geo_lat, t.geo_lng, u.lat, u.lng) > 1500
               and not exists (
                     select 1 from public.ubicaciones_turno v
                      where v.turno_id = t.id and v.cuando > u.cuando
                        and public.metros_entre(t.geo_lat, t.geo_lng, v.lat, v.lng) <= 500)
           ) as se_fue_en
      from public.turnos t
     where t.cerrado_en is null
       and t.geo_lat is not null
       and t.inicio < now() - interval '7 hours'
       and t.ultima_geo_lat is not null
       and public.metros_entre(t.geo_lat, t.geo_lng, t.ultima_geo_lat, t.ultima_geo_lng) > 1500
  )
  update public.turnos t
     set cerrado_en = c.se_fue_en,
         cierre_automatico = 'se_fue',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema: el guardia se fue de la instalación.'
    from candidatos c
   where t.id = c.id and c.se_fue_en is not null;
  get diagnostics v_se_fue = row_count;

  -- a) sin_senal: turno de más de 12 h, GPS callado hace más de 3 h y
  --    ninguna actividad en las últimas 3 h. Cierra a la última actividad o GPS.
  with act as (
    select t.id, r.ultimo_rastro
      from public.turnos t
     cross join lateral (
       select greatest(
         t.ultima_ubicacion_en,
         (select max(greatest(x.inicio, x.cerrada_en, x.creado_en)) from public.rondas x
           where x.guardia_id = t.guardia_id and x.creado_en >= t.inicio),
         (select max(m.marcado_en) from public.marcas_de_ronda m
            join public.rondas x on x.id = m.ronda_id
           where x.guardia_id = t.guardia_id and m.marcado_en >= t.inicio),
         (select max(greatest(mv.ocurrido_en, mv.creado_en)) from public.movimientos_acceso mv
           where mv.guardia_id = t.guardia_id and mv.creado_en >= t.inicio),
         (select max(greatest(p.recibido_en, p.entregado_en, p.creado_en)) from public.paquetes p
           where (p.guardia_receptor_id = t.guardia_id or p.guardia_entrega_id = t.guardia_id)
             and p.creado_en >= t.inicio),
         (select max(c.creado_en) from public.chat_mensajes c
           where c.autor_id = t.guardia_id and c.creado_en >= t.inicio),
         (select max(e.cuando) from public.eventos_rastreo e where e.turno_id = t.id)
       ) as ultimo_rastro
     ) r
     where t.cerrado_en is null
       and t.inicio < now() - interval '12 hours'
       and t.ultima_ubicacion_en is not null
       and t.ultima_ubicacion_en < now() - interval '3 hours'
  )
  update public.turnos t
     set cerrado_en = greatest(t.inicio, least(t.inicio + interval '14 hours', a.ultimo_rastro)),
         cierre_automatico = 'sin_senal',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema: el teléfono dejó de dar señal.'
    from act a
   where t.id = a.id
     and a.ultimo_rastro < now() - interval '3 hours';
  get diagnostics v_sin_senal = row_count;

  -- b) tiempo_maximo: más de 13 h abierto. Cierra a la última actividad o GPS,
  --    nunca antes de inicio+12 h ni después de inicio+14 h.
  with act as (
    select t.id, r.ultimo_rastro
      from public.turnos t
     cross join lateral (
       select greatest(
         t.ultima_ubicacion_en,
         (select max(greatest(x.inicio, x.cerrada_en, x.creado_en)) from public.rondas x
           where x.guardia_id = t.guardia_id and x.creado_en >= t.inicio),
         (select max(m.marcado_en) from public.marcas_de_ronda m
            join public.rondas x on x.id = m.ronda_id
           where x.guardia_id = t.guardia_id and m.marcado_en >= t.inicio),
         (select max(greatest(mv.ocurrido_en, mv.creado_en)) from public.movimientos_acceso mv
           where mv.guardia_id = t.guardia_id and mv.creado_en >= t.inicio),
         (select max(greatest(p.recibido_en, p.entregado_en, p.creado_en)) from public.paquetes p
           where (p.guardia_receptor_id = t.guardia_id or p.guardia_entrega_id = t.guardia_id)
             and p.creado_en >= t.inicio),
         (select max(c.creado_en) from public.chat_mensajes c
           where c.autor_id = t.guardia_id and c.creado_en >= t.inicio),
         (select max(e.cuando) from public.eventos_rastreo e where e.turno_id = t.id)
       ) as ultimo_rastro
     ) r
     where t.cerrado_en is null
       and t.inicio < now() - interval '13 hours'
  )
  update public.turnos t
     set cerrado_en = least(t.inicio + interval '14 hours',
                            greatest(t.inicio + interval '12 hours',
                                     coalesce(a.ultimo_rastro, t.inicio + interval '12 hours'))),
         cierre_automatico = 'tiempo_maximo',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema: pasó de 13 horas sin cerrar.'
    from act a
   where t.id = a.id;
  get diagnostics v_tiempo = row_count;

  return v_se_fue + v_sin_senal + v_tiempo;
end;
$function$;

revoke execute on function public.cerrar_turnos_olvidados() from public, anon, authenticated;
