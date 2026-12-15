-- ============================================================================
-- Tomass Seguridad — 46 · El turno se cierra cuando el guardia se va
--                          de la instalación (el GPS lo ve a más de 1,5 km)
-- ============================================================================
-- ⏳ PENDIENTE: no aplicar hasta que Manuel lo apruebe.
--
-- PROBLEMA (2026-12-02): Franco Castillo (Colegio Alemán, turno 23:32→07:00)
--   no apretó "Terminar turno". A las 07:23 su teléfono ya estaba a 5,2 km
--   del colegio, pero la migración 45 solo lo cierra cuando el turno pasa de
--   10 h y lleva 2 h sin GPS, o pasa de 13 h. Para un turno de 7,5 h eso
--   lo deja "en turno" hasta 2,5 h de más.
--
-- REGLA NUEVA (se agrega al cron de cada 5 min de la migración 45):
--   Si el turno lleva 7 h o más, el último GPS está a más de 1.500 m de donde
--   abrió el turno, y no volvió a acercarse, se cierra a la hora del primer
--   GPS lejano (el momento en que se fue). Motivo: 'se_fue'.
--
-- Probado sobre los últimos 10 días (solo lectura): habría cerrado 6 turnos,
--   todos de guardias que ya se habían ido a casa. NO cierra a Nictor Moya
--   (salió a 6,2 h de turno y volvió), por eso el mínimo es 7 h.
--   En horas de turno normal, ningún guardia se aleja más de 650 m.
-- ============================================================================

alter table public.turnos drop constraint if exists turnos_cierre_automatico_check;
alter table public.turnos add constraint turnos_cierre_automatico_check
  check (cierre_automatico in ('relevo','sin_senal','tiempo_maximo','se_fue'));

create or replace function public.cerrar_turnos_olvidados()
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_sin_senal int;
  v_tiempo    int;
  v_se_fue    int;
begin
  -- 0) NUEVO: se fue de la instalación (GPS a más de 1,5 km) con 7 h o más.
  with candidatos as (
    select t.id,
           (select min(u.cuando)
              from public.ubicaciones_turno u
             where u.turno_id = t.id
               and u.precision_m < 200
               and coalesce(u.simulada, false) = false
               and u.cuando >= t.inicio + interval '7 hours'
               and public.metros_entre(t.geo_lat, t.geo_lng, u.lat, u.lng) > 1500
               and not exists (            -- después no volvió a acercarse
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

  -- a) Más de 10 h de turno y el teléfono no manda GPS hace 2 h. (igual que 45)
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

  -- b) Más de 13 h abierto. (igual que 45)
  update public.turnos t
     set cerrado_en = greatest(t.inicio, least(t.inicio + interval '12 hours',
                        coalesce(t.ultima_ubicacion_en, t.inicio + interval '12 hours'))),
         cierre_automatico = 'tiempo_maximo',
         notas_entrega = coalesce(nullif(trim(t.notas_entrega), '') || ' | ', '')
                         || 'Cerrado por el sistema: pasó de 13 horas sin cerrar.'
   where t.cerrado_en is null
     and t.inicio < now() - interval '13 hours';
  get diagnostics v_tiempo = row_count;

  return v_se_fue + v_sin_senal + v_tiempo;
end;
$$;

revoke execute on function public.cerrar_turnos_olvidados() from public, anon, authenticated;

-- PARA DESHACERLO: volver a pegar la sección 3 de la migración 45.
