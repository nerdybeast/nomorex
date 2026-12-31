-- log_finished_workout: a workout that was never started, saved as finished
-- in one step (#267). Runs as the seeded a@a.com, with b@b.com for the
-- refusal.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(37);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as a,
       (select id from auth.users where email = 'b@b.com') as b,
       (select id from public.exercises where is_predefined limit 1) as ex,
       now() as n;
grant select on t to authenticated;

create function pg_temp.w(i int) returns uuid language sql as $$
  select ('00000000-0000-4000-8000-0000000267' || lpad(i::text, 2, '0'))::uuid
$$;
-- Set s of workout i.
create function pg_temp.s(i int, s int) returns uuid language sql as $$
  select ('00000000-0000-4000-8000-00002671' || lpad(i::text, 2, '0') || lpad(s::text, 2, '0'))::uuid
$$;
-- Saves workout i as done yesterday, from 26 to 25 hours ago.
create function pg_temp.log(i int, logged jsonb default '[]'::jsonb) returns uuid language sql as $$
  select public.log_finished_workout(pg_temp.w(i), n - interval '26 hours', n - interval '25 hours',
    current_date - 1, current_date, p_logged => logged) from t
$$;
create function pg_temp.done(i int, s int) returns text language sql as $$
  select row(status, actual_reps, actual_weight_kg, actual_rpe, logged_at)::text
  from public.workout_sets where id = pg_temp.s(i, s)
$$;

-- 1: the main case. 2: nothing logged. 3: a program run's. 4: archived.
-- 5: in progress. 6: every refusal. 7: another user's caller. 8 and 9: two
-- sessions of one workout, 9 live. 10: another workout to borrow a set from.
insert into public.workouts (id, user_id, title, date, notes, status, started_at, is_archived, workout_group_id)
select pg_temp.w(i), a, 'pgTAP log ' || i, current_date, 'Old description',
       case when i in (5, 9) then 'in_progress' else 'not_started' end,
       case when i in (5, 9) then n end,
       i = 4,
       pg_temp.w(case when i = 9 then 8 else i end)
from t, generate_series(1, 10) i;

with p as (
  insert into public.programs (user_id, name) select a, 'pgTAP log program' from t returning id, user_id
), r as (
  insert into public.program_instances (program_id, user_id, started_at)
  select id, user_id, current_date from p returning id
)
update public.workouts set program_instance_id = (select id from r) where id = pg_temp.w(3);

insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position)
select pg_temp.s(i, 0), pg_temp.w(i), a, ex, 0 from t, generate_series(1, 10) i;
-- Sets 1 to 3 are 5 × 100 kg, 4 is 75%, 5 has no prescribed load.
insert into public.workout_sets
  (id, workout_exercise_id, user_id, position, target_reps, weight_mode, absolute_weight_kg, percentage)
select pg_temp.s(i, s), pg_temp.s(i, 0), a, s, 5,
       case s when 4 then 'percentage' when 5 then 'open' else 'absolute' end,
       case when s <= 3 then 100 end, case when s = 4 then 75 end
from t, generate_series(1, 10) i, generate_series(1, 5) s;
-- Set 6 of workout 1 is timed.
insert into public.workout_sets
  (id, workout_exercise_id, user_id, position, weight_mode, measure, target_amount)
select pg_temp.s(1, 6), pg_temp.s(1, 0), a, 6, 'none', 'time', 60 from t;

select set_config('request.jwt.claims', json_build_object('sub', (select a from t), 'role', 'authenticated')::text, true);
set local role authenticated;

-- ---------------------------------------------------------------------------
-- The main case
-- ---------------------------------------------------------------------------

create temp table made as
select public.log_finished_workout(
  pg_temp.w(1), n - interval '26 hours', n - interval '25 hours', current_date - 1, current_date,
  p_session_notes => 'Felt good',
  p_resolved => jsonb_build_array(jsonb_build_object(
    'set_id', pg_temp.s(1, 4), 'weight_kg', 90, 'one_rep_max_kg', 120, 'one_rep_max_estimated', true)),
  p_logged => jsonb_build_array(
    jsonb_build_object('set_id', pg_temp.s(1, 1)),
    jsonb_build_object('set_id', pg_temp.s(1, 2), 'reps', 4, 'weight_kg', 102.5, 'rpe', 9),
    jsonb_build_object('set_id', pg_temp.s(1, 3), 'status', 'skipped', 'reps', 5, 'rpe', 8),
    jsonb_build_object('set_id', pg_temp.s(1, 6), 'duration_s', 75)),
  p_title => '  Squat strength ', p_notes => 'New description') as id
from t;

select is((select row(status, started_at, finished_at, total_paused_seconds, paused_at is null)::text
           from public.workouts where id = pg_temp.w(1)),
  (select row('finished', n - interval '26 hours', n - interval '25 hours', 0, true)::text from t),
  'the workout is finished at the given times');
select is((select date from public.workouts where id = pg_temp.w(1)), current_date - 1,
  'it''s dated the day it was done');
select is((select row(title, notes, session_notes)::text from public.workouts where id = pg_temp.w(1)),
  row('Squat strength', 'New description', 'Felt good')::text,
  'the name, description and session notes are saved');

select is(pg_temp.done(1, 1), (select row('done', 5, 100, null::numeric(3,1), n - interval '25 hours')::text from t),
  'a logged set without values is as prescribed, and logged at the finish time');
select is(pg_temp.done(1, 2), (select row('done', 4, 102.5, 9.0, n - interval '25 hours')::text from t),
  'a logged set keeps what was entered');
select is(pg_temp.done(1, 3),
  (select row('skipped', null::int, null::numeric, null::numeric(3,1), n - interval '25 hours')::text from t),
  'a skipped set keeps no values');
select is(pg_temp.done(1, 4), row('done', 5, 90, null::numeric(3,1), null::timestamptz)::text,
  'a set not logged is filled in as prescribed, from the resolved load, and isn''t marked logged');
select is((select row(resolved_weight_kg, basis_one_rep_max_kg, basis_one_rep_max_estimated)::text
           from public.workout_sets where id = pg_temp.s(1, 4)), row(90, 120, true)::text,
  'the 1RM behind a percentage load is stored');
select is(pg_temp.done(1, 5), row('done', 5, null::numeric, null::numeric(3,1), null::timestamptz)::text,
  'a set with no prescribed load keeps no weight');
select is((select row(status, actual_duration_s, actual_reps)::text from public.workout_sets where id = pg_temp.s(1, 6)),
  row('done', 75, null::int)::text, 'a timed set keeps its time');

select is((select count(*)::int from public.workouts where workout_group_id = pg_temp.w(1)), 2,
  'there''s one history entry and one next instance');
select is((select row(status, date, title, notes, session_notes, started_at)::text
           from public.workouts where id = (select id from made)),
  row('not_started', current_date, 'Squat strength', 'New description', null::text, null::timestamptz)::text,
  'the next instance has the new name and description, dated today, and no session notes');
select is((select count(*)::int from public.workout_sets ws join public.workout_exercises we on we.id = ws.workout_exercise_id
           where we.workout_id = (select id from made)
             and (ws.status <> 'pending' or ws.logged_at is not null or ws.actual_reps is not null or ws.actual_rpe is not null)), 0,
  'and nothing logged on it');

-- ---------------------------------------------------------------------------
-- Defaults, and a program run's workout
-- ---------------------------------------------------------------------------

select isnt(public.log_finished_workout(pg_temp.w(2), n - interval '1 hour', n + interval '2 minutes', current_date, current_date,
    p_resolved => null, p_logged => null, p_title => '  ', p_notes => ' '), null,
  'nothing logged still saves') from t;
select is((select row(title, notes, finished_at)::text from public.workouts where id = pg_temp.w(2)),
  (select row('pgTAP log 2', null::text, n)::text from t),
  'a blank name is ignored, a blank description clears it, and a fast clock is taken as now');
select is((select count(*)::int from public.workout_sets ws where ws.workout_exercise_id = pg_temp.s(2, 0)
           and ws.status = 'done' and ws.logged_at is null), 5, 'every set is done as prescribed');

select is(pg_temp.log(3), null, 'a program run''s workout makes no next instance');
select is((select row(status, date, notes, (select count(*) from public.workouts w where w.workout_group_id = pg_temp.w(3)))::text
           from public.workouts where id = pg_temp.w(3)),
  row('finished', current_date - 1, 'Old description', 1)::text,
  'it''s finished on the day it was done, and an omitted description is kept');

-- ---------------------------------------------------------------------------
-- Refusals, each leaving the workout as it was
-- ---------------------------------------------------------------------------

select throws_like($$ select pg_temp.log(4) $$, 'archived:%', 'an archived workout is refused');
select throws_like($$ select pg_temp.log(5) $$, 'already_started:%', 'a workout in progress is refused');
select throws_like($$ select pg_temp.log(1) $$, 'already_started:%', 'saving twice is refused');
select throws_like($$ select pg_temp.log(8) $$, 'already_started:%', 'refused while another session of it is live');

select throws_like(
  $$ select public.log_finished_workout(pg_temp.w(6), n - interval '1 hour', n + interval '10 minutes', current_date, current_date) from t $$,
  'invalid_times:%', 'a finish in the future is refused');
select throws_like(
  $$ select public.log_finished_workout(pg_temp.w(6), n - interval '1 hour', n - interval '1 hour', current_date, current_date) from t $$,
  'invalid_times:%', 'a finish at the start is refused');
select throws_like(
  $$ select public.log_finished_workout(pg_temp.w(6), null, n, current_date, current_date) from t $$,
  'invalid_times:%', 'a missing start is refused');
select throws_like(
  $$ select public.log_finished_workout(pg_temp.w(6), n - interval '1 hour', n, null, current_date) from t $$,
  'invalid_times:%', 'a missing date is refused');

select throws_like(
  $$ select pg_temp.log(6, jsonb_build_array(jsonb_build_object('set_id', pg_temp.s(6, 1)), jsonb_build_object('set_id', pg_temp.s(10, 1)))) $$,
  'invalid_sets:%', 'a set from another workout is refused');
select throws_like(
  $$ select pg_temp.log(6, jsonb_build_array(jsonb_build_object('set_id', pg_temp.s(6, 1)), jsonb_build_object('set_id', pg_temp.s(6, 1), 'reps', 3))) $$,
  'invalid_sets:%', 'a set listed twice is refused');
select throws_like(
  $$ select pg_temp.log(6, jsonb_build_array(jsonb_build_object('set_id', pg_temp.s(6, 1), 'status', 'pending'))) $$,
  'invalid_sets:%', 'an unknown status is refused');
select throws_like($$ select pg_temp.log(6, '[{"reps": 5}]') $$, 'invalid_sets:%', 'a result without a set is refused');
select throws_ok(
  $$ select pg_temp.log(6, jsonb_build_array(jsonb_build_object('set_id', pg_temp.s(6, 1), 'rpe', 11))) $$,
  '23514', null, 'an RPE over 10 is refused');

select is((select row(status, started_at, finished_at, date, title, notes)::text from public.workouts where id = pg_temp.w(6)),
  row('not_started', null::timestamptz, null::timestamptz, current_date, 'pgTAP log 6', 'Old description')::text,
  'a refused workout is unchanged');
select is((select count(*)::int from public.workout_sets where workout_exercise_id = pg_temp.s(6, 0)
           and (status <> 'pending' or logged_at is not null or actual_reps is not null)), 0, 'and so are its sets');
select is((select status from public.workout_sets where id = pg_temp.s(10, 1)), 'pending',
  'and the other workout''s set');

select set_config('request.jwt.claims', json_build_object('sub', (select b from t), 'role', 'authenticated')::text, true);
select throws_like($$ select pg_temp.log(7) $$, 'not_found:%', 'another user''s workout is refused');
reset role;
select is((select status from public.workouts where id = pg_temp.w(7)), 'not_started', 'and left alone');

select is(has_function_privilege('anon',
    'public.log_finished_workout(uuid, timestamptz, timestamptz, date, date, text, jsonb, jsonb, text, text)', 'execute'), false,
  'signed-out callers can''t log a workout');

select * from finish();
rollback;
