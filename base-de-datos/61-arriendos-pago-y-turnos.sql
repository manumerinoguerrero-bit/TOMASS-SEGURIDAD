-- ============================================================================
-- Tomass Seguridad — 61 · Arriendos: marca de pago del uso y turnos del reglamento
-- ============================================================================
-- EL PEDIDO (Manuel, 27/12/2026)
--
--   1. PAGO DEL USO ($15.000 por turno, quincho y sala multiuso). Se paga a la
--      ADMINISTRACIÓN (por transferencia), no al guardia. La administración
--      lo marca como "pagado" desde el panel. Es solo una marca de control:
--      NUNCA bloquea la entrega ni la devolución del espacio.
--
--   2. TURNOS DEL REGLAMENTO DE MILAGROS, solo para tipo 'quincho' y
--      'sala_multiuso' (piscina y sala cowork quedan como estaban):
--        · martes, miércoles, jueves y domingo: 10:00–15:00 y 16:00–22:00
--        · viernes, sábado y víspera de festivo: 10:00–15:00 y 16:00–24:00
--        · lunes: sin reservas
--      Una reserva debe caber COMPLETA dentro de UN turno (no cruza la pausa
--      15:00–16:00). El día de la semana se toma en hora de Chile
--      (America/Santiago). La víspera de festivo no se puede calcular sola:
--      la administración la marca al reservar (parámetro p_vispera).
--
-- QUÉ HACE (solo agrega; no toca datos existentes ni otras funciones)
--
--   * arriendos.pagado_en (timestamptz) y arriendos.pagado_por (uuid).
--   * arriendo_marcar_pagado(p_id, p_pagado): solo administrador de la
--     instalación (arriendo_es_admin); no en reservas canceladas; solo en
--     quincho y sala multiuso.
--   * arriendos_listar: agrega la columna pagado_en al final. Cambia el tipo
--     de retorno, por eso se borra con la firma exacta y se vuelve a crear
--     COMPLETA con los mismos permisos.
--   * arriendo_crear: nuevo parámetro p_vispera boolean default false (6
--     parámetros). Se borra la firma de 5 y se crea la de 6, conservando
--     todas las validaciones de la 59 (mismo día, horario del espacio,
--     terminar a las 24:00, mensaje "Ese horario ya está reservado para …").
--
-- SUPUESTOS
--
--   * No hay en la base una columna que diga qué espacios cobran uso, así
--     que "cobra" = tipo 'quincho' o 'sala_multiuso'.
--   * Una víspera de festivo marcada habilita los turnos de víspera incluso
--     un lunes (el lunes sin marcar sigue sin reservas).
--   * Las reservas que ya existen no se revisan contra los turnos; solo las
--     nuevas.
--
-- Es seguro correrlo más de una vez, DESPUÉS de la 58, 59 y 60. Si se vuelven
-- a correr la 58 o la 59 después de esta, correr de nuevo la 61 (ellas
-- recrean la firma antigua de 5 parámetros y la 61 la vuelve a borrar).
-- CÓMO APLICARLO: pegar este archivo completo en Supabase > SQL Editor del
-- proyecto "condoaccess-pro" (organización "mmg seguridad") y Run.
-- ============================================================================


-- ============================================================================
-- 1 · PAGO DEL USO
-- ============================================================================
alter table public.arriendos add column if not exists pagado_en  timestamptz;
alter table public.arriendos add column if not exists pagado_por uuid
  references public.usuarios(id) on delete set null;

-- Marca o quita el pago. Solo administrador de la instalación.
create or replace function public.arriendo_marcar_pagado(
  p_id      uuid,
  p_pagado  boolean
) returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_a    public.arriendos%rowtype;
  v_tipo text;
begin
  if p_pagado is null then
    raise exception 'Indica si el arriendo está pagado o no.';
  end if;
  select * into v_a from public.arriendos where id = p_id for update;
  if v_a.id is null then
    raise exception 'El arriendo no existe.';
  end if;
  if not public.arriendo_es_admin(v_a.instalacion_id) then
    raise exception 'Solo el administrador de la instalación puede marcar el pago.';
  end if;
  if v_a.estado = 'cancelado' then
    raise exception 'Una reserva cancelada no se marca como pagada.';
  end if;
  select e.tipo into v_tipo from public.espacios_comunes e where e.id = v_a.espacio_id;
  if v_tipo not in ('quincho','sala_multiuso') then
    raise exception 'Este espacio no cobra uso.';
  end if;

  if p_pagado then
    -- Si ya estaba pagado se conserva la fecha y quién lo marcó.
    update public.arriendos
       set pagado_en  = coalesce(pagado_en, now()),
           pagado_por = case when pagado_en is null then auth.uid() else pagado_por end
     where id = p_id;
  else
    update public.arriendos set pagado_en = null, pagado_por = null where id = p_id;
  end if;
end $$;

revoke all on function public.arriendo_marcar_pagado(uuid, boolean) from public, anon;
grant execute on function public.arriendo_marcar_pagado(uuid, boolean) to authenticated;


-- ============================================================================
-- 2 · arriendos_listar con pagado_en (cambia el tipo de retorno)
-- ============================================================================
drop function if exists public.arriendos_listar(uuid, timestamptz, timestamptz, uuid);

create function public.arriendos_listar(
  p_instalacion uuid default null,
  p_desde       timestamptz default null,
  p_hasta       timestamptz default null,
  p_espacio     uuid default null
) returns table(
  id uuid, instalacion_id uuid, instalacion_nombre text,
  espacio_id uuid, espacio_nombre text, espacio_tipo text, requiere_garantia boolean,
  residente_nombre text, depto text, inicio timestamptz, termino timestamptz, estado text,
  garantia_monto integer, descuento_monto integer, descuento_motivo text,
  devolucion_monto integer,
  entrega_guardia text, entrega_en timestamptz, entrega_nota text,
  devolucion_guardia text, devolucion_en timestamptz,
  garantia_foto_ruta text, entrega_firma_ruta text,
  devolucion_foto_ruta text, devolucion_firma_ruta text,
  fotos_entrada integer, fotos_salida integer,
  creado_por_nombre text, creado_en timestamptz,
  pagado_en timestamptz
)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select
    a.id, a.instalacion_id, c.nombre,
    a.espacio_id, e.nombre, e.tipo, e.requiere_garantia,
    a.residente_nombre, a.depto, a.inicio, a.termino, a.estado,
    a.garantia_monto, a.descuento_monto, a.descuento_motivo,
    a.devolucion_monto,
    ge.nombre_completo, a.entrega_en, a.entrega_nota,
    gd.nombre_completo, a.devolucion_en,
    a.garantia_foto_ruta, a.entrega_firma_ruta,
    a.devolucion_foto_ruta, a.devolucion_firma_ruta,
    (select count(*)::int from public.arriendo_fotos f
      where f.arriendo_id = a.id and f.momento = 'entrada'),
    (select count(*)::int from public.arriendo_fotos f
      where f.arriendo_id = a.id and f.momento = 'salida'),
    cp.nombre_completo, a.creado_en,
    a.pagado_en
  from public.arriendos a
  join public.espacios_comunes e on e.id = a.espacio_id
  join public.condominios c      on c.id = a.instalacion_id
  left join public.usuarios ge   on ge.id = a.entrega_guardia_id
  left join public.usuarios gd   on gd.id = a.devolucion_guardia_id
  left join public.usuarios cp   on cp.id = a.creado_por
  where a.instalacion_id in (select i.id from public.mis_instalaciones() i)
    and exists (
      select 1 from public.usuarios u
       where u.id = auth.uid() and u.estado = 'activo'
         and u.rol in ('administrador','guardia','mandante'))
    and (p_instalacion is null or a.instalacion_id = p_instalacion)
    and (p_espacio is null or a.espacio_id = p_espacio)
    and a.inicio  < coalesce(p_hasta, 'infinity'::timestamptz)
    and a.termino > coalesce(p_desde, '-infinity'::timestamptz)
  order by a.inicio desc
  limit 5000;
$$;

revoke all on function public.arriendos_listar(uuid, timestamptz, timestamptz, uuid) from public, anon;
grant execute on function public.arriendos_listar(uuid, timestamptz, timestamptz, uuid) to authenticated;


-- ============================================================================
-- 3 · arriendo_crear con turnos y víspera de festivo
-- ============================================================================
drop function if exists public.arriendo_crear(uuid, text, text, timestamptz, timestamptz);
drop function if exists public.arriendo_crear(uuid, text, text, timestamptz, timestamptz, boolean);

create function public.arriendo_crear(
  p_espacio   uuid,
  p_residente text,
  p_depto     text,
  p_inicio    timestamptz,
  p_termino   timestamptz,
  p_vispera   boolean default false
) returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_esp    public.espacios_comunes%rowtype;
  v_id     uuid;
  v_ini    timestamp;
  v_fin    timestamp;
  v_fin_h  time;
  v_dow    integer;
  v_i      interval;   -- hora de inicio como intervalo desde las 00:00
  v_f      interval;   -- hora de término (24:00 = medianoche del día siguiente)
  v_largo  boolean;
  v_t2     interval;
begin
  select * into v_esp from public.espacios_comunes where id = p_espacio;
  if v_esp.id is null then
    raise exception 'El espacio no existe.';
  end if;
  if not public.arriendo_es_admin(v_esp.instalacion_id) then
    raise exception 'Solo el administrador de la instalación puede reservar.';
  end if;
  if not v_esp.activo then
    raise exception 'Este espacio no está disponible para arriendo.';
  end if;
  if btrim(coalesce(p_residente, '')) = '' then
    raise exception 'Falta el nombre del residente.';
  end if;
  if p_inicio is null or p_termino is null or p_termino <= p_inicio then
    raise exception 'El horario de la reserva no es válido.';
  end if;

  v_ini := p_inicio  at time zone 'America/Santiago';
  v_fin := p_termino at time zone 'America/Santiago';

  -- Terminar justo a medianoche (24:00) del mismo día de inicio es válido.
  if v_fin::time = '00:00' and v_fin::date = v_ini::date + 1 then
    v_fin_h := '23:59:59';
  else
    if v_ini::date <> v_fin::date then
      raise exception 'La reserva debe empezar y terminar el mismo día.';
    end if;
    v_fin_h := v_fin::time;
  end if;

  -- Turnos del reglamento (solo quincho y sala multiuso).
  if v_esp.tipo in ('quincho','sala_multiuso') then
    v_dow := extract(isodow from v_ini::date)::int;      -- 1 = lunes … 7 = domingo
    if v_dow = 1 and not coalesce(p_vispera, false) then
      raise exception 'El lunes no se arrienda %.',
        case when v_esp.tipo = 'quincho' then 'el quincho' else 'la sala multiuso' end;
    end if;
    v_largo := coalesce(p_vispera, false) or v_dow in (5, 6);   -- vie, sáb, víspera
    v_t2 := case when v_largo then interval '24 hours' else interval '22 hours' end;
    v_i := v_ini::time - time '00:00';
    v_f := v_fin - v_ini::date::timestamp;
    if not ((v_i >= interval '10 hours' and v_f <= interval '15 hours')
         or (v_i >= interval '16 hours' and v_f <= v_t2)) then
      raise exception 'Los turnos de % ese día son 10:00–15:00 y 16:00–%. La reserva debe quedar completa dentro de un turno.',
        v_esp.nombre, case when v_largo then '24:00' else '22:00' end;
    end if;
  end if;

  if v_ini::time < v_esp.hora_desde or v_fin_h > v_esp.hora_hasta then
    raise exception 'El horario de % es de % a %.',
      v_esp.nombre, to_char(v_esp.hora_desde, 'HH24:MI'),
      case when v_esp.hora_hasta >= '23:59' then '24:00' else to_char(v_esp.hora_hasta, 'HH24:MI') end;
  end if;

  begin
    insert into public.arriendos
      (espacio_id, instalacion_id, residente_nombre, depto, inicio, termino, creado_por)
    values
      (v_esp.id, v_esp.instalacion_id, btrim(p_residente),
       nullif(btrim(coalesce(p_depto, '')), ''), p_inicio, p_termino, auth.uid())
    returning id into v_id;
  exception when exclusion_violation then
    raise exception 'Ese horario ya está reservado para %.', v_esp.nombre;
  end;

  return v_id;
end $$;

revoke all on function public.arriendo_crear(uuid, text, text, timestamptz, timestamptz, boolean) from public, anon;
grant execute on function public.arriendo_crear(uuid, text, text, timestamptz, timestamptz, boolean) to authenticated;


-- ============================================================================
-- 4 · REVISIÓN (desde el SQL Editor no hay usuario del panel: 0 filas, sin error)
-- ============================================================================
-- select column_name from information_schema.columns
--  where table_name = 'arriendos' and column_name in ('pagado_en','pagado_por');   -- 2 filas
-- select pg_get_function_identity_arguments(p.oid) from pg_proc p
--  where p.proname = 'arriendo_crear';          -- solo la de 6 parámetros
-- select * from public.arriendos_listar(null, now() - interval '30 days', now() + interval '60 days');

-- ============================================================================
-- FIN DEL ARCHIVO 61
-- ============================================================================
