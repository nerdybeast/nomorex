-- #231: a lifter's maxes are a current max and an all-time best, not one
-- "PR". Each entry now says what it is:
--   record        a real personal best (every entry before this migration)
--   current       "what I can lift now", entered from the Maxes view
--   from_workout  a current max taken from logged sets (#234/#235)
-- The 1RM a percentage set resolves from is still the latest usable entry,
-- whatever its kind; `kind` only changes how the app labels it.
alter table public.personal_bests
  add column kind text not null default 'record',
  add column source_workout_set_id uuid references public.workout_sets (id) on delete set null;

alter table public.personal_bests
  add constraint personal_bests_kind_check
    check (kind in ('record', 'current', 'from_workout')),
  -- Only an entry taken from a workout points at the set it came from.
  add constraint personal_bests_source_set_check
    check (source_workout_set_id is null or kind = 'from_workout');

create index personal_bests_source_workout_set_id_idx
  on public.personal_bests (source_workout_set_id)
  where source_workout_set_id is not null;

-- The set an entry came from must be the lifter's own, like every other
-- parent link (20261111022449_child_rows_require_owned_parent.sql).
create trigger check_source_workout_set_owner
  after insert or update of source_workout_set_id, user_id on public.personal_bests
  for each row execute function public.check_parent_owner('workout_sets', 'source_workout_set_id');
