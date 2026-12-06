-- A set remembers the distance unit it was written in
-- (20261206004858_set_distance_unit.sql). distance_unit is a prescription
-- column: every server path that builds sets from other sets carries it, the
-- group rewrites write it, and an imported set takes it from its distanceUnit.
-- Runs as the seeded a@a.com (author) and b@b.com (viewer).
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as author,
       (select id from auth.users where email = 'b@b.com') as viewer,
       (select id from public.exercises where name = 'Back Squat' and is_predefined limit 1) as squat,
       '00000000-0000-4000-8000-00000000f001'::uuid as w,
       '00000000-0000-4000-8000-00000000f002'::uuid as we,
       '00000000-0000-4000-8000-00000000f003'::uuid as w_mile,
       '00000000-0000-4000-8000-00000000f201'::uuid as p,
       '00000000-0000-4000-8000-00000000f202'::uuid as week1,
       '00000000-0000-4000-8000-00000000f204'::uuid as day1,
       '00000000-0000-4000-8000-00000000f205'::uuid as pe,
       '00000000-0000-4000-8000-00000000f211'::uuid as p_mile;
grant select on t to authenticated;

-- A mile in miles, then 600 m in meters, then a set that follows the lifter.
insert into public.workouts (id, user_id, title, date, is_public)
select w, author, 'pgTAP distance unit workout', current_date, true from t;
insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position)
select we, w, author, squat, 0 from t;
insert into public.workout_sets (id, workout_exercise_id, user_id, position, measure, target_amount, weight_mode, distance_unit)
select w_mile, we, author, 0, 'distance', 1609.344, 'none', 'imperial' from t
union all select gen_random_uuid(), we, author, 1, 'distance', 600, 'none', 'metric' from t
union all select gen_random_uuid(), we, author, 2, 'distance', 400, 'none', null from t;

insert into public.programs (id, user_id, name, is_public)
select p, author, 'pgTAP distance unit program', true from t;
insert into public.program_weeks (id, program_id, user_id, week_number, position)
select week1, p, author, 1, 0 from t;
insert into public.program_days (id, program_id, program_week_id, user_id, day_number, title, position)
select day1, p, week1, author, 1, 'Day 1', 0 from t;
insert into public.program_exercises (id, program_day_id, user_id, exercise_id, position)
select pe, day1, author, squat, 0 from t;
insert into public.program_sets (id, program_exercise_id, user_id, position, measure, target_amount, weight_mode, distance_unit)
select p_mile, pe, author, 0, 'distance', 1609.344, 'none', 'imperial' from t
union all select gen_random_uuid(), pe, author, 1, 'distance', 600, 'none', null from t;

-- Each workout's or program's units, in set order; null shows as "-".
create temp view ws_units as
select we.workout_id, w.program_instance_id,
       string_agg(coalesce(ws.distance_unit, '-'), ',' order by we.position, ws.position) as units
from public.workout_sets ws
join public.workout_exercises we on we.id = ws.workout_exercise_id
join public.workouts w on w.id = we.workout_id
group by we.workout_id, w.program_instance_id;

create temp view ps_units as
select pd.program_id,
       string_agg(coalesce(ps.distance_unit, '-'), ',' order by pd.position, pe.position, ps.position) as units
from public.program_sets ps
join public.program_exercises pe on pe.id = ps.program_exercise_id
join public.program_days pd on pd.id = pe.program_day_id
group by pd.program_id;

grant select on ws_units, ps_units to authenticated;

select throws_ok(
  $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, weight_mode, distance_unit)
     select we, author, 9, 'distance', 100, 'none', 'furlongs' from t $$,
  '23514', null, 'workout_sets refuses an unknown distance unit');
select throws_ok(
  $$ insert into public.program_sets (program_exercise_id, user_id, position, measure, target_amount, weight_mode, distance_unit)
     select pe, author, 9, 'distance', 100, 'none', 'furlongs' from t $$,
  '23514', null, 'program_sets refuses an unknown distance unit');

-- ---------------------------------------------------------------------------
-- Copies as the author
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  json_build_object('sub', (select author from t), 'role', 'authenticated')::text, true);
set local role authenticated;

create temp table r_dup on commit drop as select public.duplicate_workout((select w from t), current_date) as id;
select is((select units from ws_units where workout_id = (select id from r_dup)),
  'imperial,metric,-', 'duplicate_workout carries each set''s distance unit');

create temp table r_run on commit drop as select public.start_program((select p from t), current_date) as id;
select is((select string_agg(units, ',') from ws_units where program_instance_id = (select id from r_run)),
  'imperial,-', 'start_program carries the distance unit onto workout sets');

create temp table r_week on commit drop as select public.duplicate_program_week((select week1 from t)) as id;
select is((select units from ps_units where program_id = (select p from t)),
  'imperial,-,imperial,-', 'duplicate_program_week carries the distance unit');

-- ---------------------------------------------------------------------------
-- Group rewrites, as the author
-- ---------------------------------------------------------------------------

select public.replace_workout_set_group(array[(select w_mile from t)], 2,
  '{"weight_mode": "none", "measure": "distance", "target_amount": 804.672, "distance_unit": "imperial"}'::jsonb);
select is((select units from ws_units where workout_id = (select w from t)),
  'imperial,imperial,metric,-', 'replace_workout_set_group writes the distance unit');

-- An app version from before the column sends none: the group follows the lifter.
select public.replace_workout_set_group(
  array(select ws.id from public.workout_sets ws where ws.workout_exercise_id = (select we from t) and ws.position < 2), 1,
  '{"weight_mode": "none", "measure": "distance", "target_amount": 800}'::jsonb);
select ok((select units from ws_units where workout_id = (select w from t)) like '-,%',
  'replace_workout_set_group without a distance unit leaves it null');

select public.replace_program_set_group(array[(select p_mile from t)], 1,
  '{"weight_mode": "none", "measure": "distance", "target_amount": 1000, "distance_unit": "metric"}'::jsonb);
select ok((select units from ps_units where program_id = (select p from t)) like 'metric,%',
  'replace_program_set_group writes the distance unit');

-- ---------------------------------------------------------------------------
-- Copies as the viewer
-- ---------------------------------------------------------------------------

reset role;
select set_config('request.jwt.claims',
  json_build_object('sub', (select viewer from t), 'role', 'authenticated')::text, true);
set local role authenticated;

create temp table r_copy on commit drop as select public.copy_workout((select w from t), current_date, false) as id;
select is((select units from ws_units where workout_id = (select id from r_copy)),
  (select units from ws_units where workout_id = (select w from t)),
  'copy_workout carries each set''s distance unit');

create temp table r_program on commit drop as
select (public.copy_program((select p from t), null) ->> 'program_id')::uuid as id;
select is((select units from ps_units where program_id = (select id from r_program)),
  (select units from ps_units where program_id = (select p from t)),
  'copy_program carries the distance unit');

-- ---------------------------------------------------------------------------
-- Imported sets
-- ---------------------------------------------------------------------------

select is(
  (select array_agg(coalesce(distance_unit, '-') order by set_position)
   from public.ai_import_exercise_sets('{"sets": [
     {"sets": 1, "measure": "distance", "amount": 1609.344, "distanceUnit": "imperial", "noLoad": true},
     {"sets": 1, "measure": "distance", "amount": 600, "noLoad": true}
   ]}'::jsonb)),
  array['imperial', '-'], 'an imported distance set keeps its printed unit; one without follows the lifter');

select is(
  (select distance_unit from public.ai_import_exercise_sets(
     '{"sets": [{"sets": 1, "reps": 5, "weightKg": 100, "distanceUnit": "imperial"}]}'::jsonb)),
  null, 'a reps set never takes a distance unit');

select * from finish();
rollback;
