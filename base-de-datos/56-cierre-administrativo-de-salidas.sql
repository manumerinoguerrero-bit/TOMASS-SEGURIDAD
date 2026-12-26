-- ============================================================================
-- 56 · CIERRE ADMINISTRATIVO DE PERSONAS "ADENTRO" SIN SALIDA
-- ============================================================================
-- Qué hace:
--   1) Agrega movimientos_acceso.origen para distinguir una salida marcada por
--      el guardia ('guardia') de una cerrada en bloque ('cierre_administrativo').
--      Las filas existentes quedan como 'guardia'. No toca la lógica de portería
--      ni la vista v_personas_dentro.
--   2) Inserta UNA salida por cada persona que hoy figura adentro (misma regla
--      que v_personas_dentro: último movimiento aprobado = entrada), en TODAS
--      las instalaciones. La tabla es de solo-agregar, por eso se inserta.
--
-- OJO: la hora de estas salidas es la del cierre (now()), NO la hora real en que
-- la persona se fue. Quedan marcadas origen='cierre_administrativo' y
-- autorizado_por_texto='Cierre administrativo 2026-12-26' para poder excluirlas
-- o mostrarlas aparte en los informes.
--
-- Pegar en el Editor SQL de Supabase (proyecto condoaccess-pro). Corre en una
-- sola transacción y se ABORTA si el total no coincide con el esperado
-- (587 al 2026-12-26; si hubo movimientos nuevos, ajustar v_esperado).
-- ============================================================================

begin;

-- ---- 1 · Columna origen ----------------------------------------------------
alter table public.movimientos_acceso
  add column if not exists origen text not null default 'guardia'
  check (origen in ('guardia', 'cierre_administrativo'));

-- ---- 2 · Cierre masivo -----------------------------------------------------
do $$
declare
  v_esperado int := 587;   -- personas adentro contadas el 2026-12-26
  v_insertadas int;
begin
  with ultimo as (
    select distinct on (
             m.condominio_id,
             m.persona_tipo,
             coalesce(
               m.residente_id::text,
               m.visita_id::text,
               m.personal_servicio_id::text,
               nullif(trim(m.rut_snapshot), ''),
               nullif(lower(trim(m.nombre_snapshot)), ''),
               m.id::text
             )
           ) m.*
      from public.movimientos_acceso m
     where m.estado = 'aprobado'
     order by m.condominio_id,
              m.persona_tipo,
              coalesce(
                m.residente_id::text,
                m.visita_id::text,
                m.personal_servicio_id::text,
                nullif(trim(m.rut_snapshot), ''),
                nullif(lower(trim(m.nombre_snapshot)), ''),
                m.id::text
              ),
              m.ocurrido_en desc
  ),
  ins as (
    insert into public.movimientos_acceso (
      condominio_id, id_local, persona_tipo, residente_id, visita_id,
      personal_servicio_id, nombre_snapshot, unidad_snapshot, rut_snapshot,
      a_donde_va, punto_acceso_id, tipo_acceso, sentido, vehiculo_id,
      patente_snapshot, estado, autorizado_por_texto, calidad_ingreso,
      calidad_detalle, guardia_id, turno_id, ocurrido_en, origen
    )
    select u.condominio_id, gen_random_uuid(), u.persona_tipo, u.residente_id,
           u.visita_id, u.personal_servicio_id, u.nombre_snapshot,
           u.unidad_snapshot, u.rut_snapshot, u.a_donde_va, u.punto_acceso_id,
           u.tipo_acceso, 'salida', u.vehiculo_id, u.patente_snapshot,
           'aprobado', 'Cierre administrativo 2026-12-26', u.calidad_ingreso,
           u.calidad_detalle, null, null, now(), 'cierre_administrativo'
      from ultimo u
     where u.sentido = 'entrada'
    returning 1
  )
  select count(*) into v_insertadas from ins;

  if v_insertadas <> v_esperado then
    raise exception 'Se esperaban % salidas y se insertarían %: no se aplica nada', v_esperado, v_insertadas;
  end if;
end $$;

commit;

-- Verificación (debe dar 0 adentro en todas las instalaciones):
--   select condominio_id, count(*) from (
--     select distinct on (condominio_id, persona_tipo, coalesce(residente_id::text, visita_id::text,
--       personal_servicio_id::text, nullif(trim(rut_snapshot),''), nullif(lower(trim(nombre_snapshot)),''), id::text))
--       condominio_id, sentido from movimientos_acceso where estado='aprobado'
--       order by condominio_id, persona_tipo, coalesce(residente_id::text, visita_id::text,
--       personal_servicio_id::text, nullif(trim(rut_snapshot),''), nullif(lower(trim(nombre_snapshot)),''), id::text),
--       ocurrido_en desc) t where sentido='entrada' group by 1;
