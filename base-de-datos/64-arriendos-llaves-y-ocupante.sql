-- ============================================================================
-- Tomass Seguridad — 64 · Arriendos: OCUPANTE y CONSTANCIA DE LLAVES
-- ============================================================================
-- Procedimiento (Manuel): el residente se registra; en la garita se registra la
-- PERSONA QUE OCUPARÁ el espacio, se recibe la garantía (foto del dinero) y se
-- entregan las llaves. Al terminar, el guardia lo acompaña a revisar, se
-- devuelven las llaves y la garantía.
--
-- FIRMA: al DEJAR la garantía solo se saca la foto del dinero, SIN firma
-- (arriendo_entregar_v2 acepta p_firma_ruta null). La ÚNICA firma es la del
-- residente al FINAL, en conformidad con la devolución (arriendo_devolver_v2
-- la exige cuando la garantía es mayor que 0; piscina y cowork no la piden).
--
-- ADITIVA y COMPATIBLE: columnas nuevas (nulas en arriendos antiguos) y dos
-- funciones NUEVAS (_v2). arriendo_entregar y arriendo_devolver NO se tocan:
-- los teléfonos con APK viejo siguen funcionando. arriendos_listar solo agrega
-- 3 columnas al final. Depende de la 58. Segura de correr más de una vez.
-- ============================================================================

alter table public.arriendos add column if not exists ocupante_nombre text;
alter table public.arriendos add column if not exists llaves_entregadas_en timestamptz;
alter table public.arriendos add column if not exists llaves_devueltas_en timestamptz;

create or replace function public.arriendo_entregar_v2(
  p_id                 uuid,
  p_ocupante           text,
  p_garantia_monto     integer,
  p_garantia_foto_ruta text,
  p_firma_ruta         text,
  p_nota               text,
  p_llaves             boolean
) returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_a   public.arriendos%rowtype;
  v_esp public.espacios_comunes%rowtype;
  v_monto integer;
  v_ocupante text;
begin
  select * into v_a from public.arriendos where id = p_id for update;
  if v_a.id is null then
    raise exception 'El arriendo no existe.';
  end if;
  if not public.arriendo_es_guardia_en_turno(v_a.instalacion_id) then
    raise exception 'Necesitas un turno abierto en esta instalación para entregar.';
  end if;
  if v_a.estado <> 'reservado' then
    raise exception 'Este arriendo ya no está en estado reservado.';
  end if;

  select * into v_esp from public.espacios_comunes where id = v_a.espacio_id;

  if coalesce(p_llaves, false) is not true then
    raise exception 'Confirma la entrega de las llaves.';
  end if;
  v_ocupante := coalesce(nullif(btrim(coalesce(p_ocupante, '')), ''), v_a.residente_nombre);

  if v_esp.requiere_garantia then
    v_monto := coalesce(p_garantia_monto, 0);
    if v_monto <= 0 then
      raise exception 'Falta el monto de la garantía recibida.';
    end if;
    if p_garantia_foto_ruta is null or not public.arriendo_ruta_valida(p_id, p_garantia_foto_ruta) then
      raise exception 'Falta la foto de la garantía.';
    end if;
  else
    -- Piscina y Sala cowork: sin garantía.
    v_monto := 0;
    if p_garantia_foto_ruta is not null then
      raise exception 'Este espacio no lleva garantía.';
    end if;
  end if;

  -- Al ENTREGAR no se firma (solo se fotografía el dinero de la garantía): la
  -- firma es opcional y puede venir null. Si viene, tiene que ser de este arriendo.
  if p_firma_ruta is not null and not public.arriendo_ruta_valida(p_id, p_firma_ruta) then
    raise exception 'La firma no corresponde a este arriendo.';
  end if;

  update public.arriendos
     set estado             = 'entregado',
         garantia_monto     = v_monto,
         garantia_foto_ruta = p_garantia_foto_ruta,
         entrega_guardia_id = auth.uid(),
         entrega_en         = now(),
         entrega_firma_ruta = p_firma_ruta,
         entrega_nota       = nullif(btrim(coalesce(p_nota, '')), ''),
         ocupante_nombre    = v_ocupante,
         llaves_entregadas_en = now()
   where id = p_id;
end $$;

create or replace function public.arriendo_devolver_v2(
  p_id                   uuid,
  p_descuento_monto      integer,
  p_descuento_motivo     text,
  p_devolucion_foto_ruta text,
  p_firma_ruta           text,
  p_llaves               boolean
) returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_a         public.arriendos%rowtype;
  v_garantia  integer;
  v_descuento integer := coalesce(p_descuento_monto, 0);
  v_reintegro integer;
  v_motivo    text := nullif(btrim(coalesce(p_descuento_motivo, '')), '');
begin
  select * into v_a from public.arriendos where id = p_id for update;
  if v_a.id is null then
    raise exception 'El arriendo no existe.';
  end if;
  if not public.arriendo_es_guardia_en_turno(v_a.instalacion_id) then
    raise exception 'Necesitas un turno abierto en esta instalación para recibir.';
  end if;
  if v_a.estado <> 'entregado' then
    raise exception 'Este arriendo no está entregado.';
  end if;
  if coalesce(p_llaves, false) is not true then
    raise exception 'Confirma la devolución de las llaves.';
  end if;
  if v_descuento < 0 then
    raise exception 'El descuento no puede ser negativo.';
  end if;

  v_garantia := coalesce(v_a.garantia_monto, 0);
  v_descuento := least(v_descuento, v_garantia);
  if v_descuento > 0 and v_motivo is null then
    raise exception 'Indica el motivo del descuento.';
  end if;
  v_reintegro := greatest(v_garantia - v_descuento, 0);

  if p_devolucion_foto_ruta is not null
     and not public.arriendo_ruta_valida(p_id, p_devolucion_foto_ruta) then
    raise exception 'La foto no corresponde a este arriendo.';
  end if;
  if v_garantia > 0 and (p_firma_ruta is null
                         or not public.arriendo_ruta_valida(p_id, p_firma_ruta)) then
    raise exception 'Falta la firma del residente.';
  end if;
  if v_garantia = 0 and p_firma_ruta is not null
     and not public.arriendo_ruta_valida(p_id, p_firma_ruta) then
    raise exception 'La firma no corresponde a este arriendo.';
  end if;

  update public.arriendos
     set estado                = 'devuelto',
         descuento_monto       = v_descuento,
         descuento_motivo      = v_motivo,
         devolucion_monto      = v_reintegro,
         devolucion_foto_ruta  = p_devolucion_foto_ruta,
         devolucion_guardia_id = auth.uid(),
         devolucion_en         = now(),
         devolucion_firma_ruta = p_firma_ruta,
         llaves_devueltas_en   = now()
   where id = p_id;

  return v_reintegro;
end $$;

-- arriendos_listar: se recrea con 3 columnas más (cambia el tipo de retorno).
drop function if exists public.arriendos_listar(uuid, timestamptz, timestamptz, uuid);
create or replace function public.arriendos_listar(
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
  ocupante_nombre text, llaves_entregadas_en timestamptz, llaves_devueltas_en timestamptz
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
    a.ocupante_nombre, a.llaves_entregadas_en, a.llaves_devueltas_en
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

revoke all on function public.arriendo_entregar_v2(uuid, text, integer, text, text, text, boolean) from public, anon;
revoke all on function public.arriendo_devolver_v2(uuid, integer, text, text, text, boolean)       from public, anon;
revoke all on function public.arriendos_listar(uuid, timestamptz, timestamptz, uuid)               from public, anon;
grant execute on function public.arriendo_entregar_v2(uuid, text, integer, text, text, text, boolean) to authenticated;
grant execute on function public.arriendo_devolver_v2(uuid, integer, text, text, text, boolean)       to authenticated;
grant execute on function public.arriendos_listar(uuid, timestamptz, timestamptz, uuid)               to authenticated;
