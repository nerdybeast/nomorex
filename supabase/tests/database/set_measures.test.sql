-- Sets measured by time, distance or calories (20261205200637_set_measures.sql,
-- #215 stage 1). The constraints reject malformed measures; every server path
-- that builds sets from other sets carries measure, target_amount,
-- target_amount_max and score_measure (and the 'none' load) and never the
-- logged actual_* columns; finish_workout fills the prescribed measure's
-- logged column and never the score. Runs as the seeded a@a.com (author) and
-- b@b.com (viewer).
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);

-- ---------------------------------------------------------------------------
-- Fixtures, written as superuser so ids are known up front.
-- ---------------------------------------------------------------------------

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as author,
       (select id from auth.users where email = 'b@b.com') as viewer,
       (select id from public.exercises where name = 'Back Squat' and is_predefined limit 1) as squat,
       '00000000-0000-4000-8000-00000000e001'::uuid as w,        -- public workout, not started
       '00000000-0000-4000-8000-00000000e002'::uuid as we,
       '00000000-0000-4000-8000-00000000e011'::uuid as w_cal,    -- 15 cal, no load
       '00000000-0000-4000-8000-00000000e012'::uuid as w_reps,   -- 5 × 100 kg
       '00000000-0000-4000-8000-00000000e101'::uuid as live,     -- paused, to finish
       '00000000-0000-4000-8000-00000000e102'::uuid as le,
       '00000000-0000-4000-8000-00000000e201'::uuid as p,        -- public program
       '00000000-0000-4000-8000-00000000e202'::uuid as week1,
       '00000000-0000-4000-8000-00000000e203'::uuid as week2,
       '00000000-0000-4000-8000-00000000e204'::uuid as day1,
       '00000000-0000-4000-8000-00000000e205'::uuid as pe,
       '00000000-0000-4000-8000-00000000e211'::uuid as p_cal;
grant select on t to authenticated;

insert into public.workouts (id, user_id, title, date, is_public)
select w, author, 'pgTAP measures workout', current_date, true from t;
insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position)
select we, w, author, squat, 0 from t;
insert into public.workout_sets (
  id, workout_exercise_id, user_id, position, measure, target_amount, target_amount_max,
  score_measure, target_reps, weight_mode, absolute_weight_kg
)
select w_cal, we, author, 0, 'calories', 15::numeric, null::numeric, null, null::int, 'none', null::numeric from t
union all select gen_random_uuid(), we, author, 1, 'distance', 500, 600, 'time', null, 'none', null from t
union all select gen_random_uuid(), we, author, 2, 'distance', 40, null, 'time', null, 'absolute', 32 from t
union all select w_reps, we, author, 3, 'reps', null, null, null, 5, 'absolute', 100 from t;

-- A live session: three pending sets and one the lifter logged (21 cal in the
-- 1:00 piece, the score), so finishing has something of each kind.
insert into public.workouts (id, user_id, title, date, status, started_at)
select live, author, 'pgTAP measures live', current_date, 'paused', now() - interval '1 hour' from t;
insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position)
select le, live, author, squat, 0 from t;
insert into public.workout_sets (
  workout_exercise_id, user_id, position, measure, target_amount, target_amount_max,
  score_measure, weight_mode, absolute_weight_kg, status, actual_calories, logged_at
)
select le, author, 0, 'calories', 15::numeric, null::numeric, null, 'none', null::numeric, 'pending', null::numeric, null::timestamptz from t
union all select le, author, 1, 'distance', 500, 600, 'time', 'none', null, 'pending', null, null from t
union all select le, author, 2, 'time', 60, null, 'calories', 'none', null, 'done', 21, now() from t
union all select le, author, 3, 'distance', 40, null, 'time', 'absolute', 32, 'pending', null, null from t;

insert into public.programs (id, user_id, name, is_public)
select p, author, 'pgTAP measures program', true from t;
insert into public.program_weeks (id, program_id, user_id, week_number, position)
select week1, p, author, 1, 0 from t
union all select week2, p, author, 2, 1 from t;
insert into public.program_days (id, program_id, program_week_id, user_id, day_number, title, position)
select day1, p, week1, author, 1, 'Day 1', 0 from t;
insert into public.program_exercises (id, program_day_id, user_id, exercise_id, position)
select pe, day1, author, squat, 0 from t;
insert into public.program_sets (
  id, program_exercise_id, user_id, position, measure, target_amount, target_amount_max,
  score_measure, weight_mode
)
select p_cal, pe, author, 0, 'calories', 15::numeric, null::numeric, null, 'none' from t
union all select gen_random_uuid(), pe, author, 1, 'distance', 500, 600, 'time', 'none' from t;

-- One line per set, "measure|amount|max|score|load", in order. Owned by the
-- superuser, so reading through them isn't limited by RLS.
create temp view ws_summary as
select we.workout_id, w.program_instance_id,
       string_agg(format('%s|%s|%s|%s|%s', ws.measure, ws.target_amount, ws.target_amount_max,
                         ws.score_measure, ws.weight_mode), ',' order by we.position, ws.position) as sets,
       bool_and(ws.actual_duration_s is null and ws.actual_distance_m is null
                and ws.actual_calories is null) as no_actuals
from public.workout_sets ws
join public.workout_exercises we on we.id = ws.workout_exercise_id
join public.workouts w on w.id = we.workout_id
group by we.workout_id, w.program_instance_id;

create temp view ps_summary as
select pd.program_id, pd.program_week_id, pd.id as day_id, pe.program_session_id,
       string_agg(format('%s|%s|%s|%s|%s', ps.measure, ps.target_amount, ps.target_amount_max,
                         ps.score_measure, ps.weight_mode), ',' order by pe.position, ps.position) as sets
from public.program_sets ps
join public.program_exercises pe on pe.id = ps.program_exercise_id
join public.program_days pd on pd.id = pe.program_day_id
group by pd.program_id, pd.program_week_id, pd.id, pe.program_session_id;

grant select on ws_summary, ps_summary to authenticated;

-- ---------------------------------------------------------------------------
-- Defaults and constraints
-- ---------------------------------------------------------------------------

select col_default_is('public', 'workout_sets', 'measure', 'reps'::text, 'workout sets default to reps');
select col_default_is('public', 'program_sets', 'measure', 'reps'::text, 'program sets default to reps');
select is((select distance_unit from public.profiles where id = (select author from t)),
  'metric', 'an existing profile reads as metric');

create temp table bad (label text, stmt text) on commit drop;
insert into bad values
  ('an unknown measure',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, weight_mode)
      select we, author, 9, 'watts', 200, 'none' from t $$),
  ('a non-reps set without an amount',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, weight_mode)
      select we, author, 9, 'calories', 'none' from t $$),
  ('a reps set with an amount',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, target_reps, target_amount, weight_mode)
      select we, author, 9, 5, 15, 'none' from t $$),
  ('a non-reps set with target reps',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, target_reps, weight_mode)
      select we, author, 9, 'time', 60, 5, 'none' from t $$),
  ('a score the same as the measure',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, score_measure, weight_mode)
      select we, author, 9, 'time', 60, 'time', 'none' from t $$),
  ('a time under 1 s',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, weight_mode)
      select we, author, 9, 'time', 0.5, 'none' from t $$),
  ('a time over 24 h',
   $$ insert into public.program_sets (program_exercise_id, user_id, position, measure, target_amount, weight_mode)
      select pe, author, 9, 'time', 86401, 'none' from t $$),
  ('a distance of 0',
   $$ insert into public.program_sets (program_exercise_id, user_id, position, measure, target_amount, weight_mode)
      select pe, author, 9, 'distance', 0, 'none' from t $$),
  ('more than 10,000 calories',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, weight_mode)
      select we, author, 9, 'calories', 10001, 'none' from t $$),
  ('a range top above the measure''s bound',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, target_amount_max, weight_mode)
      select we, author, 9, 'distance', 500, 1000001, 'none' from t $$),
  ('a range top below its bottom',
   $$ insert into public.program_sets (program_exercise_id, user_id, position, measure, target_amount, target_amount_max, weight_mode)
      select pe, author, 9, 'calories', 15, 12, 'none' from t $$),
  ('a range top on a reps set',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, target_reps, target_amount_max, weight_mode)
      select we, author, 9, 5, 15, 'none' from t $$),
  ('a no-load set with a load',
   $$ insert into public.workout_sets (workout_exercise_id, user_id, position, measure, target_amount, weight_mode, absolute_weight_kg)
      select we, author, 9, 'calories', 15, 'none', 20 from t $$),
  ('a negative logged distance',
   $$ update public.workout_sets set actual_distance_m = -1 where id = (select w_cal from t) $$),
  ('an exercise default load that isn''t one',
   $$ update public.exercises set default_load = 'heavy' where id = (select squat from t) $$),
  ('an exercise default score equal to its default measure',
   $$ update public.exercises set default_measure = 'time', default_score_measure = 'time' where id = (select squat from t) $$),
  ('an exercise default score of reps with no default measure',
   $$ update public.exercises set default_score_measure = 'reps' where id = (select squat from t) $$),
  ('an exercise distance unit that isn''t one',
   $$ update public.exercises set distance_unit = 'furlongs' where id = (select squat from t) $$),
  ('a profile distance unit that isn''t one',
   $$ update public.profiles set distance_unit = 'furlongs' where id = (select author from t) $$);

select throws_ok(stmt, '23514', null, label || ' is rejected') from bad order by label;

select lives_ok(
  $$ update public.exercises
     set default_measure = 'distance', default_score_measure = 'time',
         default_load = 'none', distance_unit = 'metric'
     where id = (select squat from t) $$,
  'an exercise takes a default measure, score, load and distance unit');

-- ---------------------------------------------------------------------------
-- Copies as the author: duplicate_workout, start_program and the program
-- editor RPCs
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  json_build_object('sub', (select author from t), 'role', 'authenticated')::text, true);
set local role authenticated;

-- Each RPC runs once, into its own table: called inside a WHERE it would run
-- again for every row it's compared with.
create temp table r_dup on commit drop as select public.duplicate_workout((select w from t), current_date) as id;
select is(
  (select sets from ws_summary where workout_id = (select id from r_dup)),
  'calories|15|||none,distance|500|600|time|none,distance|40||time|absolute,reps||||absolute',
  'duplicate_workout carries every set''s measure, amount, range, score and load');

create temp table r_run on commit drop as select public.start_program((select p from t), current_date) as id;
select is(
  (select string_agg(sets, ',') from ws_summary where program_instance_id = (select id from r_run)),
  'calories|15|||none,distance|500|600|time|none',
  'start_program carries the measures onto workout sets');

create temp table r_week on commit drop as select public.duplicate_program_week((select week1 from t)) as id;
select is(
  (select sets from ps_summary where program_week_id = (select id from r_week)),
  'calories|15|||none,distance|500|600|time|none',
  'duplicate_program_week carries the measures');

create temp table r_day on commit drop as
select (public.copy_program_day((select day1 from t), array[(select week2 from t)]))[1] as id;
select is(
  (select sets from ps_summary where day_id = (select id from r_day)),
  'calories|15|||none,distance|500|600|time|none',
  'copy_program_day carries the measures');

create temp table r_session on commit drop as
select public.duplicate_program_session(
  (select program_session_id from public.program_exercises where id = (select pe from t))) as id;
select is(
  (select sets from ps_summary where program_session_id = (select id from r_session)),
  'calories|15|||none,distance|500|600|time|none',
  'duplicate_program_session carries the measures');

-- ---------------------------------------------------------------------------
-- finish_workout
-- ---------------------------------------------------------------------------

create temp table next_instance on commit drop as
select public.finish_workout((select live from t), null, current_date) as id;

select results_eq(
  $$ select ws.status, ws.actual_reps, ws.actual_duration_s, ws.actual_distance_m,
            ws.actual_calories, ws.actual_weight_kg
     from public.workout_sets ws
     join public.workout_exercises we on we.id = ws.workout_exercise_id
     where we.workout_id = (select live from t)
     order by ws.position $$,
  $$ values ('done', null::int, null::numeric, null::numeric, 15::numeric, null::numeric),
            ('done', null, null, 500, null, null),
            ('done', null, 60, null, 21, null),
            ('done', null, null, 40, null, 32) $$,
  'finish fills the prescribed measure from the bottom of its range, keeps a logged score, never fills a score, and leaves a no-load set without a weight');

select is(
  (select sets from ws_summary where workout_id = (select id from next_instance)),
  'calories|15|||none,distance|500|600|time|none,time|60||calories|none,distance|40||time|absolute',
  'the next instance carries the measures');

select ok(
  (select no_actuals from ws_summary where workout_id = (select id from next_instance)),
  'the next instance copies no logged results');

-- ---------------------------------------------------------------------------
-- Copies as the viewer: copy_workout and copy_program
-- ---------------------------------------------------------------------------

reset role;
select set_config('request.jwt.claims',
  json_build_object('sub', (select viewer from t), 'role', 'authenticated')::text, true);
set local role authenticated;

create temp table r_copy on commit drop as select public.copy_workout((select w from t), current_date, false) as id;
select is(
  (select sets from ws_summary where workout_id = (select id from r_copy)),
  'calories|15|||none,distance|500|600|time|none,distance|40||time|absolute,reps||||absolute',
  'copy_workout carries the measures');

-- By now the author's program holds the original day and the copies made
-- above; every one of them is the same two sets.
create temp table r_program on commit drop as
select (public.copy_program((select p from t), null) ->> 'program_id')::uuid as id;
select is(
  (select array_agg(distinct sets) from ps_summary where program_id = (select id from r_program)),
  array['calories|15|||none,distance|500|600|time|none'],
  'copy_program carries the measures');

-- ---------------------------------------------------------------------------
-- Group rewrites, as the author
-- ---------------------------------------------------------------------------

reset role;
select set_config('request.jwt.claims',
  json_build_object('sub', (select author from t), 'role', 'authenticated')::text, true);
set local role authenticated;

select public.replace_workout_set_group(
  array[(select w_cal from t)], 2,
  '{"weight_mode": "none", "measure": "calories", "target_amount": 12,
    "target_amount_max": 15, "score_measure": "time"}'::jsonb);

select is(
  (select sets from ws_summary where workout_id = (select w from t)),
  'calories|12|15|time|none,calories|12|15|time|none,distance|500|600|time|none,distance|40||time|absolute,reps||||absolute',
  'replace_workout_set_group writes the measure, range and score');

-- An app version from before measures sends no measure: the group stays reps.
select public.replace_workout_set_group(
  array[(select w_reps from t)], 1,
  '{"weight_mode": "absolute", "absolute_weight_kg": 100, "target_reps": 3}'::jsonb);

select ok(
  (select sets from ws_summary where workout_id = (select w from t)) like '%,reps||||absolute',
  'replace_workout_set_group without a measure writes reps');

select public.replace_program_set_group(
  array[(select p_cal from t)], 1,
  '{"weight_mode": "none", "measure": "time", "target_amount": 30, "score_measure": "calories"}'::jsonb);

select is(
  (select sets from ps_summary
   where program_session_id = (select program_session_id from public.program_exercises
                               where id = (select pe from t))),
  'time|30||calories|none,distance|500|600|time|none',
  'replace_program_set_group writes the measure and score');

select * from finish();
rollback;
