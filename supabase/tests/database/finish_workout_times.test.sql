-- finish_workout with start and finish times corrected on the Finish screen
-- (#254). Runs as the seeded a@a.com, with b@b.com for the refusal.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as a,
       (select id from auth.users where email = 'b@b.com') as b,
       now() as n;
grant select on t to authenticated;

create function pg_temp.w(i int) returns uuid language sql as $$
  select ('00000000-0000-4000-8000-0000000254' || lpad(i::text, 2, '0'))::uuid
$$;
create function pg_temp.times(i int) returns text language sql as $$
  select row(status, started_at, finished_at, total_paused_seconds, paused_at is null)::text
  from public.workouts where id = pg_temp.w(i)
$$;

-- Each started 14 hours ago and was paused an hour ago, with 10 minutes of
-- earlier pauses.
insert into public.workouts (id, user_id, title, date, status, started_at, paused_at, total_paused_seconds)
select pg_temp.w(i), a, 'pgTAP times ' || i, current_date, 'paused', n - interval '14 hours', n - interval '1 hour', 600
from t, generate_series(1, 6) i;

select set_config('request.jwt.claims', json_build_object('sub', (select a from t), 'role', 'authenticated')::text, true);
set local role authenticated;

select public.finish_workout(pg_temp.w(1), 'notes', current_date);
select is(pg_temp.times(1), (select row('finished', n - interval '14 hours', n - interval '1 hour', 600, true)::text from t),
  'without times, the workout finishes when it was paused, as before');

select isnt(
  public.finish_workout(pg_temp.w(2), null, current_date, '[]'::jsonb, n - interval '15 hours', n - interval '13 hours'),
  null, 'corrected times still make the next instance') from t;
select is(pg_temp.times(2), (select row('finished', n - interval '15 hours', n - interval '13 hours', 600, true)::text from t),
  'both corrected times are saved, and paused time that fits is kept');

select public.finish_workout(pg_temp.w(3), null, current_date, '[]'::jsonb, n - interval '2 hours', null) from t;
select is(pg_temp.times(3), (select row('finished', n - interval '2 hours', n - interval '1 hour', 600, true)::text from t),
  'only the start corrected: it finishes when it was paused');

select public.finish_workout(pg_temp.w(4), null, current_date, '[]'::jsonb, null, n - interval '835 minutes') from t;
select is(pg_temp.times(4), (select row('finished', n - interval '14 hours', n - interval '835 minutes', 0, true)::text from t),
  'paused time that no longer fits goes to 0');

select throws_like(
  $$ select public.finish_workout(pg_temp.w(5), null, current_date, '[]'::jsonb, null, n - interval '14 hours') from t $$,
  'invalid_times:%', 'a finish at the start is refused');
select throws_like(
  $$ select public.finish_workout(pg_temp.w(5), null, current_date, '[]'::jsonb, n - interval '30 minutes', null) from t $$,
  'invalid_times:%', 'a start after the finish is refused');
select throws_like(
  $$ select public.finish_workout(pg_temp.w(5), null, current_date, '[]'::jsonb, null, n + interval '10 minutes') from t $$,
  'invalid_times:%', 'a finish in the future is refused');
select is((select status from public.workouts where id = pg_temp.w(5)), 'paused', 'a refused workout stays open');

select public.finish_workout(pg_temp.w(5), null, current_date, '[]'::jsonb, null, n + interval '2 minutes') from t;
select is((select finished_at from public.workouts where id = pg_temp.w(5)), (select n from t),
  'a clock running slightly fast is taken as now');

-- Already finished: its times stay.
select public.finish_workout(pg_temp.w(1), null, current_date, '[]'::jsonb, n - interval '3 hours', n - interval '2 hours') from t;
select is((select finished_at from public.workouts where id = pg_temp.w(1)), (select n - interval '1 hour' from t),
  'a finished workout''s times can''t be changed');

select set_config('request.jwt.claims', json_build_object('sub', (select b from t), 'role', 'authenticated')::text, true);
select throws_like(
  $$ select public.finish_workout(pg_temp.w(6), null, current_date, '[]'::jsonb, n - interval '3 hours', n - interval '2 hours') from t $$,
  'not_found:%', 'another user''s workout is refused');
select public.finish_workout_session(pg_temp.w(6), 'b was here', n - interval '3 hours', n - interval '2 hours') from t;
reset role;
select is((select status || total_paused_seconds from public.workouts where id = pg_temp.w(6)), 'paused600',
  'and the session function leaves it alone');

select is(has_function_privilege('anon', 'public.finish_workout(uuid, text, date, jsonb, timestamptz, timestamptz)', 'execute'), false,
  'signed-out callers can''t finish a workout');

select * from finish();
rollback;
