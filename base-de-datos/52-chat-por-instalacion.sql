-- ============================================================================
-- Tomass Seguridad — Chat por instalación (parte 1: mensajes de texto)
-- ============================================================================
-- Cada instalación tiene UNA sala de chat. Escriben y leen los guardias y los
-- administradores de esa instalación, y el mandante (el cliente) de la suya.
-- Los residentes NO participan.
--
-- La tabla ya trae las columnas del audio (tipo, audio_ruta, audio_seg, foto_ruta) para
-- que la parte 2 (notas de voz) no necesite cambiar la tabla otra vez.
--
-- SEGURIDAD
--   * Nadie escribe ni borra directo en la tabla: todo pasa por funciones que
--     comprueban rol e instalación.
--   * Un guardia o mandante no puede editar ni borrar mensajes (el chat sirve
--     de registro). Solo el administrador puede borrar.
--   * Se lee solo lo de las instalaciones propias (mis_instalaciones()).
--
-- Es seguro correrlo más de una vez.
-- ============================================================================

create table if not exists public.chat_mensajes (
  id            uuid primary key default gen_random_uuid(),
  condominio_id uuid not null references public.condominios(id) on delete cascade,
  autor_id      uuid not null references public.usuarios(id)    on delete cascade,
  tipo          text not null default 'texto' check (tipo in ('texto','audio','foto')),
  texto         text check (texto is null or char_length(texto) <= 2000),
  audio_ruta    text,
  audio_seg     integer check (audio_seg is null or audio_seg between 1 and 180),
  foto_ruta     text,
  creado_en     timestamptz not null default now(),
  -- Un texto necesita texto; un audio necesita archivo.
  constraint chat_contenido check (
    (tipo = 'texto' and texto is not null and char_length(btrim(texto)) > 0)
    or (tipo = 'audio' and audio_ruta is not null)
    or (tipo = 'foto'  and foto_ruta  is not null)
  )
);

create index if not exists ix_chat_mensajes_sala
  on public.chat_mensajes (condominio_id, creado_en desc);

alter table public.chat_mensajes enable row level security;

-- Quién puede usar el chat de una instalación.
create or replace function public.chat_puede(p_condominio_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select exists (
    select 1
      from public.usuarios u
     where u.id = auth.uid()
       and u.estado = 'activo'
       and u.rol in ('administrador','guardia','mandante')
  )
  and p_condominio_id in (select i.id from public.mis_instalaciones() i);
$$;

revoke all on function public.chat_puede(uuid) from public, anon;
grant execute on function public.chat_puede(uuid) to authenticated;

-- Solo lectura directa (la usa el aviso en vivo). Escribir: solo por funciones.
drop policy if exists "chat leer mis salas" on public.chat_mensajes;
create policy "chat leer mis salas" on public.chat_mensajes
  for select to authenticated
  using (public.chat_puede(condominio_id));

revoke all on public.chat_mensajes from anon;
revoke insert, update, delete on public.chat_mensajes from authenticated;
grant select on public.chat_mensajes to authenticated;

-- Aviso en vivo
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and tablename = 'chat_mensajes'
  ) then
    alter publication supabase_realtime add table public.chat_mensajes;
  end if;
end $$;

-- ----------------------------------------------------------------------------
-- Mandar un mensaje de texto
-- ----------------------------------------------------------------------------
create or replace function public.chat_enviar(
  p_condominio_id uuid,
  p_texto         text
) returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_id uuid;
  v_texto text := btrim(coalesce(p_texto, ''));
begin
  if not public.chat_puede(p_condominio_id) then
    raise exception 'No tienes acceso al chat de esta instalación.';
  end if;
  if v_texto = '' then
    raise exception 'El mensaje está vacío.';
  end if;
  if char_length(v_texto) > 2000 then
    raise exception 'El mensaje es demasiado largo (máximo 2000 letras).';
  end if;

  insert into public.chat_mensajes (condominio_id, autor_id, tipo, texto)
  values (p_condominio_id, auth.uid(), 'texto', v_texto)
  returning id into v_id;

  return v_id;
end $$;

revoke all on function public.chat_enviar(uuid, text) from public, anon;
grant execute on function public.chat_enviar(uuid, text) to authenticated;

-- ----------------------------------------------------------------------------
-- Leer la sala: los últimos mensajes (o los anteriores a una fecha)
-- ----------------------------------------------------------------------------
create or replace function public.chat_leer(
  p_condominio_id uuid,
  p_antes         timestamptz default null,
  p_limite        integer     default 50
) returns table (
  id          uuid,
  autor_id    uuid,
  autor_nombre text,
  autor_rol   text,
  tipo        text,
  texto       text,
  audio_ruta  text,
  audio_seg   integer,
  foto_ruta   text,
  creado_en   timestamptz
)
language plpgsql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
begin
  if not public.chat_puede(p_condominio_id) then
    raise exception 'No tienes acceso al chat de esta instalación.';
  end if;

  return query
    select m.id, m.autor_id, u.nombre_completo, u.rol,
           m.tipo, m.texto, m.audio_ruta, m.audio_seg, m.foto_ruta, m.creado_en
      from public.chat_mensajes m
      join public.usuarios u on u.id = m.autor_id
     where m.condominio_id = p_condominio_id
       and (p_antes is null or m.creado_en < p_antes)
     order by m.creado_en desc
     limit least(greatest(coalesce(p_limite, 50), 1), 200);
end $$;

revoke all on function public.chat_leer(uuid, timestamptz, integer) from public, anon;
grant execute on function public.chat_leer(uuid, timestamptz, integer) to authenticated;

-- ----------------------------------------------------------------------------
-- Borrar un mensaje: solo el administrador
-- ----------------------------------------------------------------------------
create or replace function public.chat_borrar(p_mensaje_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_sala uuid;
begin
  select condominio_id into v_sala from public.chat_mensajes where id = p_mensaje_id;
  if v_sala is null then
    return;
  end if;
  if not public.es_administrador() or not public.chat_puede(v_sala) then
    raise exception 'Solo el administrador puede borrar mensajes.';
  end if;
  delete from public.chat_mensajes where id = p_mensaje_id;
end $$;

revoke all on function public.chat_borrar(uuid) from public, anon;
grant execute on function public.chat_borrar(uuid) to authenticated;
