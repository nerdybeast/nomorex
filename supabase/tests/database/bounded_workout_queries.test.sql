-- list_workouts (one row per workout group) and best_weights_by_reps (the
-- heaviest load at each rep count). Runs as the seeded b@b.com with a@a.com's
-- rows beside theirs.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as a,
       (select id from auth.users where email = 'b@b.com') as b,
       (select id from public.exercises where name = 'Back Squat' and is_predefined) as squat;
grant select on t to authenticated;

-- Only these fixtures count.
delete from public.workouts where user_id in (select b from t);

insert into public.programs (id, user_id, name)
select '00000000-0000-4000-8000-00000000f100', b, 'pgTAP program' from t;
insert into public.program_instances (id, program_id, user_id, started_at)
select '00000000-0000-4000-8000-00000000f101', '00000000-0000-4000-8000-00000000f100', b, current_date from t;

insert into public.workouts (id, user_id, title, date, workout_group_id, status, started_at, finished_at, is_archived, program_instance_id)
select v.id::uuid, case v.who when 'a' then a else b end, v.title, v.date::date, v.grp::uuid, v.status,
       v.finished::timestamptz - interval '1 hour', v.finished::timestamptz, v.archived,
       case when v.run then '00000000-0000-4000-8000-00000000f101'::uuid end
from t, (values
  -- Group 1: running, beside a newer not-started and a finished one.
  ('00000000-0000-4000-8000-00000000f001', 'b', 'running',     '2026-01-01', '00000000-0000-4000-8000-0000000000f1', 'paused',      null,         false, false),
  ('00000000-0000-4000-8000-00000000f002', 'b', 'next',        '2026-01-09', '00000000-0000-4000-8000-0000000000f1', 'not_started', null,         false, false),
  ('00000000-0000-4000-8000-00000000f003', 'b', 'done',        '2026-01-08', '00000000-0000-4000-8000-0000000000f1', 'finished',    '2026-01-08', false, false),
  -- Group 2: ready to start, beside a later finished one.
  ('00000000-0000-4000-8000-00000000f004', 'b', 'ready',       '2026-01-02', '00000000-0000-4000-8000-0000000000f2', 'not_started', null,         false, false),
  ('00000000-0000-4000-8000-00000000f005', 'b', 'done 2',      '2026-01-07', '00000000-0000-4000-8000-0000000000f2', 'finished',    '2026-01-07', false, false),
  -- Group 3: only finished ones; the latest finish wins, not the latest date.
  ('00000000-0000-4000-8000-00000000f006', 'b', 'old finish',  '2026-01-06', '00000000-0000-4000-8000-0000000000f3', 'finished',    '2026-01-03', false, false),
  ('00000000-0000-4000-8000-00000000f007', 'b', 'last finish', '2026-01-04', '00000000-0000-4000-8000-0000000000f3', 'finished',    '2026-01-05', false, false),
  ('00000000-0000-4000-8000-00000000f008', 'b', 'archived',    '2026-01-04', '00000000-0000-4000-8000-0000000000f4', 'not_started', null,         true,  false),
  ('00000000-0000-4000-8000-00000000f009', 'b', 'from a run',  '2026-01-04', '00000000-0000-4000-8000-0000000000f5', 'finished',    '2026-01-04', false, true),
  ('00000000-0000-4000-8000-00000000f00a', 'a', 'someone else', '2026-01-04', '00000000-0000-4000-8000-0000000000f6', 'finished',   '2026-01-04', false, false)
) as v(id, who, title, date, grp, status, finished, archived, run);
-- Public, so RLS alone would let b read it.
update public.workouts set is_public = true where id = '00000000-0000-4000-8000-00000000f00a';

insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position)
select replace(w.id::text, '0000f0', '0000fe')::uuid, w.id, w.user_id, squat, 0
from t, public.workouts w where w.id::text like '00000000-0000-4000-8000-00000000f00%';

insert into public.workout_sets (workout_exercise_id, user_id, position, weight_mode, absolute_weight_kg, target_reps, status, actual_reps, actual_weight_kg)
select replace(v.w, '0000f0', '0000fe')::uuid, we.user_id, v.pos, 'absolute', 100, 3, v.status, v.reps, v.kg
from (values
  ('00000000-0000-4000-8000-00000000f003', 0, 'done',    3, 100),
  ('00000000-0000-4000-8000-00000000f003', 1, 'done',    1, 200),  -- a single: the PR's job
  ('00000000-0000-4000-8000-00000000f003', 2, 'skipped', null, null),
  ('00000000-0000-4000-8000-00000000f005', 0, 'done',    3, 110),
  ('00000000-0000-4000-8000-00000000f005', 1, 'done',    5, 90),
  ('00000000-0000-4000-8000-00000000f009', 0, 'done',    3, 120),  -- a run's sessions count
  ('00000000-0000-4000-8000-00000000f001', 0, 'done',    3, 500),  -- still running
  ('00000000-0000-4000-8000-00000000f00a', 0, 'done',    3, 600)   -- a's
) as v(w, pos, status, reps, kg)
join public.workout_exercises we on we.id = replace(v.w, '0000f0', '0000fe')::uuid;

set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true) from t;

select is((select count(*)::int from public.list_workouts()), 3, 'one row per group');
select ok(exists(select 1 from public.list_workouts() where title = 'running'), 'a running session stands for its group');
select ok(exists(select 1 from public.list_workouts() where title = 'ready'), 'then the one ready to start');
select ok(exists(select 1 from public.list_workouts() where title = 'last finish'), 'then the latest finished');
select is((select string_agg(title, ',') from public.list_workouts(true)), 'archived', 'archived workouts are their own list');
select ok(not exists(select 1 from public.list_workouts() where title = 'from a run'), 'a run''s workouts are left out');
select ok(not exists(select 1 from public.list_workouts() where title = 'someone else'), 'so is another user''s public workout');

select is((select weight_kg from public.best_weights_by_reps(array['back squat']) where reps = 3), 120::numeric,
  'the heaviest finished set of 3, a run''s included');
select is((select weight_kg from public.best_weights_by_reps(array['back squat']) where reps = 5), 90::numeric, 'each rep count has its own');
select is((select count(*)::int from public.best_weights_by_reps(array['back squat'])), 2, 'singles and skipped sets are left out');
select is_empty($$ select * from public.best_weights_by_reps(array['bench press']) $$, 'only the lifts asked for');

reset role;
set local role anon;
select throws_ok($$ select * from public.list_workouts() $$, '42501', null, 'signed-out callers are refused');

select * from finish();
rollback;
