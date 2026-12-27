-- ============================================================================
-- Tomass Seguridad — 59 · Arriendos: ajustes según el reglamento de Milagros
-- ============================================================================
-- Fuente: Reglamento de Uso de Sala Multiuso y Quinchos, Condominio Milagros
-- del Cerro Grande (vigente desde 01-12-2024), y mensaje de Manuel 27-12-2026.
--
--   * Garantía en efectivo: $40.000 en quincho y sala multiuso (arts. 3 y 6).
--   * Horario: se permite reservar de 10:00 a 24:00. Los turnos del reglamento
--     (mar/mié/jue/dom hasta las 22:00; vie/sáb/vísperas hasta las 24:00;
--     pausa 15:00–16:00) los controla la administración al reservar: la base
--     no los exige porque las vísperas de festivo no se pueden calcular.
--   * Una reserva puede terminar a las 24:00 (medianoche del día siguiente).
--   * Más de un quincho: se agregan como filas nuevas ("Quincho 2", ...) en
--     espacios_comunes; no hace falta cambiar nada más.
--
-- Es seguro correrlo más de una vez. Solo cambia datos de Milagros y la
-- función arriendo_crear (el límite de hora de término).
-- ============================================================================

update public.espacios_comunes
   set monto_garantia = 40000,
       hora_desde     = '10:00',
       hora_hasta     = '23:59:59'
 where instalacion_id = 'c5762f33-da90-45d8-9a0c-b42549b11536'
   and tipo in ('quincho','sala_multiuso');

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
  v_fin_h time;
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

revoke all on function public.arriendo_crear(uuid, text, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.arriendo_crear(uuid, text, text, timestamptz, timestamptz) to authenticated;
