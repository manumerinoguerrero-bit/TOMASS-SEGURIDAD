-- ============================================================================
-- Tomass Seguridad — 62 · Arriendo: ENTREGA DIRECTA desde el teléfono del guardia
-- ============================================================================
-- EL PEDIDO (Manuel, 27/12/2026)
--
--   La administración de Milagros lleva sus reservas y pagos por su cuenta.
--   Tomass solo registra entrega, garantía y devolución. Por eso el guardia
--   debe poder registrar una entrega DIRECTO desde el teléfono, sin reserva
--   previa: espacio, residente, depto y hora de término (el inicio es ahora).
--
-- QUÉ AGREGA (solo una función nueva; no toca tablas ni funciones anteriores)
--
--   arriendo_registrar_directo(p_espacio, p_residente, p_depto, p_inicio, p_termino)
--     · Solo guardia con turno abierto en la instalación del espacio
--       (arriendo_es_guardia_en_turno). El administrador NO la usa: él reserva
--       con arriendo_crear.
--     · Espacio activo, residente obligatorio, término > inicio.
--     · MISMO bloqueo de doble reserva (el EXCLUDE arriendos_sin_doble_reserva)
--       y MISMO mensaje: "Ese horario ya está reservado para %."
--     · Crea el arriendo en estado 'reservado' con creado_por = auth.uid() y
--       devuelve su id. La app sigue con el flujo de entrega que ya existe
--       (arriendo_agregar_foto / arriendo_entregar), sin cambios.
--     · NO aplica los turnos del reglamento ni el horario hora_desde/hora_hasta
--       del espacio: el guardia registra lo que realmente ocurre.
--
-- DEPENDE SOLO DE la 58 (tablas arriendos/espacios_comunes y las ayudantes
-- arriendo_es_guardia_en_turno). No depende de la 59, 60 ni 61.
--
-- Es seguro correrlo más de una vez.
-- CÓMO APLICARLO: pegar este archivo completo en Supabase > SQL Editor del
-- proyecto "condoaccess-pro" (organización "mmg seguridad") y Run.
-- ============================================================================

create or replace function public.arriendo_registrar_directo(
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
  v_esp public.espacios_comunes%rowtype;
  v_id  uuid;
begin
  select * into v_esp from public.espacios_comunes where id = p_espacio;
  if v_esp.id is null then
    raise exception 'El espacio no existe.';
  end if;
  if not public.arriendo_es_guardia_en_turno(v_esp.instalacion_id) then
    raise exception 'Necesitas un turno abierto en esta instalación para registrar una entrega.';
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

revoke all on function public.arriendo_registrar_directo(uuid, text, text, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.arriendo_registrar_directo(uuid, text, text, timestamptz, timestamptz)
  to authenticated;
