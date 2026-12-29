-- The AI model catalog (20261229003146_ai_models_catalog.sql, #258): who sees which
-- models, the admin functions, and imports refused for a model that's off.
-- a@a.com is the seeded admin, b@b.com an ordinary lifter, c@c.com is made a
-- tester here.
--
--   supabase test db        # local stack only; never --linked
begin;
create extension if not exists pgtap with schema extensions;
select plan(60);

create temp table u on commit drop as
select (select id from auth.users where email = 'a@a.com') as a,
       (select id from auth.users where email = 'b@b.com') as b,
       (select id from auth.users where email = 'c@c.com') as c;
grant select on u to authenticated, anon;

create function pg_temp.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  set local role authenticated;
end;
$$;

-- now() is the transaction's start, so earlier manual testing doesn't count.
create function pg_temp.audit_count(p_action text) returns integer
language sql as $$
  select count(*)::int from public.admin_audit_log where action = p_action and created_at = now()
$$;

-- ---------------------------------------------------------------------------
-- What the migration ships
-- ---------------------------------------------------------------------------

select results_eq(
  $$ select provider, api_name from public.ai_models where is_default order by provider $$,
  $$ values ('anthropic'::text, 'claude-sonnet-5-5'::text), ('gemini', 'gemini-3.5-flash'), ('openai', 'gpt-5.5') $$,
  'the recommended models are the ones that read imports today');
select ok(exists (select 1 from public.roles where name = 'tester'), 'there is a tester role');

-- From here on, a known catalog.
delete from public.ai_models;
insert into public.ai_models (id, provider, api_name, display_name, enabled, is_public, is_default) values
  ('60000000-0000-4000-8000-000000000001', 'anthropic', 'claude-main', 'Claude Main', true, true, true),
  ('60000000-0000-4000-8000-000000000002', 'anthropic', 'claude-new', 'Claude New', true, false, false),
  ('60000000-0000-4000-8000-000000000003', 'anthropic', 'claude-old', 'Claude Old', false, true, false),
  ('60000000-0000-4000-8000-000000000004', 'gemini', 'gemini-main', 'Gemini Main', true, true, true);

select throws_ok(
  $$ insert into public.ai_models (provider, api_name, display_name, is_public, is_default)
     values ('anthropic', 'second-default', 'Second', true, true) $$,
  '23505', null, 'a provider has at most one recommended model');
select throws_ok($$ update public.ai_models set enabled = false where api_name = 'claude-main' $$,
  '23514', null, 'the recommended model cannot be off');
select throws_ok($$ update public.ai_models set is_public = false where api_name = 'claude-main' $$,
  '23514', null, 'the recommended model cannot be testers only');
select throws_ok(
  $$ insert into public.ai_models (provider, api_name, display_name) values ('anthropic', 'claude-main', 'Twice') $$,
  '23505', null, 'an API name appears once per provider');

-- ---------------------------------------------------------------------------
-- An ordinary lifter
-- ---------------------------------------------------------------------------

select pg_temp.act_as((select b from u));
select results_eq($$ select api_name from public.ai_models order by api_name $$,
  $$ values ('claude-main'::text), ('gemini-main') $$, 'a lifter sees public models that are on');
select throws_ok($$ insert into public.ai_models (provider, api_name, display_name) values ('gemini', 'x', 'X') $$,
  '42501', null, 'a lifter cannot add a model directly');
select throws_ok($$ update public.ai_models set enabled = true $$, '42501', null, 'nor change one');
select throws_ok($$ delete from public.ai_models $$, '42501', null, 'nor delete one');
select throws_like($$ select * from public.admin_list_ai_models() $$, 'forbidden:%', 'nor list them as an admin');
select throws_like($$ select public.admin_create_ai_model('gemini', 'x', 'X') $$, 'forbidden:%', 'nor create one');
select throws_like(
  $$ select public.admin_update_ai_model('60000000-0000-4000-8000-000000000001', 'X', null, 'everyone', true) $$,
  'forbidden:%', 'nor update one');
select throws_like($$ select public.admin_delete_ai_model('60000000-0000-4000-8000-000000000002') $$,
  'forbidden:%', 'nor delete one through the function');
select throws_ok($$ select public.ai_model_usable('anthropic', 'claude-main') $$,
  '42501', null, 'ai_model_usable is not callable by clients');
select throws_ok($$ select public.lock_ai_models() $$, '42501', null, 'lock_ai_models is not callable by clients');

-- ---------------------------------------------------------------------------
-- anon
-- ---------------------------------------------------------------------------

reset role;
select set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
set local role anon;
select throws_ok($$ select count(*) from public.ai_models $$, '42501', null, 'anon cannot read models');
select throws_ok($$ select * from public.admin_list_ai_models() $$, '42501', null, 'anon cannot list them');
select throws_ok($$ select public.admin_create_ai_model('gemini', 'x', 'X') $$, '42501', null, 'anon cannot create one');
select throws_ok(
  $$ select public.admin_update_ai_model('60000000-0000-4000-8000-000000000001', 'X', null, 'everyone', true) $$,
  '42501', null, 'anon cannot update one');
select throws_ok($$ select public.admin_delete_ai_model('60000000-0000-4000-8000-000000000002') $$,
  '42501', null, 'anon cannot delete one');
select throws_ok($$ select public.ai_import_begin(gen_random_uuid(), 'anthropic') $$,
  '42501', null, 'anon cannot begin an import');

-- ---------------------------------------------------------------------------
-- A tester
-- ---------------------------------------------------------------------------

reset role;
select pg_temp.act_as((select a from u));
select lives_ok($$ select public.admin_grant_role((select c from u), 'tester') $$, 'an admin can make c a tester');
reset role;
select pg_temp.act_as((select c from u));
select results_eq($$ select api_name from public.ai_models order by api_name $$,
  $$ values ('claude-main'::text), ('claude-new'), ('gemini-main') $$,
  'a tester also sees models in testing, but not ones that are off');
select throws_like($$ select public.admin_create_ai_model('gemini', 'x', 'X') $$,
  'forbidden:%', 'a tester cannot add models');

-- ---------------------------------------------------------------------------
-- The admin
-- ---------------------------------------------------------------------------

reset role;
select pg_temp.act_as((select a from u));
select is((select count(*)::int from public.ai_models), 3, 'an admin reads the same models as a tester');
select throws_ok($$ update public.ai_models set enabled = true $$, '42501', null, 'an admin cannot write directly either');
select results_eq($$ select api_name from public.admin_list_ai_models() $$,
  $$ values ('claude-main'::text), ('claude-new'), ('claude-old'), ('gemini-main') $$,
  'the admin list includes models that are off, recommended first');

-- Adding
create temp table made (id uuid) on commit drop;
insert into made select public.admin_create_ai_model('gemini', ' gemini-next ', ' Gemini Next ', '  ');
select results_eq(
  $$ select api_name, display_name, note, enabled, is_public, is_default from public.ai_models where id = (select id from made) $$,
  $$ values ('gemini-next'::text, 'Gemini Next'::text, null::text, true, false, false) $$,
  'a new model is trimmed and starts with testers');
select is(pg_temp.audit_count('ai_model_created'), 1, 'adding is logged');
select throws_like($$ select public.admin_create_ai_model('gemini', 'gemini-next', 'Again') $$,
  'duplicate:%', 'the same API name is refused');
select throws_like($$ select public.admin_create_ai_model('mistral', 'x', 'X') $$,
  'invalid_input:%', 'an unknown provider is refused');
select throws_like($$ select public.admin_create_ai_model('gemini', 'googleai/gemini-x', 'X') $$,
  'invalid_input:%', 'a prefixed API name is refused');
select throws_like($$ select public.admin_create_ai_model('gemini', 'x', '  ') $$,
  'invalid_input:%', 'a blank display name is refused');
select throws_like($$ select public.admin_create_ai_model('gemini', 'x', 'X', null, 'friends') $$,
  'invalid_input:%', 'an unknown audience is refused');
select throws_like($$ select public.admin_create_ai_model('gemini', 'x', 'X', null, 'testers', true) $$,
  'invalid_input:%', 'a model in testing cannot be recommended');

-- Editing
select lives_ok($$ select public.admin_update_ai_model((select id from made), 'Gemini Next', null, 'testers', false) $$,
  'saving without a change is harmless');
select is(pg_temp.audit_count('ai_model_updated'), 0, 'and is not logged');
select lives_ok($$ select public.admin_update_ai_model((select id from made), 'Gemini Next', 'Quick', 'everyone', true) $$,
  'a model can be made public and recommended together');
select results_eq(
  $$ select api_name from public.ai_models where provider = 'gemini' and is_default $$,
  $$ values ('gemini-next'::text) $$, 'which replaces the previous recommended model');
select is((select is_default from public.ai_models where api_name = 'claude-main'), true, 'and leaves other providers alone');
select is(pg_temp.audit_count('ai_model_updated'), 1, 'as one logged change');
select is(
  (select details ->> 'replaced_recommended' from public.admin_audit_log
   where action = 'ai_model_updated' and created_at = now()),
  'gemini-main', 'that names the model it replaced');
select throws_like($$ select public.admin_update_ai_model((select id from made), 'Gemini Next', null, 'off', false) $$,
  'in_use:%', 'the recommended model cannot be turned off');
select throws_like($$ select public.admin_update_ai_model((select id from made), 'Gemini Next', null, 'everyone', false) $$,
  'in_use:%', 'nor just un-recommended');
select throws_like($$ select public.admin_delete_ai_model((select id from made)) $$,
  'in_use:%', 'nor deleted');
select throws_like($$ select public.admin_update_ai_model(gen_random_uuid(), 'X', null, 'off', false) $$,
  'not_found:%', 'an unknown model cannot be edited');

-- Deleting
select lives_ok($$ select public.admin_delete_ai_model('60000000-0000-4000-8000-000000000004') $$,
  'any other model can be deleted');
select is(pg_temp.audit_count('ai_model_deleted'), 1, 'deleting is logged');
select throws_like($$ select public.admin_delete_ai_model('60000000-0000-4000-8000-000000000004') $$,
  'not_found:%', 'deleting it again says it is gone');

-- ---------------------------------------------------------------------------
-- Imports with the lifter's own key
-- ---------------------------------------------------------------------------

reset role;
delete from public.ai_import_jobs where user_id in (select b from u union select c from u);
select pg_temp.act_as((select b from u));
create temp table run (id uuid) on commit drop;
insert into run select public.ai_import_begin(
  '61000000-0000-4000-8000-000000000001', 'anthropic', p_model => 'anthropic/claude-main');
select is((select model from public.ai_import_jobs where id = (select id from run)), 'anthropic/claude-main',
  'a run with a model the lifter may use starts and records it');
select throws_like(
  $$ select public.ai_import_begin('61000000-0000-4000-8000-000000000001', 'anthropic', p_model => 'anthropic/claude-old') $$,
  'model_unavailable:%', 'a model that is off is refused');
select is((select status from public.ai_import_jobs where id = (select id from run)), 'processing',
  'and the refused re-run leaves the earlier run alone');
select throws_like($$ select public.ai_import_begin(gen_random_uuid(), 'anthropic', p_model => 'claude-new') $$,
  'model_unavailable:%', 'a lifter cannot use a model in testing');
select throws_like($$ select public.ai_import_begin(gen_random_uuid(), 'gemini', p_model => 'googleai/gemini-main') $$,
  'model_unavailable:%', 'a deleted model is refused');
select throws_like($$ select public.ai_import_begin(gen_random_uuid(), 'openai', p_model => 'claude-main') $$,
  'model_unavailable:%', 'a model only counts for its own provider');
select lives_ok($$ select public.ai_import_begin(gen_random_uuid(), 'anthropic') $$,
  'an app that names no model still imports');
select lives_ok($$ select public.ai_import_begin(gen_random_uuid(), 'on_device', p_model => 'apple/foundation') $$,
  'on-device models are not in the catalog');

reset role;
select pg_temp.act_as((select c from u));
select lives_ok($$ select public.ai_import_begin(gen_random_uuid(), 'anthropic', p_model => 'claude-new') $$,
  'a tester can import with a model in testing');
select throws_like($$ select public.ai_import_begin(gen_random_uuid(), 'anthropic', p_model => 'claude-old') $$,
  'model_unavailable:%', 'but not with one that is off');

select * from finish();
rollback;
