-- #249: a PR and the current max are separate things. A PR (worked out by
-- the app: the heaviest weight lifted) can be saved while the lifter keeps
-- the current max their percentages come from, and a PR can come from a
-- workout.
--
--   sets_current_max  whether the entry takes part in working out the
--                     current max. Existing and new entries do by default, so
--                     nothing changes for them.
--   current_max_on    the day it became the current max, when that isn't the
--                     day it was lifted: a PR from 2019 entered today and used
--                     as the current max. Null means `date`.
--
-- The current max is the latest usable entry with sets_current_max, by
-- coalesce(current_max_on, date), then created_at.
alter table public.personal_bests
  add column sets_current_max boolean not null default true,
  add column current_max_on date;

alter table public.personal_bests
  add constraint personal_bests_current_max_on_check
    check (current_max_on is null or sets_current_max);

-- A PR taken from a finished workout points at its set too, not only a
-- current max accepted from one.
alter table public.personal_bests
  drop constraint personal_bests_source_set_check,
  add constraint personal_bests_source_set_check
    check (source_workout_set_id is null or kind in ('record', 'from_workout'));
