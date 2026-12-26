-- ============================================================================
-- Tomass Seguridad — 57 · El cierre por "tiempo_maximo" respeta la actividad
--                          real del guardia (versión REDUCIDA)
-- ============================================================================
-- ✅ APLICADA en producción el 2026-12-26 (aprobado por Manuel). Respaldo de la función anterior: tomass/cierre-turnos/57-RESPALDO-funcion-vigente-antes-del-cambio.sql
--
-- PROBLEMA
--   El cierre por "tiempo_maximo" (turno abierto más de 13 h) cortaba SIEMPRE
--   a las 12 h (o al último GPS, con tope 12 h), aunque el guardia siguiera
--   trabajando después (rondas, ingresos, encomiendas, chat).
--   Dato: de 34 cierres 'tiempo_maximo' en 21 días, ~25 recortaban actividad
--   posterior a la hora de cierre.
--
-- QUÉ CAMBIA (solo el bloque tiempo_maximo de cerrar_turnos_olvidados)
--   tiempo_maximo (>13 h): cierra a
--       least(inicio + 14 h, greatest(inicio + 12 h, último rastro))
--   donde "último rastro" usa las MISMAS fuentes de actividad que ya usa la
--   función vigente en sin_senal: ultima_ubicacion_en, rondas.creado_en,
--   movimientos_acceso.creado_en, chat_mensajes.creado_en, paquetes.creado_en
--   y eventos_rastreo.cuando. Piso inicio+12 h, tope inicio+14 h.
--   Sin ningún rastro: inicio + 12 h (igual que hoy).
--
-- QUÉ NO CAMBIA (idéntico a producción, leído con pg_get_functiondef el
--   2026-12-26 en el proyecto ymgadpinqxqkjgxslftg)
--   · Bloque 'se_fue': idéntico.
--   · Bloque 'sin_senal': queda COMO ESTÁ EN PRODUCCIÓN (turno >12 h, GPS
--     callado >2 h y sin actividad >2 h; cierra a la última actividad con
--     tope inicio+12 h). Esa versión se aplicó a mano el 25-12 desde el
--     borrador 55; este archivo NO la modifica.
--   · Orden de evaluación: se_fue → sin_senal → tiempo_maximo.
--   · revoke execute, cron, relevo, cerrar_turno(), panel web, esquema.
--   OJO: los archivos 45/46 del repo NO son la función vigente; la vigente es
--   la de producción, que es la base de este archivo.
--
-- PARA DESHACERLO: volver a pegar la función vigente anterior. Guardarla ANTES
--   de aplicar con:
--   select pg_get_functiondef('public.cerrar_turnos_olvidados()'::regprocedure);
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

  with act as (
    select t.id,
           greatest(
             t.ultima_ubicacion_en,
             (select max(r.creado_en) from public.rondas r
               where r.guardia_id = t.guardia_id and r.creado_en >= t.inicio),
             (select max(mv.creado_en) from public.movimientos_acceso mv
               where mv.guardia_id = t.guardia_id and mv.creado_en >= t.inicio),
             (select max(m.creado_en) from public.chat_mensajes m
               where m.autor_id = t.guardia_id and m.creado_en >= t.inicio),
             (select max(p.creado_en) from public.paquetes p
               where (p.guardia_receptor_id = t.guardia_id or p.guardia_entrega_id = t.guardia_id)
                 and p.creado_en >= t.inicio),
             (select max(e.cuando) from public.eventos_rastreo e where e.turno_id = t.id)
           ) as ultimo_rastro
      from public.turnos t
     where t.cerrado_en is null
       and t.inicio < now() - interval '12 hours'
       and t.ultima_ubicacion_en is not null
       and t.ultima_ubicacion_en < now() - interval '2 hours'
  )
  update public.turnos t
     set cerrado_en = greatest(t.inicio, least(t.inicio + interval '12 hours', a.ultimo_rastro)),
         cierre_automatico = 'sin_senal',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema: el teléfono dejó de dar señal.'
    from act a
   where t.id = a.id
     and a.ultimo_rastro < now() - interval '2 hours';
  get diagnostics v_sin_senal = row_count;

  -- tiempo_maximo (ÚNICO bloque modificado): cierra a la última actividad o GPS,
  -- nunca antes de inicio+12 h ni después de inicio+14 h.
  with act as (
    select t.id,
           greatest(
             t.ultima_ubicacion_en,
             (select max(r.creado_en) from public.rondas r
               where r.guardia_id = t.guardia_id and r.creado_en >= t.inicio),
             (select max(mv.creado_en) from public.movimientos_acceso mv
               where mv.guardia_id = t.guardia_id and mv.creado_en >= t.inicio),
             (select max(m.creado_en) from public.chat_mensajes m
               where m.autor_id = t.guardia_id and m.creado_en >= t.inicio),
             (select max(p.creado_en) from public.paquetes p
               where (p.guardia_receptor_id = t.guardia_id or p.guardia_entrega_id = t.guardia_id)
                 and p.creado_en >= t.inicio),
             (select max(e.cuando) from public.eventos_rastreo e where e.turno_id = t.id)
           ) as ultimo_rastro
      from public.turnos t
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
