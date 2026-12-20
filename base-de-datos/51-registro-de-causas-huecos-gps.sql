-- ============================================================================
-- Tomass Seguridad — Registro de por qué se corta el GPS del guardia
-- ============================================================================
-- PROBLEMA
--   Hay turnos donde el teléfono manda su posición cada 3 min y otros donde
--   pasa 1 a 2 horas sin mandar nada. Hoy no queda registrado POR QUÉ: si el
--   guardia dejó la app en segundo plano, si Android la cerró, si se cayó el
--   internet, si apagó la ubicación, o si la app descartó posiciones por mala
--   precisión (garita cerrada).
--
-- QUÉ HACE ESTA MIGRACIÓN
--   1. Tabla eventos_rastreo: pocas filas por turno (eventos, no posiciones).
--   2. registrar_eventos_rastreo(jsonb): la app del guardia la llama.
--   3. web_eventos_rastreo_turno(uuid): el panel web la lee para explicar
--      cada hueco en el PDF del recorrido.
--
-- SEGURIDAD (igual que ubicaciones_turno)
--   RLS activado y sin policies: nadie toca la tabla directo. Se escribe solo
--   por la RPC del guardia (su turno abierto) y se lee solo por la RPC del
--   panel (admin o mandante de esa instalación).
-- ============================================================================

create table if not exists public.eventos_rastreo (
  id         uuid        primary key default gen_random_uuid(),
  turno_id   uuid        not null references public.turnos(id) on delete cascade,
  guardia_id uuid        not null references public.usuarios(id) on delete cascade,
  cuando     timestamptz not null,
  tipo       text        not null,
  detalle    jsonb       not null default '{}'::jsonb
);

create index if not exists idx_eventos_rastreo_turno_cuando
  on public.eventos_rastreo (turno_id, cuando);

-- Si la app reenvía un lote que ya había llegado (se cayó la respuesta), el
-- mismo evento (mismo turno, tipo y hora) no se guarda dos veces.
create unique index if not exists uq_eventos_rastreo_turno_tipo_cuando
  on public.eventos_rastreo (turno_id, tipo, cuando);

alter table public.eventos_rastreo enable row level security;

-- ----------------------------------------------------------------------------
-- Escritura: la app del guardia
-- ----------------------------------------------------------------------------
create or replace function public.registrar_eventos_rastreo(p_eventos jsonb)
returns void
language plpgsql security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_guardia_id uuid := auth.uid();
  v_turno      record;
  e            jsonb;
  v_cuando     timestamptz;
  v_n          int := 0;
  v_tipos constant text[] := array[
    'inicio_rastreo', 'segundo_plano', 'primer_plano',
    'fix_descartado_precision', 'fix_descartado_viejo',
    'stream_reabierto', 'sin_posicion',
    'sin_red', 'red_recuperada',
    'ubicacion_apagada', 'ubicacion_encendida'];
begin
  if v_guardia_id is null then
    raise exception 'Sin sesión activa.' using errcode = 'insufficient_privilege';
  end if;
  if p_eventos is null or jsonb_typeof(p_eventos) <> 'array' then
    return;
  end if;

  select id, inicio into v_turno
    from public.turnos
   where guardia_id = v_guardia_id and cerrado_en is null;
  if v_turno.id is null then
    return;
  end if;

  for e in select * from jsonb_array_elements(p_eventos) loop
    exit when v_n >= 100;
    continue when (e->>'tipo') is null or not ((e->>'tipo') = any (v_tipos));
    begin
      v_cuando := (e->>'cuando')::timestamptz;
    exception when others then
      v_cuando := now();
    end;
    -- La hora del teléfono solo vale si cae dentro del turno: lo anterior al
    -- inicio se deja en el inicio y lo del futuro se deja en "ahora".
    if v_cuando < v_turno.inicio then
      v_cuando := v_turno.inicio;
    elsif v_cuando > now() + interval '5 minutes' then
      v_cuando := now();
    end if;
    insert into public.eventos_rastreo (turno_id, guardia_id, cuando, tipo, detalle)
    values (v_turno.id, v_guardia_id, v_cuando, e->>'tipo',
            case when jsonb_typeof(e->'detalle') = 'object'
                 then e->'detalle' else '{}'::jsonb end)
    on conflict (turno_id, tipo, cuando) do nothing;
    v_n := v_n + 1;
  end loop;
end;
$$;

revoke all on function public.registrar_eventos_rastreo(jsonb) from public, anon;
grant execute on function public.registrar_eventos_rastreo(jsonb) to authenticated;

-- ----------------------------------------------------------------------------
-- Lectura: el panel web
-- ----------------------------------------------------------------------------
create or replace function public.web_eventos_rastreo_turno(p_turno_id uuid)
returns table(tipo text, cuando timestamptz, detalle jsonb)
language sql stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select e.tipo, e.cuando, e.detalle
    from public.eventos_rastreo e
    join public.turnos t on t.id = e.turno_id
   where e.turno_id = p_turno_id
     and public.es_admin_o_mandante()
     and t.condominio_id in (select id from public.mis_instalaciones())
   order by e.cuando;
$function$;

revoke execute on function public.web_eventos_rastreo_turno(uuid) from public, anon;
grant  execute on function public.web_eventos_rastreo_turno(uuid) to authenticated;

-- Prueba rápida (como admin, con un turno real):
--   select * from public.web_eventos_rastreo_turno('<id del turno>');

-- ============================================================================
-- VERSIÓN DE LA APP EN CADA TELÉFONO
-- ============================================================================
-- Cada guardia manda, al abrir la app, qué APK tiene instalado (el número que
-- aparece en "APK #155" de GitHub), el modelo y la versión de Android. Se
-- guarda lo último que informó. El panel lo lista en Informes → Versión de la
-- app por guardia.
-- ============================================================================

alter table public.usuarios
  add column if not exists app_apk       text,
  add column if not exists app_modelo    text,
  add column if not exists app_sistema   text,
  add column if not exists app_visto_en  timestamptz;

create or replace function public.registrar_version_app(
  p_apk text, p_modelo text, p_sistema text)
returns void
language plpgsql security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  if auth.uid() is null then
    raise exception 'Sin sesión activa.' using errcode = 'insufficient_privilege';
  end if;
  update public.usuarios
     set app_apk      = left(p_apk, 20),
         app_modelo   = left(p_modelo, 80),
         app_sistema  = left(p_sistema, 40),
         app_visto_en = now()
   where id = auth.uid();
end;
$$;

revoke all on function public.registrar_version_app(text, text, text) from public, anon;
grant execute on function public.registrar_version_app(text, text, text) to authenticated;

-- Panel: guardias que han trabajado en mis instalaciones y su versión.
create or replace function public.web_versiones_de_app()
returns table(guardia_id uuid, guardia_nombre text, apk text, modelo text,
              sistema text, visto_en timestamptz)
language sql stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  select u.id, u.nombre_completo::text, u.app_apk, u.app_modelo,
         u.app_sistema, u.app_visto_en
    from public.usuarios u
   where public.es_admin_o_mandante()
     and u.rol = 'guardia'
     and exists (select 1 from public.turnos t
                  where t.guardia_id = u.id
                    and t.condominio_id in (select id from public.mis_instalaciones())
                    and t.inicio > now() - interval '60 days')
   order by u.nombre_completo;
$function$;

revoke execute on function public.web_versiones_de_app() from public, anon;
grant  execute on function public.web_versiones_de_app() to authenticated;
