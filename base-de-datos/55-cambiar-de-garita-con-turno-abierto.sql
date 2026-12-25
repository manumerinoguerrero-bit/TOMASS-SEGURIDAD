-- ============================================================================
-- 55 · CAMBIAR DE GARITA SIN CERRAR EL TURNO
-- ============================================================================
-- En los colegios (Alemán, International) el guardia a veces tiene que pasar a
-- otra garita, por ejemplo para hacer rondas con GPS. Antes tenía que terminar
-- el turno, salir de la app y volver a entrar con selfie.
--
-- Esta función mueve el turno ABIERTO a otra garita de la misma instalación.
-- El turno sigue siendo el mismo (misma hora de inicio, misma selfie), solo
-- cambia el puesto. p_punto_acceso_id = null significa "cubro todo".
-- ============================================================================

-- HISTORIAL: cada tramo del turno en una garita queda guardado (desde/hasta),
-- así se sabe en qué garita estuvo el guardia a cada hora y a qué garita
-- corresponde cada ronda con GPS.
create table if not exists public.turno_garitas (
  id              uuid primary key default gen_random_uuid(),
  turno_id        uuid not null references public.turnos(id) on delete cascade,
  condominio_id   uuid not null,
  guardia_id      uuid not null,
  punto_acceso_id uuid references public.puntos_acceso(id),  -- null = cubría todo
  desde           timestamptz not null,
  hasta           timestamptz
);
create index if not exists ix_turno_garitas_turno on public.turno_garitas (turno_id, desde);

alter table public.turno_garitas enable row level security;

drop policy if exists "guardia ve sus tramos de garita" on public.turno_garitas;
create policy "guardia ve sus tramos de garita" on public.turno_garitas
  for select to authenticated using (guardia_id = auth.uid());

drop policy if exists "administrador ve tramos de garita" on public.turno_garitas;
create policy "administrador ve tramos de garita" on public.turno_garitas
  for select to authenticated
  using (condominio_id = public.mi_condominio() and public.es_administrador());

create or replace function public.cambiar_garita_del_turno(p_punto_acceso_id uuid)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_turno uuid;
  v_cond  uuid;
  v_actual uuid;
  v_inicio timestamptz;
begin
  select id, condominio_id, punto_acceso_id, inicio
    into v_turno, v_cond, v_actual, v_inicio
    from public.turnos
   where guardia_id = auth.uid() and cerrado_en is null
   order by inicio desc limit 1;

  if v_turno is null then
    raise exception 'No tenés ningún turno abierto.';
  end if;

  if p_punto_acceso_id is not null and not exists (
    select 1 from public.puntos_acceso pa
     where pa.id = p_punto_acceso_id
       and pa.condominio_id = v_cond
       and pa.activo
  ) then
    raise exception 'Esa garita no pertenece a tu instalación.';
  end if;

  if p_punto_acceso_id is not distinct from v_actual then
    return v_turno;  -- ya está ahí
  end if;

  -- Primer cambio del turno: se guarda el tramo inicial (desde que abrió).
  if not exists (select 1 from public.turno_garitas where turno_id = v_turno) then
    insert into public.turno_garitas (turno_id, condominio_id, guardia_id, punto_acceso_id, desde)
    values (v_turno, v_cond, auth.uid(), v_actual, v_inicio);
  end if;

  update public.turno_garitas set hasta = now()
   where turno_id = v_turno and hasta is null;

  insert into public.turno_garitas (turno_id, condominio_id, guardia_id, punto_acceso_id, desde)
  values (v_turno, v_cond, auth.uid(), p_punto_acceso_id, now());

  update public.turnos
     set punto_acceso_id = p_punto_acceso_id
   where id = v_turno;

  return v_turno;
end;
$$;

revoke execute on function public.cambiar_garita_del_turno(uuid) from public, anon;
grant execute on function public.cambiar_garita_del_turno(uuid) to authenticated;
