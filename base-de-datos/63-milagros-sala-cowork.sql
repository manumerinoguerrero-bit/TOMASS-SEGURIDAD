-- 63 · Milagros: se agrega la Sala cowork (Manuel, 27-12-2026): sin garantía,
-- horario 08:00 a 24:00 (24:00 se guarda como 23:59:59).
insert into public.espacios_comunes
  (instalacion_id, nombre, tipo, requiere_garantia, monto_garantia, hora_desde, hora_hasta)
values
  ('c5762f33-da90-45d8-9a0c-b42549b11536', 'Sala cowork', 'sala_cowork', false, null, '08:00', '23:59:59')
on conflict (instalacion_id, nombre) do update
  set hora_desde = '08:00', hora_hasta = '23:59:59',
      requiere_garantia = false, monto_garantia = null, activo = true;
