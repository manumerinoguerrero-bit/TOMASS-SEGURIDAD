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

create or replace function public.cambiar_garita_del_turno(p_punto_acceso_id uuid)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_turno uuid;
  v_cond  uuid;
begin
  select id, condominio_id into v_turno, v_cond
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

  update public.turnos
     set punto_acceso_id = p_punto_acceso_id
   where id = v_turno;

  return v_turno;
end;
$$;

revoke execute on function public.cambiar_garita_del_turno(uuid) from public, anon;
grant execute on function public.cambiar_garita_del_turno(uuid) to authenticated;
