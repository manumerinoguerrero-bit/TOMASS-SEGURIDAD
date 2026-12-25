-- ============================================================================
-- Tomass Seguridad — 55 · El cierre automático "sin señal" respeta los turnos de 12 h
-- ============================================================================
-- ⏳ PREPARADA, NO APLICADA EN EL SERVIDOR. Falta el sí de Manuel.
--
-- PROBLEMA (25-12-2026)
--   El turno de Oscar Ponce (07:38) quedó "Cerrado por el sistema: el teléfono
--   dejó de dar señal" con hora de cierre 12:56, a las 5 h de empezar. La app
--   fue matada por Android a las 12:56 (sin GPS) y la regla "a)" de
--   cerrar_turnos_olvidados cerró el turno horas después, hacia atrás.
--   Los guardias hacen turnos de 12 h; un guardia sin señal o con la app
--   dormida puede seguir en su puesto.
--
-- QUÉ CAMBIA (solo la regla a "sin_senal"; "se_fue" y "tiempo_maximo" iguales)
--   · Hay que haber cumplido un turno completo: más de 12 h (antes 10 h).
--   · Sin GPS hace más de 2 h (igual que antes).
--   · NUEVO: y el guardia no registró nada en las últimas 2 h (ingreso, ronda, mensaje
--     de chat, paquete, evento del rastreo). Se mira la hora en que el
--     SERVIDOR recibió el registro, así que lo que se mandó tarde desde la
--     cola sin conexión también cuenta como actividad.
--   · La hora de cierre es el último rastro real (GPS o actividad), sin pasar
--     de las 12 h de turno.
--
-- Para volver atrás basta con volver a correr la función de la migración 45/
-- la versión anterior (umbral 10 h y sin mirar actividad).
-- ============================================================================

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
  -- 0) Se fue de la instalación (GPS a más de 1,5 km) con 7 h o más. (sin cambios)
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

  -- a) NUEVO: turno de más de 12 h, sin GPS hace 2 h y sin nada registrado
  --    por el guardia en las últimas 2 h.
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

  -- b) Más de 13 h abierto. (sin cambios)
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
