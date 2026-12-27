-- ============================================================================
-- Tomass Seguridad — 62 · Arriendo: ENTREGA DIRECTA desde el teléfono del guardia
-- ============================================================================
-- EL PEDIDO (Manuel, 27/12/2026)
--
--   La administración de Milagros lleva sus reservas y pagos por su cuenta y
--   avisa a la garita POR CORREO, muchas veces antes de la fecha. Tomass solo
--   registra (entrega, garantía y devolución). Por eso el guardia debe poder
--   registrar DIRECTO desde el teléfono, sin pasar por el panel: espacio,
--   residente, depto, FECHA y hora de inicio y de término.
--     · Si es para ahora: lo registra y sigue con la entrega.
--     · Si es para otro día: queda anotado (estado 'reservado') y el día que
--       corresponde el guardia hace la entrega. Un registro anticipado NUNCA
--       se anula solo; solo lo anula quien lo creó (arriendo_anular_directo)
--       o la administración.
--
-- QUÉ AGREGA (solo dos funciones nuevas; no toca tablas ni funciones anteriores)
--
--   arriendo_registrar_directo(p_espacio, p_residente, p_depto, p_inicio, p_termino)
--     · Solo guardia con turno abierto en la instalación del espacio
--       (arriendo_es_guardia_en_turno). El administrador NO la usa: él reserva
--       con arriendo_crear.
--     · Espacio activo, residente obligatorio, término > inicio y que el
--       horario no haya terminado ya (se acepta cualquier fecha futura).
--     · MISMO bloqueo de doble reserva (el EXCLUDE arriendos_sin_doble_reserva)
--       y MISMO mensaje: "Ese horario ya está reservado para %."
--     · Crea el arriendo en estado 'reservado' con creado_por = auth.uid() y
--       devuelve su id. La app sigue con el flujo de entrega que ya existe
--       (arriendo_agregar_foto / arriendo_entregar), sin cambios.
--     · NO aplica los turnos del reglamento ni el horario hora_desde/hora_hasta
--       del espacio: el guardia registra lo que realmente ocurre.
--
--   arriendo_anular_directo(p_id)
--     · Si el guardia crea el registro directo y sale de la entrega sin
--       terminar, el arriendo queda 'reservado' y bloquea el horario (solo la
--       administración podía cancelarlo). Con esta función el guardia anula
--       SU PROPIO registro mientras no haya entrega hecha.
--     · Solo guardia con turno abierto en la instalación, que sea quien lo
--       creó (creado_por = auth.uid()) y con estado 'reservado' (nunca
--       entregado ni devuelto). Lo pasa a 'cancelado': el horario se libera.
--     · Las fotos de entrada ya subidas quedan como respaldo (no se borran).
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
  if p_termino <= now() then
    raise exception 'El horario ya terminó. Revise la fecha y las horas.';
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

-- ---------------------------------------------------------------- anular
create or replace function public.arriendo_anular_directo(p_id uuid)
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
  if not public.arriendo_es_guardia_en_turno(v_a.instalacion_id) then
    raise exception 'Necesitas un turno abierto en esta instalación para anular un registro.';
  end if;
  if v_a.creado_por is distinct from auth.uid() then
    raise exception 'Solo quien creó el registro puede anularlo. Pide a la administración que lo cancele.';
  end if;
  if v_a.estado = 'cancelado' then
    raise exception 'Este registro ya estaba cancelado.';
  end if;
  if v_a.estado <> 'reservado' then
    raise exception 'Este arriendo ya no se puede anular porque la entrega ya se hizo.';
  end if;

  update public.arriendos set estado = 'cancelado' where id = p_id;
end $$;

revoke all on function public.arriendo_anular_directo(uuid) from public, anon;
grant execute on function public.arriendo_anular_directo(uuid) to authenticated;
