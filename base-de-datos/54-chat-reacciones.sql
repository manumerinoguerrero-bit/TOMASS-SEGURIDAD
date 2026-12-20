-- ============================================================================
-- Tomass Seguridad — Chat por instalación: reacciones (👍 y ✅) a un mensaje
-- ============================================================================
-- Cualquiera que pueda usar el chat de una instalación puede reaccionar a un
-- mensaje, foto, audio o sticker. Tocar de nuevo la misma reacción la quita.
-- Es seguro correrlo más de una vez.
-- ============================================================================

create table if not exists public.chat_reacciones (
  mensaje_id    uuid not null references public.chat_mensajes(id) on delete cascade,
  usuario_id    uuid not null references public.usuarios(id)      on delete cascade,
  condominio_id uuid not null references public.condominios(id)   on delete cascade,
  emoji         text not null check (emoji in ('👍','✅')),
  creado_en     timestamptz not null default now(),
  primary key (mensaje_id, usuario_id, emoji)
);

create index if not exists ix_chat_reacciones_sala
  on public.chat_reacciones (condominio_id);

alter table public.chat_reacciones enable row level security;

drop policy if exists "chat reacciones leer" on public.chat_reacciones;
create policy "chat reacciones leer" on public.chat_reacciones
  for select to authenticated
  using (public.chat_puede(condominio_id));

revoke all on public.chat_reacciones from anon;
revoke insert, update, delete on public.chat_reacciones from authenticated;
grant select on public.chat_reacciones to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and tablename = 'chat_reacciones'
  ) then
    alter publication supabase_realtime add table public.chat_reacciones;
  end if;
end $$;

-- Poner o quitar mi reacción. Devuelve true si quedó puesta.
create or replace function public.chat_reaccionar(p_mensaje_id uuid, p_emoji text)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_sala uuid;
begin
  select condominio_id into v_sala from public.chat_mensajes where id = p_mensaje_id;
  if v_sala is null or not public.chat_puede(v_sala) then
    raise exception 'No tienes acceso a este mensaje.';
  end if;
  if p_emoji not in ('👍','✅') then
    raise exception 'Reacción no válida.';
  end if;

  if exists (select 1 from public.chat_reacciones
              where mensaje_id = p_mensaje_id and usuario_id = auth.uid() and emoji = p_emoji) then
    delete from public.chat_reacciones
     where mensaje_id = p_mensaje_id and usuario_id = auth.uid() and emoji = p_emoji;
    return false;
  end if;

  insert into public.chat_reacciones (mensaje_id, usuario_id, condominio_id, emoji)
  values (p_mensaje_id, auth.uid(), v_sala, p_emoji);
  return true;
end $$;

revoke all on function public.chat_reaccionar(uuid, text) from public, anon;
grant execute on function public.chat_reaccionar(uuid, text) to authenticated;

-- Las reacciones de los últimos mensajes de una sala (con el nombre de quien reaccionó)
create or replace function public.chat_reacciones_de(p_condominio_id uuid)
returns table (mensaje_id uuid, usuario_id uuid, usuario_nombre text, emoji text)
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
    select r.mensaje_id, r.usuario_id, u.nombre_completo, r.emoji
      from public.chat_reacciones r
      join public.usuarios u on u.id = r.usuario_id
     where r.condominio_id = p_condominio_id
       and r.mensaje_id in (
         select m.id from public.chat_mensajes m
          where m.condominio_id = p_condominio_id
          order by m.creado_en desc limit 200);
end $$;

revoke all on function public.chat_reacciones_de(uuid) from public, anon;
grant execute on function public.chat_reacciones_de(uuid) to authenticated;
