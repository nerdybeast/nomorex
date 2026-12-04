-- Finishing a workout assumes every set the lifter didn't log or skip was done
-- as prescribed, and writes that down (20261203040658_workout_set_status.sql):
-- the bottom of a rep range, the fixed load, or the percentage load the app
-- resolved. Logged values and skipped sets are left alone. Runs as the seeded
-- a@a.com; the cross-user refusal is in rls_rpcs.test.sql.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as a,
       (select id from public.exercises where name = 'Back Squat' and is_predefined limit 1) as squat,
       '00000000-0000-4000-8000-00000000f001'::uuid as live,
       '00000000-0000-4000-8000-00000000f002'::uuid as unstarted,
       '00000000-0000-4000-8000-00000000f011'::uuid as ex,
       '00000000-0000-4000-8000-00000000f012'::uuid as ex2,
       '00000000-0000-4000-8000-00000000f101'::uuid as s_abs,      -- pending, absolute 100 kg × 5
       '00000000-0000-4000-8000-00000000f102'::uuid as s_pct,      -- pending, 70% × 3–5
       '00000000-0000-4000-8000-00000000f103'::uuid as s_pct_none, -- pending, 70%, nothing resolved
       '00000000-0000-4000-8000-00000000f104'::uuid as s_open,     -- pending, open load × 8
       '00000000-0000-4000-8000-00000000f105'::uuid as s_logged,   -- done, logged 4 × 95
       '00000000-0000-4000-8000-00000000f106'::uuid as s_skipped,  -- skipped
       '00000000-0000-4000-8000-00000000f107'::uuid as s_pct_logged, -- done, 70%, logged 4 × 79.4
       '00000000-0000-4000-8000-00000000f201'::uuid as s_unstarted;
grant select on t to authenticated;

insert into public.workouts (id, user_id, title, date, status, started_at)
select live, a, 'pgTAP logging live', current_date, 'paused', now() - interval '1 hour' from t
union all select unstarted, a, 'pgTAP logging not started', current_date, 'not_started', null from t;
insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position)
select ex, live, a, squat, 0 from t
union all select ex2, unstarted, a, squat, 0 from t;
insert into public.workout_sets (
  id, workout_exercise_id, user_id, position, target_reps, target_reps_max, weight_mode,
  percentage, absolute_weight_kg, status, actual_reps, actual_weight_kg, logged_at
)
select s_abs, ex, a, 0, 5, null::int, 'absolute', null::numeric, 100::numeric, 'pending', null::int, null::numeric, null::timestamptz from t
union all select s_pct, ex, a, 1, 3, 5, 'percentage', 70, null, 'pending', null, null, null from t
union all select s_pct_none, ex, a, 2, 3, null, 'percentage', 70, null, 'pending', null, null, null from t
union all select s_open, ex, a, 3, 8, null, 'open', null, null, 'pending', null, null, null from t
union all select s_logged, ex, a, 4, 5, null, 'absolute', null, 100, 'done', 4, 95, now() from t
union all select s_skipped, ex, a, 5, 5, null, 'absolute', null, 100, 'skipped', null, null, now() from t
union all select s_pct_logged, ex, a, 6, 3, null, 'percentage', 70, null, 'done', 4, 79.4, now() from t
union all select s_unstarted, ex2, a, 0, 5, null, 'absolute', null, 100, 'pending', null, null, null from t;

select set_config('request.jwt.claims', json_build_object('sub', (select a from t), 'role', 'authenticated')::text, true);
set local role authenticated;

select public.finish_workout(
  (select live from t), null, current_date,
  jsonb_build_array(
    jsonb_build_object('set_id', (select s_pct from t), 'weight_kg', 72.5,
                       'one_rep_max_kg', 103.6, 'one_rep_max_estimated', true),
    jsonb_build_object('set_id', (select s_pct_logged from t), 'weight_kg', 67.5, 'one_rep_max_kg', 96.4),
    -- No load and a 1RM of zero: nothing to save.
    jsonb_build_object('set_id', (select s_pct_none from t), 'one_rep_max_kg', 0),
    -- Another workout's set: never touched through this one.
    jsonb_build_object('set_id', (select s_unstarted from t), 'weight_kg', 1)
  )
);

create function pg_temp.row_of(p_id uuid) returns text language sql as $$
  select row(status, actual_reps, actual_weight_kg, logged_at is not null)::text
  from public.workout_sets where id = p_id
$$;

select is((select status from public.workouts where id = (select live from t)), 'finished', 'the workout finishes');
select is(pg_temp.row_of((select s_abs from t)), row('done', 5, 100::numeric, false)::text,
  'an unlogged fixed-load set is saved done with its prescribed reps and load');
select is(pg_temp.row_of((select s_pct from t)), row('done', 3, 72.5::numeric, false)::text,
  'an unlogged percentage set takes the resolved load and the bottom of its rep range');
select is(pg_temp.row_of((select s_pct_none from t)), row('done', 3, null::numeric, false)::text,
  'a percentage set with nothing resolved keeps a null weight');
select is(pg_temp.row_of((select s_open from t)), row('done', 8, null::numeric, false)::text,
  'an unlogged open-load set is done with its reps and no weight');
select is(pg_temp.row_of((select s_logged from t)), row('done', 4, 95::numeric, true)::text,
  'a logged set keeps what was logged');
select is(pg_temp.row_of((select s_skipped from t)), row('skipped', null::int, null::numeric, true)::text,
  'a skipped set stays skipped with nothing recorded');
select is(pg_temp.row_of((select s_unstarted from t)), row('pending', null::int, null::numeric, false)::text,
  'a set of another workout named in p_resolved is untouched');

-- What each percentage set was prescribed is kept (20261203050240).
select is((select resolved_weight_kg from public.workout_sets where id = (select s_pct from t)), 72.5::numeric,
  'an unlogged percentage set keeps its resolved load');
select is(
  (select row(actual_weight_kg, resolved_weight_kg)::text from public.workout_sets where id = (select s_pct_logged from t)),
  row(79.4::numeric, 67.5::numeric)::text,
  'a logged percentage set keeps what was lifted and what was prescribed');
select is((select resolved_weight_kg from public.workout_sets where id = (select s_abs from t)), null::numeric,
  'a fixed-load set stores no resolved load');

-- And the 1RM it came from (20261203052248).
select is(
  (select row(basis_one_rep_max_kg, basis_one_rep_max_estimated)::text from public.workout_sets where id = (select s_pct from t)),
  row(103.6::numeric, true)::text,
  'a percentage set keeps the 1RM it was resolved from, and whether it was estimated');
select is(
  (select row(basis_one_rep_max_kg, basis_one_rep_max_estimated)::text from public.workout_sets where id = (select s_pct_logged from t)),
  row(96.4::numeric, false)::text,
  'a logged percentage set keeps it too; estimated defaults to false');
select is(
  (select row(basis_one_rep_max_kg, basis_one_rep_max_estimated)::text from public.workout_sets where id = (select s_pct_none from t)),
  row(null::numeric, null::boolean)::text,
  'a 1RM that is not positive is not saved');

-- Finishing again (the workout is no longer live) fills nothing.
reset role;
update public.workout_sets set status = 'pending', actual_reps = null, actual_weight_kg = null
where id = (select s_abs from t);
set local role authenticated;
select public.finish_workout((select live from t), null, current_date);
select is(pg_temp.row_of((select s_abs from t)), row('pending', null::int, null::numeric, false)::text,
  'a workout that is not live is not filled in');

-- The 3-argument call the app made before p_resolved still works.
reset role;
update public.workouts set status = 'in_progress', finished_at = null where id = (select live from t);
set local role authenticated;
select lives_ok(
  $$ select public.finish_workout((select live from t), null, current_date) $$,
  'finish_workout still accepts the call without p_resolved');
select is(pg_temp.row_of((select s_abs from t)), row('done', 5, 100::numeric, false)::text,
  'and fills fixed loads without it');

-- The status check refuses anything else.
reset role;
select throws_ok(
  $$ update public.workout_sets set status = 'maybe' where id = (select s_abs from t) $$,
  '23514', null, 'status is pending, done or skipped');

select * from finish();
rollback;
