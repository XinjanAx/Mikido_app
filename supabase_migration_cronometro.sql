-- v2.8.1: cronómetro por categoría.
-- Correr en el SQL Editor de Supabase ANTES de usar la app 2.8.1
-- (sin estas columnas no se pueden subir categorías nuevas ni editadas).
alter table public.tournaments
  add column if not exists round_seconds integer,
  add column if not exists rounds integer,
  add column if not exists rest_seconds integer;

alter table public.tournaments drop constraint if exists tournaments_clock_check;
alter table public.tournaments add constraint tournaments_clock_check check (
  (round_seconds is null or round_seconds between 30 and 1800) and
  (rounds is null or rounds between 1 and 12) and
  (rest_seconds is null or rest_seconds between 15 and 300)
);