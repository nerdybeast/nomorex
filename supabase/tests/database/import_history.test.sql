-- Import history and imports side by side (20261129200544_import_history.sql):
-- the concurrency cap, cancelling, runs with the lifter's own key that are
-- begun and then saved or failed, and who may do each. Runs as the seeded
-- a@a.com (owner) and b@b.com (other).
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(38);

create temp table t on commit drop as
select (select id from auth.users where email = 'a@a.com') as owner_id,
       (select id from auth.users where email = 'b@b.com') as other_id;
grant select on t to authenticated;

create function pg_temp.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  set local role authenticated;
end;
$$;

select is((select max_concurrent from public.ai_import_limits), 3, 'up to 3 hosted imports run at once');

update public.ai_import_limits set
  enabled = true, daily_limit = 100, monthly_limit = 100, uncounted_failure_daily_limit = 100;
delete from public.ai_import_jobs where user_id in (select owner_id from t union select other_id from t);
insert into public.ai_import_consents (user_id) select owner_id from t on conflict do nothing;

-- ---------------------------------------------------------------------------
-- The cap
-- ---------------------------------------------------------------------------

select pg_temp.act_as((select owner_id from t));
create temp table hosted (n int, id uuid) on commit drop;
grant all on hosted to authenticated;

insert into hosted values (1, public.ai_import_start(
  '40000000-0000-4000-8000-000000000001'::uuid, null,
  '{"kind": "pdfs", "count": 4, "names": ["week-1.pdf", "week-2.pdf", "week-3.pdf", "week-4.pdf"]}'::jsonb));
insert into hosted values (2, public.ai_import_start('40000000-0000-4000-8000-000000000002'::uuid));
select is((select public.ai_import_check() ->> 'allowed'), 'true', 'a third may start while two run');
insert into hosted values (3, public.ai_import_start('40000000-0000-4000-8000-000000000003'::uuid));

select is((select count(*)::int from public.ai_import_jobs where status = 'processing'), 3, 'three run side by side');
select is((select public.ai_import_check() ->> 'reason'), 'active_import', 'check reports the cap');
select throws_like(
  $$ select public.ai_import_start(gen_random_uuid()) $$,
  'active_import:%', 'a fourth is refused');
select is(
  (select source ->> 'kind' from public.ai_import_jobs where id = (select id from hosted where n = 1)),
  'pdfs', 'start records what was imported');
select throws_like(
  $$ select public.ai_import_start(gen_random_uuid(), null, '{"kind": "spreadsheets", "count": 1}'::jsonb) $$,
  'invalid_input:%', 'an unknown file summary is refused');

-- ---------------------------------------------------------------------------
-- Cancelling
-- ---------------------------------------------------------------------------

select pg_temp.act_as((select other_id from t));
select throws_like(
  format($$ select public.ai_import_cancel(%L) $$, (select id from hosted where n = 1)),
  'not_found:%', 'another user cannot cancel the job');

select pg_temp.act_as((select owner_id from t));
select lives_ok(
  format($$ select public.ai_import_cancel(%L) $$, (select id from hosted where n = 1)),
  'the owner cancels a running import');
select is(
  (select status from public.ai_import_jobs where id = (select id from hosted where n = 1)),
  'cancelled', 'the job is cancelled');
select isnt(
  (select finished_at from public.ai_import_jobs where id = (select id from hosted where n = 1)),
  null, 'a cancel records when it ended');
select lives_ok(
  format($$ select public.ai_import_cancel(%L) $$, (select id from hosted where n = 1)),
  'cancelling twice is harmless');
select is((select public.ai_import_check() ->> 'allowed'), 'true', 'a cancelled run frees its place');

select lives_ok(
  format($$ select public.ai_import_finish(%L, 'workout', '{"title": "Late"}'::jsonb, null, 120, 40, 'claude') $$,
    (select id from hosted where n = 1)),
  'the worker finishing after a cancel is no error');
select results_eq(
  format($$ select status, input_tokens from public.ai_import_jobs where id = %L $$, (select id from hosted where n = 1)),
  $$ values ('cancelled'::text, 120) $$,
  'it stays cancelled and records only what the call used');
select is(
  (select count(*)::int from public.ai_import_results where job_id = (select id from hosted where n = 1)),
  0, 'no result is stored for a cancelled run');

select lives_ok(
  $$ select public.ai_import_start('40000000-0000-4000-8000-000000000001'::uuid) $$,
  'a cancelled import can be started again');
select is(
  (select status from public.ai_import_jobs where id = (select id from hosted where n = 1)),
  'replaced', 'the new run replaces the cancelled one');
select is(
  (select source ->> 'count' from public.ai_import_jobs
   where import_id = '40000000-0000-4000-8000-000000000001' and status = 'processing'),
  '4', 'the new run keeps the files'' summary');

select throws_like(
  format($$ select public.ai_import_discard(%L) $$, (select id from hosted where n = 2)),
  'not_discardable:%', 'a running hosted import cannot be discarded');

-- ---------------------------------------------------------------------------
-- Runs with the lifter's own key
-- ---------------------------------------------------------------------------

create temp table own (n int, id uuid) on commit drop;
grant all on own to authenticated;

select throws_like(
  $$ select public.ai_import_begin(gen_random_uuid(), 'hosted') $$,
  'invalid_input:%', 'begin is never for the hosted path');

insert into own values (1, public.ai_import_begin(
  '50000000-0000-4000-8000-000000000001'::uuid, 'anthropic', null, '{"kind": "images", "count": 3}'::jsonb));
select results_eq(
  format($$ select status, provider, counts_toward_limits, source ->> 'count' from public.ai_import_jobs where id = %L $$,
    (select id from own where n = 1)),
  $$ values ('processing'::text, 'anthropic'::text, false, '3'::text) $$,
  'begin opens an uncounted processing run with its files named');
select is((select public.ai_import_check() ->> 'reason'), 'active_import',
  'own-key runs never take a hosted place: the three hosted ones still fill the cap');

select pg_temp.act_as((select other_id from t));
select throws_like(
  format($$ select public.ai_import_save_result('50000000-0000-4000-8000-000000000001'::uuid, 'workout',
    '{"title": "Theirs"}'::jsonb, 'anthropic', null, null, null, null, %L) $$, (select id from own where n = 1)),
  'not_found:%', 'another user cannot complete the run');
select throws_like(
  format($$ select public.ai_import_fail(%L, 'model_error') $$, (select id from own where n = 1)),
  'not_found:%', 'another user cannot fail the run');

select pg_temp.act_as((select owner_id from t));
select is(
  public.ai_import_save_result('50000000-0000-4000-8000-000000000001'::uuid, 'program',
    '{"title": "Hypertrophy Block A"}'::jsonb, 'anthropic', null, 'claude', 900, 300, (select id from own where n = 1)),
  (select id from own where n = 1), 'save completes the begun run');
select results_eq(
  format($$ select j.status, j.detected_type, r.payload ->> 'title' from public.ai_import_jobs j
    join public.ai_import_results r on r.job_id = j.id where j.id = %L $$, (select id from own where n = 1)),
  $$ values ('ready'::text, 'program'::text, 'Hypertrophy Block A'::text) $$,
  'the run is ready with its result');
select throws_like(
  format($$ select public.ai_import_save_result('50000000-0000-4000-8000-000000000001'::uuid, 'program',
    '{}'::jsonb, 'anthropic', null, null, null, null, %L) $$, (select id from own where n = 1)),
  'not_processing:%', 'a finished run cannot be saved again');

insert into own values (2, public.ai_import_begin('50000000-0000-4000-8000-000000000002'::uuid, 'gemini'));
select throws_like(
  format($$ select public.ai_import_fail(%L, 'abandoned') $$, (select id from own where n = 2)),
  'invalid_input:%', 'only the database records a run as abandoned');
select throws_like(
  format($$ select public.ai_import_fail(%L, 'model_error') $$, (select id from hosted where n = 2)),
  'not_found:%', 'a hosted run cannot be failed from the app');
select lives_ok(
  format($$ select public.ai_import_fail(%L, 'key_refused') $$, (select id from own where n = 2)),
  'a run whose key was refused fails');
select results_eq(
  format($$ select status, failure_code from public.ai_import_jobs where id = %L $$, (select id from own where n = 2)),
  $$ values ('failed'::text, 'key_refused'::text) $$,
  'with the reason');

-- A run the app was closed during stays processing until it's run again.
insert into own values (3, public.ai_import_begin('50000000-0000-4000-8000-000000000003'::uuid, 'gemini'));
insert into own values (4, public.ai_import_begin('50000000-0000-4000-8000-000000000003'::uuid, 'gemini'));
select is(
  (select status from public.ai_import_jobs where id = (select id from own where n = 3)),
  'replaced', 'trying a stopped run again replaces it');
select lives_ok(
  format($$ select public.ai_import_discard(%L) $$, (select id from own where n = 4)),
  'a stopped own-key run can be discarded');
select is(
  (select status from public.ai_import_jobs where id = (select id from own where n = 4)),
  'discarded', 'it is discarded');

insert into own values (5, public.ai_import_begin('50000000-0000-4000-8000-000000000005'::uuid, 'openai'));
select lives_ok(
  format($$ select public.ai_import_cancel(%L) $$, (select id from own where n = 5)),
  'an own-key run can be cancelled');
select lives_ok(
  format($$ select public.ai_import_discard(%L) $$, (select id from own where n = 5)),
  'and a cancelled run discarded');

-- ---------------------------------------------------------------------------
-- Cleanup
-- ---------------------------------------------------------------------------

select public.ai_import_cancel((select id from hosted where n = 3));
reset role;
update public.ai_import_jobs set finished_at = now() - interval '8 days'
where id = (select id from hosted where n = 3);
select count(*) from public.ai_import_sweep();
select is(
  (select status from public.ai_import_jobs where id = (select id from hosted where n = 3)),
  'discarded', 'the sweep discards a cancelled run after 7 days');

select * from finish();
rollback;
