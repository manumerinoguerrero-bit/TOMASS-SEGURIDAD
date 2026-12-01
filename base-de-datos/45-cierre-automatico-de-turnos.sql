-- ============================================================================
-- Tomass Seguridad — 45 · Los turnos se cierran solos cuando el guardia
--                          se va sin apretar "Terminar turno"
-- ============================================================================
-- ✅ APLICADO EN EL SERVIDOR el 2026-12-01 (aprobado por Manuel, ejecutado en el Editor SQL).
--
-- PROBLEMA (reportado por Manuel el 2026-12-01)
--   Los guardias terminan su turno real pero no aprietan "Terminar turno".
--   En el panel siguen apareciendo "en turno" horas después.
--   La migración 16 ya tenía un cierre a las 12 h dentro de
--   expirar_registros_vencidos(), pero NUNCA se programó una tarea que la
--   ejecute: en los 30 días previos, 0 turnos se cerraron solos, 44 de 292
--   duraron más de 13 h y 16 más de 24 h.
--
-- QUÉ HACE ESTE ARCHIVO
--   1) Columna turnos.cierre_automatico: queda NULL si el guardia cerró él
--      mismo, o dice por qué lo cerró el sistema:
--        'relevo'        — entró el guardia siguiente a la misma instalación
--        'sin_senal'     — el teléfono dejó de mandar GPS hace 2 h
--        'tiempo_maximo' — el turno pasó de 13 h
--   2) CIERRE POR RELEVO: cuando un guardia abre turno, se cierra el turno
--      de otro guardia en la misma instalación si empezó hace 10 h o más
--      Y además su teléfono ya no está ahí (GPS a más de 500 m del que
--      entra, o sin GPS hace más de 30 min). Así no se cierra a un
--      compañero que trabaja en paralelo (los colegios tienen varios).
--   3) CIERRE AUTOMÁTICO cada 5 minutos (pg_cron):
--        · turno de más de 10 h y sin GPS hace más de 2 h  → se cierra a la
--          hora del último GPS.
--        · turno de más de 13 h                           → se cierra a las
--          12 h de iniciado (o al último GPS si fue antes).
--      La hora de cierre nunca se infla: es la del último rastro real.
--   4) cerrar_turno() ya no da error si el sistema le cerró el turno al
--      guardia: devuelve ese turno y guarda sus notas de entrega.
--   5) web_turnos_del_condominio devuelve cierre_automatico para que el
--      panel muestre "Cerrado por el sistema".
--
-- No requiere APK nuevo: todo es base de datos y panel web.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1) Columna que dice si el sistema cerró el turno y por qué
-- ----------------------------------------------------------------------------
alter table public.turnos
  add column if not exists cierre_automatico text
  check (cierre_automatico in ('relevo','sin_senal','tiempo_maximo'));

comment on column public.turnos.cierre_automatico is
  'NULL = lo cerró el guardia. Si no, por qué lo cerró el sistema: relevo, sin_senal o tiempo_maximo (migración 45)';


-- ----------------------------------------------------------------------------
-- 2) Cierre por relevo
-- ----------------------------------------------------------------------------
create or replace function public.cerrar_turno_anterior_por_relevo()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  update public.turnos t
     set cerrado_en = case
                        -- GPS reciente: se fue justo cuando llegó el relevo
                        when t.ultima_ubicacion_en >= new.inicio - interval '30 minutes'
                          then greatest(t.inicio, new.inicio)
                        -- GPS viejo: se cierra cuando dejó de dar señal
                        else greatest(t.inicio, least(new.inicio,
                               coalesce(t.ultima_ubicacion_en, new.inicio)))
                      end,
         cierre_automatico = 'relevo',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema al entrar el relevo.'
   where t.condominio_id = new.condominio_id
     and t.guardia_id   <> new.guardia_id
     and t.cerrado_en is null
     and t.inicio <= new.inicio - interval '10 hours'
     and (
           t.ultima_ubicacion_en is null
        or t.ultima_ubicacion_en < new.inicio - interval '30 minutes'
        or public.metros_entre(
             coalesce(new.geo_lat, t.geo_lat), coalesce(new.geo_lng, t.geo_lng),
             t.ultima_geo_lat, t.ultima_geo_lng) > 500
     );
  return null;
end;
$$;

revoke execute on function public.cerrar_turno_anterior_por_relevo() from public, anon, authenticated;

drop trigger if exists tr_turnos_relevo on public.turnos;
create trigger tr_turnos_relevo
  after insert on public.turnos
  for each row execute function public.cerrar_turno_anterior_por_relevo();


-- ----------------------------------------------------------------------------
-- 3) Cierre automático (lo corre pg_cron cada 5 minutos)
-- ----------------------------------------------------------------------------
create or replace function public.cerrar_turnos_olvidados()
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_sin_senal int;
  v_tiempo    int;
begin
  -- a) Más de 10 h de turno y el teléfono no manda GPS hace 2 h.
  update public.turnos t
     set cerrado_en = greatest(t.inicio, t.ultima_ubicacion_en),
         cierre_automatico = 'sin_senal',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema: el teléfono dejó de dar señal.'
   where t.cerrado_en is null
     and t.inicio < now() - interval '10 hours'
     and t.ultima_ubicacion_en is not null
     and t.ultima_ubicacion_en < now() - interval '2 hours';
  get diagnostics v_sin_senal = row_count;

  -- b) Más de 13 h abierto: se cierra a las 12 h (o antes, si el GPS
  --    se cortó antes).
  update public.turnos t
     set cerrado_en = greatest(t.inicio, least(t.inicio + interval '12 hours',
                        coalesce(t.ultima_ubicacion_en, t.inicio + interval '12 hours'))),
         cierre_automatico = 'tiempo_maximo',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema: pasó de 13 horas sin cerrar.'
   where t.cerrado_en is null
     and t.inicio < now() - interval '13 hours';
  get diagnostics v_tiempo = row_count;

  return v_sin_senal + v_tiempo;
end;
$$;

revoke execute on function public.cerrar_turnos_olvidados() from public, anon, authenticated;

-- La regla vieja de 12 h de la migración 16 se reemplaza por la nueva, para
-- que no haya dos reglas distintas si alguien llama a esta función.
create or replace function public.expirar_registros_vencidos()
returns table(
  solicitudes_expiradas integer,
  visitas_expiradas integer,
  rondas_auto_cerradas integer,
  turnos_auto_cerrados integer
)
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_sol int;
  v_vis int;
  v_ron int;
  v_tur int;
begin
  update public.solicitudes_vehiculares
     set estado = 'expirada', resuelto_en = now()
   where estado = 'pendiente' and expira_en <= now();
  get diagnostics v_sol = row_count;

  update public.visitas set estado = 'expirada'
   where estado in ('activa','aprobada','esperando_aprobacion')
     and valido_hasta <= now();
  get diagnostics v_vis = row_count;

  with rondas_zombis as (
    select r.id,
           coalesce(
             (select max(m.marcado_en) from public.marcas_de_ronda m
              where m.ronda_id = r.id),
             r.inicio + interval '30 minutes'
           ) as cierre_calculado
      from public.rondas r
     where r.cerrada_en is null
       and r.inicio < now() - interval '24 hours'
  )
  update public.rondas r
     set cerrada_en = rz.cierre_calculado,
         notas = coalesce(nullif(trim(r.notas), '') || ' | ', '')
                 || 'Auto-cerrada por el sistema (inactividad > 24h).'
    from rondas_zombis rz
   where r.id = rz.id;
  get diagnostics v_ron = row_count;

  v_tur := public.cerrar_turnos_olvidados();

  return query select v_sol, v_vis, v_ron, v_tur;
end;
$function$;

-- La tarea programada que faltaba. Solo cierra turnos (no toca visitas ni
-- solicitudes, que siguen como estaban).
select cron.unschedule('cerrar-turnos-olvidados')
 where exists (select 1 from cron.job where jobname = 'cerrar-turnos-olvidados');
select cron.schedule('cerrar-turnos-olvidados', '*/5 * * * *',
                     'select public.cerrar_turnos_olvidados();');


-- ----------------------------------------------------------------------------
-- 4) "Terminar turno" no da error si el sistema ya lo cerró
-- ----------------------------------------------------------------------------
create or replace function public.cerrar_turno(p_notas text default null)
returns uuid
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
declare v_turno uuid;
begin
  select id into v_turno from public.turnos
   where guardia_id = auth.uid() and cerrado_en is null
   order by inicio desc limit 1;

  if v_turno is null then
    -- ¿Se lo cerró el sistema en las últimas 24 h? Entonces no es un error:
    -- devolvemos ese turno y guardamos las notas que escribió el guardia.
    select id into v_turno from public.turnos
     where guardia_id = auth.uid()
       and cierre_automatico is not null
       and cerrado_en > now() - interval '24 hours'
     order by cerrado_en desc limit 1;

    if v_turno is null then
      raise exception 'No tenés ningún turno abierto.';
    end if;

    if nullif(trim(p_notas), '') is not null then
      perform public._agregar_notas_a_turno_cerrado(v_turno, p_notas);
    end if;
    return v_turno;
  end if;

  update public.turnos
     set cerrado_en = now(), cerrado_por = auth.uid(), notas_entrega = p_notas
   where id = v_turno;

  return v_turno;
end; $function$;

-- Un turno cerrado no lo puede tocar el guardia (lo impide proteger_turno),
-- así que las notas se agregan con esta ayudante que corre como dueño.
create or replace function public._agregar_notas_a_turno_cerrado(p_turno uuid, p_notas text)
returns void
language sql
security definer
set search_path to 'public', 'pg_temp'
as $$
  update public.turnos
     set notas_entrega = trim(p_notas) || ' | ' || coalesce(notas_entrega, '')
   where id = p_turno
     and guardia_id = auth.uid()
     and cierre_automatico is not null;
$$;

revoke execute on function public._agregar_notas_a_turno_cerrado(uuid, text) from public, anon;
grant  execute on function public._agregar_notas_a_turno_cerrado(uuid, text) to authenticated;


-- ----------------------------------------------------------------------------
-- 5) El panel web sabe qué turnos cerró el sistema
-- ----------------------------------------------------------------------------
drop function if exists public.web_turnos_del_condominio(uuid, timestamptz, timestamptz);

create function public.web_turnos_del_condominio(
  p_condominio_id uuid, p_desde timestamptz, p_hasta timestamptz)
returns table(id uuid, guardia_id uuid, guardia_nombre text, garita text,
              inicio timestamptz, cerrado_en timestamptz, minutos integer,
              geo_lat numeric, geo_lng numeric, marcas_ronda integer,
              movimientos_acceso integer, cierre_automatico text)
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  SELECT t.id, t.guardia_id, u.nombre_completo::text,
         COALESCE(pa.nombre, 'cubre todo')::text,
         t.inicio, t.cerrado_en,
         (EXTRACT(EPOCH FROM (COALESCE(t.cerrado_en, NOW()) - t.inicio)) / 60)::int,
         t.geo_lat, t.geo_lng,
         (SELECT COUNT(*)::int FROM public.marcas_de_ronda m
            JOIN public.rondas r ON r.id = m.ronda_id
           WHERE r.turno_id = t.id),
         (SELECT COUNT(*)::int FROM public.movimientos_acceso ma
           WHERE ma.turno_id = t.id),
         t.cierre_automatico
  FROM public.turnos t
  JOIN public.usuarios u ON u.id = t.guardia_id
  LEFT JOIN public.puntos_acceso pa ON pa.id = t.punto_acceso_id
  WHERE t.condominio_id = p_condominio_id
    AND public.es_admin_o_mandante()
    AND p_condominio_id IN (SELECT id FROM public.mis_instalaciones())
    AND t.inicio >= p_desde AND t.inicio <= p_hasta
  ORDER BY t.inicio DESC;
$function$;

revoke execute on function public.web_turnos_del_condominio(uuid, timestamptz, timestamptz) from public, anon;
grant  execute on function public.web_turnos_del_condominio(uuid, timestamptz, timestamptz) to authenticated;


-- ============================================================================
-- PARA DESHACERLO
--   select cron.unschedule('cerrar-turnos-olvidados');
--   drop trigger if exists tr_turnos_relevo on public.turnos;
--   (las funciones nuevas pueden quedar; la columna no estorba)
-- ============================================================================
