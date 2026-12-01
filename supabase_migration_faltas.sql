-- Faltas por encuentro (v2.3.2).
-- Correr en Supabase > SQL Editor ANTES de abrir la app nueva con internet:
-- la app sube home_fouls / away_fouls en cada encuentro y, sin estas
-- columnas, la sincronización de encuentros falla.
--
-- 3 faltas en un encuentro = descalificado de la categoría. No hay una
-- columna "descalificado": la app y la web lo deducen de estas faltas.
-- La lectura pública (anon) de matches ya existe, así que la web las ve
-- sin cambios de permisos.

alter table public.matches
  add column if not exists home_fouls integer not null default 0,
  add column if not exists away_fouls integer not null default 0;

alter table public.matches
  drop constraint if exists matches_fouls_check;
alter table public.matches
  add constraint matches_fouls_check
  check (home_fouls between 0 and 3 and away_fouls between 0 and 3);
