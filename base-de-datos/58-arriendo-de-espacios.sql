-- ============================================================================
-- Tomass Seguridad — 58 · Arriendo de espacios comunes
--                         (Quincho, Piscina, Sala multiuso, Sala cowork)
-- ============================================================================
-- EL PEDIDO (Manuel, 26/12/2026)
--
--   En la pestaña "Más" de la app, un botón "Arriendo de espacios". La
--   RESERVA la hace la administración desde el panel web. El GUARDIA hace en
--   su teléfono:
--     · la ENTREGA: fotos del lugar, y, si corresponde, recibe la garantía
--       en efectivo (con foto del dinero) y el residente firma en pantalla;
--     · la DEVOLUCIÓN: fotos del lugar al recibirlo, descuenta (si hubo daños
--       o falta de limpieza), devuelve el efectivo y el residente firma.
--
--   Garantía en efectivo SOLO en Quincho y Sala multiuso. Piscina y Sala
--   cowork van sin garantía. El arriendo en sí no se cobra: no hay precios.
--
-- QUÉ AGREGA (solo cosas nuevas; no toca ninguna tabla ni migración anterior)
--
--   1. Tablas: espacios_comunes, arriendos, arriendo_fotos.
--      · EXCLUDE con btree_gist: dos reservas del mismo espacio no pueden
--        cruzarse en el tiempo (las canceladas no cuentan).
--   2. Cajón privado de fotos y firmas "arriendos":
--        <instalación>/<arriendo>/<archivo>
--   3. Funciones (todas SECURITY DEFINER, ninguna ejecutable por anon):
--        arriendo_crear      · solo administrador de la instalación
--        arriendo_cancelar   · solo administrador, solo si sigue "reservado"
--        arriendo_entregar   · guardia con turno abierto en esa instalación
--        arriendo_devolver   · guardia con turno abierto; calcula el reintegro
--        arriendo_agregar_foto · guardia con turno / administrador
--        arriendos_listar    · lista para el panel y para el guardia
--   4. Semillas: quincho, piscina y sala multiuso solo en Milagros.
--
-- SEGURIDAD
--
--   * RLS activa en las tres tablas. Nada para anon.
--   * Se ve solo lo de las instalaciones propias (mis_instalaciones()).
--   * Nadie escribe directo en arriendos: todo pasa por las funciones, que
--     comprueban rol e instalación y el estado del arriendo.
--   * Las fotos y firmas no se pueden borrar ni reemplazar (son el respaldo
--     de que el dinero se recibió y se devolvió).
--
-- SUPUESTOS (se pueden cambiar después desde el panel o con un update)
--
--   * Zona horaria de las reservas: America/Santiago. Una reserva debe caer
--     dentro de un mismo día y dentro de hora_desde–hora_hasta del espacio.
--   * Horarios de partida: Quincho 10:00–23:00, Piscina 10:00–20:00,
--     Sala multiuso 09:00–23:00, Sala cowork 08:00–22:00.
--   * Garantía sugerida de partida: Quincho $50.000, Sala multiuso $30.000.
--     El guardia ingresa el monto realmente recibido al entregar.
--   * Los espacios nuevos de instalaciones que se creen DESPUÉS de esta
--     migración no se siembran solos: correr de nuevo el bloque 4 de abajo.
--
-- Es seguro correrlo más de una vez.
-- CÓMO APLICARLO: pegar este archivo completo en Supabase > SQL Editor del
-- proyecto "condoaccess-pro" (organización "mmg seguridad") y Run.
-- ============================================================================


-- ============================================================================
-- 0 · EXTENSIÓN (para que no se crucen dos reservas del mismo espacio)
-- ============================================================================
create extension if not exists btree_gist with schema extensions;


-- ============================================================================
-- 1 · TABLAS
-- ============================================================================

create table if not exists public.espacios_comunes (
  id               uuid primary key default gen_random_uuid(),
  instalacion_id   uuid not null references public.condominios(id) on delete cascade,
  nombre           text not null,
  tipo             text not null
                   check (tipo in ('quincho','piscina','sala_multiuso','sala_cowork')),
  requiere_garantia boolean not null default false,
  monto_garantia   integer check (monto_garantia is null or monto_garantia >= 0),
  hora_desde       time not null default '09:00',
  hora_hasta       time not null default '22:00',
  activo           boolean not null default true,
  -- Solo Quincho y Sala multiuso llevan garantía.
  constraint espacios_garantia_solo_quincho_y_multiuso
    check (not requiere_garantia or tipo in ('quincho','sala_multiuso')),
  constraint espacios_horario_valido check (hora_hasta > hora_desde),
  constraint espacios_nombre_por_instalacion unique (instalacion_id, nombre)
);

create index if not exists ix_espacios_instalacion
  on public.espacios_comunes (instalacion_id);

create table if not exists public.arriendos (
  id                    uuid primary key default gen_random_uuid(),
  espacio_id            uuid not null references public.espacios_comunes(id) on delete restrict,
  instalacion_id        uuid not null references public.condominios(id)     on delete cascade,
  residente_nombre      text not null check (char_length(btrim(residente_nombre)) > 0),
  depto                 text,
  inicio                timestamptz not null,
  termino               timestamptz not null,
  estado                text not null default 'reservado'
                        check (estado in ('reservado','entregado','devuelto','cancelado')),
  -- Entrega
  garantia_monto        integer check (garantia_monto is null or garantia_monto >= 0),
  garantia_foto_ruta    text,
  entrega_guardia_id    uuid references public.usuarios(id) on delete set null,
  entrega_en            timestamptz,
  entrega_firma_ruta    text,
  entrega_nota          text,
  -- Devolución
  descuento_monto       integer not null default 0 check (descuento_monto >= 0),
  descuento_motivo      text,
  devolucion_monto      integer check (devolucion_monto is null or devolucion_monto >= 0),
  devolucion_foto_ruta  text,
  devolucion_guardia_id uuid references public.usuarios(id) on delete set null,
  devolucion_en         timestamptz,
  devolucion_firma_ruta text,
  -- Quién lo reservó
  creado_por            uuid references public.usuarios(id) on delete set null,
  creado_en             timestamptz not null default now(),
  constraint arriendos_termino_despues_de_inicio check (termino > inicio),
  -- Dos reservas del mismo espacio no pueden cruzarse (las canceladas no cuentan)
  constraint arriendos_sin_doble_reserva
    exclude using gist (
      espacio_id with =,
      tstzrange(inicio, termino) with &&
    ) where (estado <> 'cancelado')
);

create index if not exists ix_arriendos_instalacion_inicio
  on public.arriendos (instalacion_id, inicio desc);
create index if not exists ix_arriendos_espacio
  on public.arriendos (espacio_id);

create table if not exists public.arriendo_fotos (
  id          uuid primary key default gen_random_uuid(),
  arriendo_id uuid not null references public.arriendos(id) on delete cascade,
  momento     text not null check (momento in ('entrada','salida')),
  ruta        text not null,
  comentario  text check (comentario is null or char_length(comentario) <= 500),
  creado_en   timestamptz not null default now()
);

create index if not exists ix_arriendo_fotos_arriendo
  on public.arriendo_fotos (arriendo_id, creado_en);


-- ============================================================================
-- 2 · QUIÉN PUEDE QUÉ (ayudantes)
-- ============================================================================

-- Ver arriendos de una instalación: administrador, guardia o mandante que la
-- tenga entre las suyas.
create or replace function public.arriendo_puede_ver(p_instalacion uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select exists (
    select 1 from public.usuarios u
     where u.id = auth.uid()
       and u.estado = 'activo'
       and u.rol in ('administrador','guardia','mandante')
  )
  and p_instalacion in (select i.id from public.mis_instalaciones() i);
$$;

-- Administrar (reservar, cancelar, editar espacios): administrador de esa
-- instalación.
create or replace function public.arriendo_es_admin(p_instalacion uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select exists (
    select 1 from public.usuarios u
     where u.id = auth.uid()
       and u.estado = 'activo'
       and u.rol = 'administrador'
  )
  and p_instalacion in (select i.id from public.mis_instalaciones() i);
$$;

-- Entregar y recibir: guardia con turno abierto en esa instalación.
create or replace function public.arriendo_es_guardia_en_turno(p_instalacion uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select exists (
    select 1
      from public.usuarios u
      join public.turnos t on t.guardia_id = u.id
     where u.id = auth.uid()
       and u.estado = 'activo'
       and u.rol = 'guardia'
       and t.cerrado_en is null
       and t.condominio_id = p_instalacion
  );
$$;

-- La primera carpeta de la ruta, como uuid (null si no lo es).
create or replace function public.arriendo_instalacion_de_ruta(p_ruta text)
returns uuid
language sql
immutable
as $$
  select case
    when split_part(p_ruta, '/', 1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then split_part(p_ruta, '/', 1)::uuid
  end;
$$;

-- ¿La ruta es del tipo <instalación>/<arriendo>/<archivo> de ESTE arriendo?
create or replace function public.arriendo_ruta_valida(p_arriendo uuid, p_ruta text)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select p_ruta is not null
     and exists (
       select 1 from public.arriendos a
        where a.id = p_arriendo
          and left(p_ruta, length(a.instalacion_id::text || '/' || a.id::text) + 1)
              = a.instalacion_id::text || '/' || a.id::text || '/'
     );
$$;

-- ¿Se puede agregar esta foto ahora? (quien llama es guardia en turno o
-- administrador de la instalación, la ruta es de este arriendo y el estado
-- lo permite: entrada con reservado/entregado, salida con entregado.)
create or replace function public.arriendo_foto_valida(
  p_arriendo uuid, p_momento text, p_ruta text
) returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select exists (
    select 1 from public.arriendos a
     where a.id = p_arriendo
       and (public.arriendo_es_guardia_en_turno(a.instalacion_id)
            or public.arriendo_es_admin(a.instalacion_id))
       and ((p_momento = 'entrada' and a.estado in ('reservado','entregado'))
         or (p_momento = 'salida'  and a.estado = 'entregado'))
  )
  and public.arriendo_ruta_valida(p_arriendo, p_ruta);
$$;

-- ¿Puede ver las fotos de este arriendo?
create or replace function public.arriendo_puede_ver_arriendo(p_arriendo uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select exists (
    select 1 from public.arriendos a
     where a.id = p_arriendo
       and public.arriendo_puede_ver(a.instalacion_id)
  );
$$;

revoke all on function public.arriendo_puede_ver(uuid)                   from public, anon;
revoke all on function public.arriendo_es_admin(uuid)                    from public, anon;
revoke all on function public.arriendo_es_guardia_en_turno(uuid)         from public, anon;
revoke all on function public.arriendo_instalacion_de_ruta(text)         from public, anon;
revoke all on function public.arriendo_ruta_valida(uuid, text)           from public, anon;
revoke all on function public.arriendo_foto_valida(uuid, text, text)     from public, anon;
revoke all on function public.arriendo_puede_ver_arriendo(uuid)          from public, anon;
grant execute on function public.arriendo_puede_ver(uuid)                to authenticated;
grant execute on function public.arriendo_es_admin(uuid)                 to authenticated;
grant execute on function public.arriendo_es_guardia_en_turno(uuid)      to authenticated;
grant execute on function public.arriendo_instalacion_de_ruta(text)      to authenticated;
grant execute on function public.arriendo_ruta_valida(uuid, text)        to authenticated;
grant execute on function public.arriendo_foto_valida(uuid, text, text)  to authenticated;
grant execute on function public.arriendo_puede_ver_arriendo(uuid)       to authenticated;


-- ============================================================================
-- 3 · RLS
-- ============================================================================

alter table public.espacios_comunes enable row level security;
alter table public.arriendos        enable row level security;
alter table public.arriendo_fotos   enable row level security;

-- Espacios: todos los de la instalación los ven; el administrador los edita
-- (por ejemplo, el monto de la garantía o el horario).
drop policy if exists "espacios ver" on public.espacios_comunes;
create policy "espacios ver" on public.espacios_comunes
  for select to authenticated
  using (public.arriendo_puede_ver(instalacion_id));

drop policy if exists "espacios admin crea" on public.espacios_comunes;
create policy "espacios admin crea" on public.espacios_comunes
  for insert to authenticated
  with check (public.arriendo_es_admin(instalacion_id));

drop policy if exists "espacios admin edita" on public.espacios_comunes;
create policy "espacios admin edita" on public.espacios_comunes
  for update to authenticated
  using (public.arriendo_es_admin(instalacion_id))
  with check (public.arriendo_es_admin(instalacion_id));

revoke all on public.espacios_comunes from anon;
revoke delete on public.espacios_comunes from authenticated;
grant select, insert, update on public.espacios_comunes to authenticated;

-- Arriendos: solo lectura directa. Escribir, solo por las funciones.
drop policy if exists "arriendos ver" on public.arriendos;
create policy "arriendos ver" on public.arriendos
  for select to authenticated
  using (public.arriendo_puede_ver(instalacion_id));

revoke all on public.arriendos from anon;
revoke insert, update, delete on public.arriendos from authenticated;
grant select on public.arriendos to authenticated;

-- Fotos: leer las de mis instalaciones; agregar solo si arriendo_foto_valida.
drop policy if exists "arriendo fotos ver" on public.arriendo_fotos;
create policy "arriendo fotos ver" on public.arriendo_fotos
  for select to authenticated
  using (public.arriendo_puede_ver_arriendo(arriendo_id));

drop policy if exists "arriendo fotos agregar" on public.arriendo_fotos;
create policy "arriendo fotos agregar" on public.arriendo_fotos
  for insert to authenticated
  with check (public.arriendo_foto_valida(arriendo_id, momento, ruta));

revoke all on public.arriendo_fotos from anon;
revoke update, delete on public.arriendo_fotos from authenticated;
grant select, insert on public.arriendo_fotos to authenticated;


-- ============================================================================
-- 3b · CAJÓN PRIVADO "arriendos" (fotos del lugar, del dinero y firmas)
-- ============================================================================
-- Ruta:  <instalación>/<arriendo>/<archivo>
-- Ejemplo: 7f3c.../a91b.../entrada-1.jpg · .../garantia.jpg · .../firma-entrega.png

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('arriendos', 'arriendos', false, 6291456,
        array['image/jpeg','image/png','image/webp','image/heic'])
on conflict (id) do update
  set file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "arriendos ver archivos" on storage.objects;
create policy "arriendos ver archivos" on storage.objects
  for select to authenticated
  using (bucket_id = 'arriendos'
         and public.arriendo_puede_ver(public.arriendo_instalacion_de_ruta(name)));

drop policy if exists "arriendos subir archivos" on storage.objects;
create policy "arriendos subir archivos" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'arriendos'
    and (public.arriendo_es_guardia_en_turno(public.arriendo_instalacion_de_ruta(name))
         or public.arriendo_es_admin(public.arriendo_instalacion_de_ruta(name)))
  );
-- Sin política de update ni de delete: lo subido queda como respaldo.


-- ============================================================================
-- 4 · SEMILLAS: solo Condominio Milagros del Cerro Grande (por ahora):
--     quincho, piscina y sala multiuso. La sala cowork no se crea.
--     Para habilitar otra instalación, repetir este bloque con su nombre.
-- ============================================================================
insert into public.espacios_comunes
  (instalacion_id, nombre, tipo, requiere_garantia, monto_garantia, hora_desde, hora_hasta)
select c.id, e.nombre, e.tipo, e.requiere_garantia, e.monto_garantia, e.hora_desde, e.hora_hasta
  from public.condominios c
 cross join (values
   ('Quincho',        'quincho',       true,  50000, '10:00'::time, '23:00'::time),
   ('Piscina',        'piscina',       false, null,  '10:00'::time, '20:00'::time),
   ('Sala multiuso',  'sala_multiuso', true,  30000, '09:00'::time, '23:00'::time)
 ) as e(nombre, tipo, requiere_garantia, monto_garantia, hora_desde, hora_hasta)
 where c.id = 'c5762f33-da90-45d8-9a0c-b42549b11536'  -- Condominio Milagros del Cerro Grande La Serena
on conflict (instalacion_id, nombre) do nothing;


-- ============================================================================
-- 5 · FUNCIONES
-- ============================================================================

-- ---------------------------------------------------------------- crear
create or replace function public.arriendo_crear(
  p_espacio   uuid,
  p_residente text,
  p_depto     text,
  p_inicio    timestamptz,
  p_termino   timestamptz
) returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_esp   public.espacios_comunes%rowtype;
  v_id    uuid;
  v_ini   timestamp;
  v_fin   timestamp;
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

  -- Dentro de un mismo día y del horario del espacio (hora de Chile).
  v_ini := p_inicio  at time zone 'America/Santiago';
  v_fin := p_termino at time zone 'America/Santiago';
  if v_ini::date <> v_fin::date then
    raise exception 'La reserva debe empezar y terminar el mismo día.';
  end if;
  if v_ini::time < v_esp.hora_desde or v_fin::time > v_esp.hora_hasta then
    raise exception 'El horario de % es de % a %.',
      v_esp.nombre, to_char(v_esp.hora_desde, 'HH24:MI'), to_char(v_esp.hora_hasta, 'HH24:MI');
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

-- ---------------------------------------------------------------- cancelar
create or replace function public.arriendo_cancelar(p_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_a public.arriendos%rowtype;
begin
  select * into v_a from public.arriendos where id = p_id for update;
  if v_a.id is null then
    raise exception 'El arriendo no existe.';
  end if;
  if not public.arriendo_es_admin(v_a.instalacion_id) then
    raise exception 'Solo el administrador de la instalación puede cancelar.';
  end if;
  if v_a.estado <> 'reservado' then
    raise exception 'Solo se puede cancelar un arriendo que aún no se entrega.';
  end if;
  update public.arriendos set estado = 'cancelado' where id = p_id;
end $$;

-- ---------------------------------------------------------------- entregar
-- El guardia entrega el espacio. Si el espacio lleva garantía, recibe el
-- efectivo (monto real, foto del dinero y firma del residente).
-- Las fotos de entrada se registran aparte en arriendo_fotos.
create or replace function public.arriendo_entregar(
  p_id                 uuid,
  p_garantia_monto     integer,
  p_garantia_foto_ruta text,
  p_firma_ruta         text,
  p_nota               text
) returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_a   public.arriendos%rowtype;
  v_esp public.espacios_comunes%rowtype;
  v_monto integer;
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

  if v_esp.requiere_garantia then
    v_monto := coalesce(p_garantia_monto, 0);
    if v_monto <= 0 then
      raise exception 'Falta el monto de la garantía recibida.';
    end if;
    if p_garantia_foto_ruta is null or not public.arriendo_ruta_valida(p_id, p_garantia_foto_ruta) then
      raise exception 'Falta la foto de la garantía.';
    end if;
    if p_firma_ruta is null or not public.arriendo_ruta_valida(p_id, p_firma_ruta) then
      raise exception 'Falta la firma del residente.';
    end if;
  else
    -- Piscina y Sala cowork: sin garantía.
    v_monto := 0;
    if p_garantia_foto_ruta is not null then
      raise exception 'Este espacio no lleva garantía.';
    end if;
    if p_firma_ruta is not null and not public.arriendo_ruta_valida(p_id, p_firma_ruta) then
      raise exception 'La firma no corresponde a este arriendo.';
    end if;
  end if;

  update public.arriendos
     set estado             = 'entregado',
         garantia_monto     = v_monto,
         garantia_foto_ruta = p_garantia_foto_ruta,
         entrega_guardia_id = auth.uid(),
         entrega_en         = now(),
         entrega_firma_ruta = p_firma_ruta,
         entrega_nota       = nullif(btrim(coalesce(p_nota, '')), '')
   where id = p_id;
end $$;

-- ---------------------------------------------------------------- devolver
-- El guardia recibe el espacio. Reintegro = garantía − descuento (nunca
-- negativo). El descuento se topa en el monto de la garantía.
create or replace function public.arriendo_devolver(
  p_id                   uuid,
  p_descuento_monto      integer,
  p_descuento_motivo     text,
  p_devolucion_foto_ruta text,
  p_firma_ruta           text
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
         devolucion_firma_ruta = p_firma_ruta
   where id = p_id;

  return v_reintegro;
end $$;

-- ---------------------------------------------------------------- foto
-- Registrar una foto del lugar ya subida al cajón "arriendos".
create or replace function public.arriendo_agregar_foto(
  p_arriendo   uuid,
  p_momento    text,
  p_ruta       text,
  p_comentario text default null
) returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_id uuid;
begin
  if p_momento not in ('entrada','salida') then
    raise exception 'Momento no válido.';
  end if;
  if not public.arriendo_foto_valida(p_arriendo, p_momento, p_ruta) then
    raise exception 'No se puede agregar esta foto al arriendo.';
  end if;

  insert into public.arriendo_fotos (arriendo_id, momento, ruta, comentario)
  values (p_arriendo, p_momento, p_ruta, nullif(btrim(coalesce(p_comentario, '')), ''))
  returning id into v_id;

  return v_id;
end $$;

-- ---------------------------------------------------------------- listar
-- Lista para el panel (y para el guardia). Solo instalaciones propias.
--   p_instalacion null → todas las mías.   p_espacio null → todos.
--   Trae los arriendos que se cruzan con [p_desde, p_hasta].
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
  creado_por_nombre text, creado_en timestamptz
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
    cp.nombre_completo, a.creado_en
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

-- Permisos: nada para anon.
revoke all on function public.arriendo_crear(uuid, text, text, timestamptz, timestamptz) from public, anon;
revoke all on function public.arriendo_cancelar(uuid)                                    from public, anon;
revoke all on function public.arriendo_entregar(uuid, integer, text, text, text)         from public, anon;
revoke all on function public.arriendo_devolver(uuid, integer, text, text, text)         from public, anon;
revoke all on function public.arriendo_agregar_foto(uuid, text, text, text)              from public, anon;
revoke all on function public.arriendos_listar(uuid, timestamptz, timestamptz, uuid)     from public, anon;

grant execute on function public.arriendo_crear(uuid, text, text, timestamptz, timestamptz) to authenticated;
grant execute on function public.arriendo_cancelar(uuid)                                    to authenticated;
grant execute on function public.arriendo_entregar(uuid, integer, text, text, text)         to authenticated;
grant execute on function public.arriendo_devolver(uuid, integer, text, text, text)         to authenticated;
grant execute on function public.arriendo_agregar_foto(uuid, text, text, text)              to authenticated;
grant execute on function public.arriendos_listar(uuid, timestamptz, timestamptz, uuid)     to authenticated;


-- ============================================================================
-- 6 · REVISIÓN
-- ============================================================================
-- Esperado: 4 espacios por instalación (Quincho y Sala multiuso con garantía).
-- select c.nombre, e.nombre, e.requiere_garantia, e.monto_garantia
--   from public.espacios_comunes e join public.condominios c on c.id = e.instalacion_id
--  order by c.nombre, e.nombre;
--
-- Esperado: 1 fila, public = false.
-- select id, public from storage.buckets where id = 'arriendos';
--
-- Desde el SQL Editor devuelve 0 filas (ahí no hay usuario del panel); lo
-- importante es que no dé error:
-- select * from public.arriendos_listar(null, now() - interval '30 days', now() + interval '60 days');

-- ============================================================================
-- FIN DEL ARCHIVO 58
-- ============================================================================
