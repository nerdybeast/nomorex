-- #251: importing PRs. The 'prs' type on both paths, and accepting a reviewed
-- list: one personal_bests row per PR, once, for the caller only, without
-- moving a current max the lifter already has.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as a,
       (select id from auth.users where email = 'b@b.com') as b;
grant select on t to authenticated;

-- The owner's own lifts, so no seeded max gets in the way.
insert into public.exercises (id, name, is_predefined, user_id)
select ('30000000-0000-4000-8000-00000000000' || n)::uuid, 'Pgtap PR Lift ' || n, false, a
from t, generate_series(1, 3) n;
insert into public.exercises (id, name, is_predefined, user_id)
select '30000000-0000-4000-8000-000000000009'::uuid, 'Pgtap Foreign PR Lift', false, b from t;
-- Lifts 2 and 3 already have a current max.
insert into public.personal_bests (user_id, exercise_id, weight_kg, reps, date, kind)
select a, ('30000000-0000-4000-8000-00000000000' || n)::uuid, 150, 1, '2026-06-01', 'current'
from t, generate_series(2, 3) n;

insert into public.ai_import_jobs (id, user_id, import_id, status, detected_type, requested_type)
select ('31000000-0000-4000-8000-00000000000' || n)::uuid, a, gen_random_uuid(), 'ready', 'prs', 'prs'
from t, generate_series(1, 3) n;
insert into public.ai_import_jobs (id, user_id, import_id, status, detected_type)
select '31000000-0000-4000-8000-000000000004'::uuid, a, gen_random_uuid(), 'ready', 'program' from t;
insert into public.ai_import_results (job_id, user_id, payload)
select j.id, j.user_id, '{}'::jsonb from public.ai_import_jobs j where j.id::text like '31000000-%';

select set_config('request.jwt.claims',
  json_build_object('sub', (select a from t), 'role', 'authenticated')::text, true);
set local role authenticated;

-- ---------------------------------------------------------------------------
-- The type
-- ---------------------------------------------------------------------------
create temp table run on commit drop as
select public.ai_import_begin('32000000-0000-4000-8000-000000000001', 'anthropic', 'prs') as id;
select is((select requested_type from public.ai_import_jobs where id = (select id from run)), 'prs',
  'an own-key run can be started for PRs');
select lives_ok(
  $$ select public.ai_import_save_result('32000000-0000-4000-8000-000000000001', 'prs', '{"type":"prs"}',
       'anthropic', 'prs', p_job_id => (select id from run)) $$,
  'and its result saved');
select throws_like(
  $$ select public.ai_import_begin(gen_random_uuid(), 'anthropic', 'meals') $$,
  'invalid_input:%', 'an unknown type is still refused');

-- ---------------------------------------------------------------------------
-- Accepting
-- ---------------------------------------------------------------------------
create temp table accepted on commit drop as
select public.ai_import_accept('31000000-0000-4000-8000-000000000001', jsonb_build_object('prs', jsonb_build_array(
  -- Lift 1 has no max: two undated PRs, the heavier first, and an older one.
  jsonb_build_object('name', 'pgtap pr lift 1', 'match', null, 'weightKg', 120, 'reps', 1),
  jsonb_build_object('name', 'x', 'match', jsonb_build_object('exerciseId', '30000000-0000-4000-8000-000000000001'),
                     'weightKg', 100, 'reps', 5),
  jsonb_build_object('name', 'Pgtap PR Lift 1', 'match', null, 'weightKg', 130, 'reps', 1, 'date', '2020-05-01',
                     'note', ' at a meet '),
  -- Lift 2 keeps its current max; lift 3 takes the imported one.
  jsonb_build_object('name', 'Pgtap PR Lift 2', 'match', null, 'weightKg', 170, 'reps', 1, 'date', '2026-07-01'),
  jsonb_build_object('name', 'Pgtap PR Lift 3', 'match', null, 'weightKg', 180, 'reps', 1, 'date', '2025-01-01',
                     'useAsCurrentMax', true),
  -- New to the lifter, named twice; and another user's lift.
  jsonb_build_object('name', 'Pgtap BTN Jerk', 'match', null, 'weightKg', 80),
  jsonb_build_object('name', ' PGTAP btn  jerk ', 'match', null, 'weightKg', 75, 'reps', 2, 'date', '2024-08-01'),
  jsonb_build_object('name', 'Pgtap Foreign PR Lift', 'match',
    jsonb_build_object('exerciseId', '30000000-0000-4000-8000-000000000009'), 'weightKg', 60)
)), '2026-12-27') as r;

select is((select (r ->> 'pr_count')::int from accepted), 8, 'accepting returns how many PRs were saved');

create temp view mine as
select e.name, p.* from public.personal_bests p join public.exercises e on e.id = p.exercise_id
where p.user_id = (select a from t) and e.name ilike 'pgtap%';

select is((select count(*)::int from mine where date = '2026-12-27'), 4, 'PRs with no date are saved as today');
select is((select notes from mine where weight_kg = 130), 'at a meet', 'a note is kept');
select ok((select bool_and(kind = 'record') from mine where weight_kg <> 150), 'they are real PRs, not estimates');
select is((select reps from mine where weight_kg = 80), 1, 'no reps means a single');

-- The current max, picked as the app picks it.
create function pg_temp.current_max(p_name text) returns numeric language sql as $$
  select weight_kg from mine where name = p_name and sets_current_max and reps <= 10
  order by coalesce(current_max_on, date) desc, created_at desc limit 1;
$$;
select is(pg_temp.current_max('Pgtap PR Lift 1'), 120::numeric,
  'a lift with no current max gets the newest PR, the heaviest of that day');
select is(pg_temp.current_max('Pgtap PR Lift 2'), 150::numeric, 'a current max the lifter had stays');
select is((select sets_current_max from mine where weight_kg = 170), false, 'the newer PR is kept apart from it');
select is(pg_temp.current_max('Pgtap PR Lift 3'), 180::numeric, 'unless the lifter chose the imported one');
select is((select current_max_on from mine where weight_kg = 180), '2026-12-27'::date, 'which counts from today');

select is((select count(distinct exercise_id)::int from mine where name ilike 'pgtap btn%'), 1,
  'a new lift named twice becomes one custom exercise');
select is((select count(*)::int from public.personal_bests
           where user_id = (select a from t) and exercise_id = '30000000-0000-4000-8000-000000000009'), 0,
  'another user''s exercise is never linked');

select is((select status || ':' || accepted_pr_count from public.ai_import_jobs
           where id = '31000000-0000-4000-8000-000000000001'), 'accepted:8', 'the job records it');
select is((select count(*)::int from public.ai_import_results
           where job_id = '31000000-0000-4000-8000-000000000001'), 0, 'and its result is deleted');

select is(
  (select (public.ai_import_accept('31000000-0000-4000-8000-000000000001',
     '{"prs":[{"name":"Pgtap PR Lift 1","weightKg":999}]}', '2026-12-27') ->> 'pr_count')::int),
  8, 'accepting again returns the same count');
select is((select count(*)::int from mine where weight_kg = 999), 0, 'and saves nothing more');

-- ---------------------------------------------------------------------------
-- Refusals
-- ---------------------------------------------------------------------------
select throws_like(
  $$ select public.ai_import_accept('31000000-0000-4000-8000-000000000002',
       '{"prs":[{"name":"Pgtap New One","weightKg":50},{"name":"Pgtap New Two","weight":225,"unit":"lb"}]}', '2026-12-27') $$,
  'invalid_input:%', 'a weight not converted to kg is refused');
select is((select count(*)::int from public.exercises where name like 'Pgtap New%'), 0, 'and nothing is half saved');
select throws_like(
  $$ select public.ai_import_accept('31000000-0000-4000-8000-000000000002', '{"prs":[]}', '2026-12-27') $$,
  'invalid_input:%', 'an empty list is refused');
select throws_like(
  $$ select public.ai_import_mark_prs_accepted('31000000-0000-4000-8000-000000000004', 1) $$,
  'not_ready:%', 'a program import cannot be closed as PRs');

select set_config('request.jwt.claims',
  json_build_object('sub', (select b from t), 'role', 'authenticated')::text, true);
select throws_like(
  $$ select public.ai_import_accept('31000000-0000-4000-8000-000000000003',
       '{"prs":[{"name":"Back Squat","weightKg":100}]}', '2026-12-27') $$,
  'not_found:%', 'another user cannot accept it');

select * from finish();
rollback;
