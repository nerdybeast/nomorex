-- #231: personal_bests.kind and source_workout_set_id. Existing and new rows
-- default to 'record'; only the three known kinds are accepted; only a
-- 'from_workout' entry may point at a set, and only at the lifter's own.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as a,
       (select id from auth.users where email = 'b@b.com') as b,
       (select id from public.exercises where name = 'Back Squat' and is_predefined limit 1) as squat;
grant select on t to authenticated;

-- One set for each user, written as superuser.
insert into public.workouts (id, user_id, title, date)
select '00000000-0000-4000-8000-0000000b0001'::uuid, a, 'pgTAP kind A', current_date from t
union all
select '00000000-0000-4000-8000-0000000b0002'::uuid, b, 'pgTAP kind B', current_date from t;
insert into public.workout_exercises (id, workout_id, user_id, exercise_id, position)
select '00000000-0000-4000-8000-0000000b0011'::uuid, '00000000-0000-4000-8000-0000000b0001'::uuid, a, squat, 0 from t
union all
select '00000000-0000-4000-8000-0000000b0012'::uuid, '00000000-0000-4000-8000-0000000b0002'::uuid, b, squat, 0 from t;
insert into public.workout_sets (id, workout_exercise_id, user_id, position, target_reps, weight_mode, absolute_weight_kg)
select '00000000-0000-4000-8000-0000000b0021'::uuid, '00000000-0000-4000-8000-0000000b0011'::uuid, a, 0, 3, 'absolute', 100 from t
union all
select '00000000-0000-4000-8000-0000000b0022'::uuid, '00000000-0000-4000-8000-0000000b0012'::uuid, b, 0, 3, 'absolute', 100 from t;

select set_config('request.jwt.claims',
  json_build_object('sub', (select a from t), 'role', 'authenticated')::text, true);
set local role authenticated;

select lives_ok(
  $$ insert into public.personal_bests (id, user_id, exercise_id, weight_kg, reps, date)
     select '00000000-0000-4000-8000-0000000b0031'::uuid, a, squat, 140, 1, current_date from t $$,
  'an entry without a kind saves');
select is(
  (select kind from public.personal_bests where id = '00000000-0000-4000-8000-0000000b0031'),
  'record', 'it defaults to record');

select lives_ok(
  $$ insert into public.personal_bests (user_id, exercise_id, weight_kg, reps, date, kind)
     select a, squat, 120, 1, current_date, 'current' from t $$,
  'a current max saves');
select throws_like(
  $$ insert into public.personal_bests (user_id, exercise_id, weight_kg, reps, date, kind)
     select a, squat, 120, 1, current_date, 'guess' from t $$,
  '%personal_bests_kind_check%', 'an unknown kind is refused');

select lives_ok(
  $$ insert into public.personal_bests (user_id, exercise_id, weight_kg, reps, date, kind, source_workout_set_id)
     select a, squat, 110, 3, current_date, 'from_workout', '00000000-0000-4000-8000-0000000b0021'::uuid from t $$,
  'a from_workout entry can point at its set');
select throws_like(
  $$ insert into public.personal_bests (user_id, exercise_id, weight_kg, reps, date, kind, source_workout_set_id)
     select a, squat, 110, 3, current_date, 'current', '00000000-0000-4000-8000-0000000b0021'::uuid from t $$,
  '%personal_bests_source_set_check%', 'only a from_workout entry may point at a set');
select throws_like(
  $$ insert into public.personal_bests (user_id, exercise_id, weight_kg, reps, date, kind, source_workout_set_id)
     select a, squat, 110, 3, current_date, 'from_workout', '00000000-0000-4000-8000-0000000b0022'::uuid from t $$,
  '%parent_not_owned%', 'it cannot point at another user''s set');

reset role;
-- Deleting the set keeps the max and clears the link.
delete from public.workout_sets where id = '00000000-0000-4000-8000-0000000b0021';
select is(
  (select count(*)::int from public.personal_bests
    where user_id = (select a from t) and kind = 'from_workout' and weight_kg = 110),
  1, 'the entry outlives its set');
select is(
  (select source_workout_set_id from public.personal_bests
    where user_id = (select a from t) and kind = 'from_workout' and weight_kg = 110),
  null, 'and its link is cleared');

select * from finish();
rollback;
