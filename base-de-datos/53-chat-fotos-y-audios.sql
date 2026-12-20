-- ============================================================================
-- Tomass Seguridad — Chat por instalación (parte 2: fotos y audios)
-- ============================================================================
-- Crea el cajón privado "chat" y la función para mandar una foto o un audio.
-- Los archivos se guardan como  <instalación>/<usuario>/<archivo>  y solo los
-- ve quien puede usar el chat de esa instalación (chat_puede, migración 52).
-- Es seguro correrlo más de una vez.
-- ============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat', 'chat', false, 5242880,
        array['image/jpeg','image/png','image/webp','image/heic',
              'audio/mp4','audio/m4a','audio/aac','audio/mpeg','audio/webm','audio/ogg'])
on conflict (id) do update
  set file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Convierte la primera carpeta en uuid sin romperse si no lo es.
create or replace function public.chat_sala_de_ruta(p_ruta text)
returns uuid
language sql
immutable
as $$
  select case
    when split_part(p_ruta, '/', 1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then split_part(p_ruta, '/', 1)::uuid
  end;
$$;

drop policy if exists "chat ver archivos" on storage.objects;
create policy "chat ver archivos" on storage.objects
  for select to authenticated
  using (bucket_id = 'chat' and public.chat_puede(public.chat_sala_de_ruta(name)));

drop policy if exists "chat subir archivos" on storage.objects;
create policy "chat subir archivos" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'chat'
    and public.chat_puede(public.chat_sala_de_ruta(name))
    and (storage.foldername(name))[2] = auth.uid()::text
  );

-- Registrar en el chat una foto o un audio ya subido.
create or replace function public.chat_enviar_adjunto(
  p_condominio_id uuid,
  p_tipo          text,
  p_ruta          text,
  p_seg           integer default null
) returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_id uuid;
begin
  if not public.chat_puede(p_condominio_id) then
    raise exception 'No tienes acceso al chat de esta instalación.';
  end if;
  if p_tipo not in ('foto','audio') then
    raise exception 'Tipo de mensaje no válido.';
  end if;
  if p_ruta is null
     or left(p_ruta, length(p_condominio_id::text || '/' || auth.uid()::text) + 1)
        <> p_condominio_id::text || '/' || auth.uid()::text || '/' then
    raise exception 'El archivo no corresponde a esta instalación.';
  end if;

  insert into public.chat_mensajes
    (condominio_id, autor_id, tipo, audio_ruta, audio_seg, foto_ruta)
  values (
    p_condominio_id, auth.uid(), p_tipo,
    case when p_tipo = 'audio' then p_ruta end,
    case when p_tipo = 'audio' then least(greatest(coalesce(p_seg, 1), 1), 180) end,
    case when p_tipo = 'foto' then p_ruta end
  )
  returning id into v_id;

  return v_id;
end $$;

revoke all on function public.chat_enviar_adjunto(uuid, text, text, integer) from public, anon;
grant execute on function public.chat_enviar_adjunto(uuid, text, text, integer) to authenticated;
