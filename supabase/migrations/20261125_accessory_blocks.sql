-- Ejecutar DESPUÉS de 20261124_mobility_blocks.sql. Conserva todos los bloques existentes.
begin;
alter table public.mobility_blocks drop constraint if exists mobility_blocks_kind_check;
alter table public.mobility_blocks add constraint mobility_blocks_kind_check
  check (kind in ('warmup', 'accessory', 'stretching'));
alter table public.mobility_blocks add column if not exists lift text
  check (lift in ('squat', 'bench', 'deadlift'));
commit;
notify pgrst, 'reload schema';
