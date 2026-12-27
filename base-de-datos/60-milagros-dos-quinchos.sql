-- 60 · Milagros tiene 2 quinchos (Manuel, 27-12-2026): cada uno se reserva aparte.
update public.espacios_comunes
   set nombre = 'Quincho 1'
 where instalacion_id = 'c5762f33-da90-45d8-9a0c-b42549b11536' and nombre = 'Quincho';

insert into public.espacios_comunes
  (instalacion_id, nombre, tipo, requiere_garantia, monto_garantia, hora_desde, hora_hasta)
values
  ('c5762f33-da90-45d8-9a0c-b42549b11536', 'Quincho 2', 'quincho', true, 40000, '10:00', '23:59:59')
on conflict (instalacion_id, nombre) do nothing;
