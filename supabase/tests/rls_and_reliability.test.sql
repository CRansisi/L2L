-- pgTAP tests. Run with:  supabase test db
-- Covers: membership/RLS isolation, idempotent send, translation dedup,
-- unauthorized admin actions, removed-member access, receipts and unread counts.
begin;
select plan(16);

-- Test users (handle_new_user creates the profiles).
insert into auth.users (id, instance_id, aud, role, phone, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '+94771111111', '{"display_name":"A","preferred_language":"si"}'),
  ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '+94772222222', '{"display_name":"B","preferred_language":"ta"}'),
  ('00000000-0000-0000-0000-0000000000c3', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '+94773333333', '{"display_name":"C","preferred_language":"en"}'),
  ('00000000-0000-0000-0000-0000000000d4', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '+94774444444', '{"display_name":"D","preferred_language":"ta"}'),
  ('00000000-0000-0000-0000-0000000000e5', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '+94775555555', '{"display_name":"Outsider","preferred_language":"en"}');

select is((select count(*)::int from public.profiles), 5, 'profiles are created from auth users');

-- Act as A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

select lives_ok($$ select public.create_group('Uni group',
  array['00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-0000000000c3','00000000-0000-0000-0000-0000000000d4']::uuid[]) $$,
  'owner can create a group');

create temp table t_conv as select id from public.conversations limit 1;
grant all on t_conv to authenticated;

select lives_ok($$ select public.send_message((select id from t_conv),
  '11111111-1111-1111-1111-111111111111', 'Machan ada lecture eka thiyenawada?') $$, 'member can send');

select is((select count(*)::int from public.messages), 1, 'message stored once');

select lives_ok($$ select public.send_message((select id from t_conv),
  '11111111-1111-1111-1111-111111111111', 'Machan ada lecture eka thiyenawada?') $$, 'retry with same client id succeeds');
select is((select count(*)::int from public.messages), 1, 'idempotent send: no duplicate message');

reset role;
select is((select count(*)::int from public.translation_jobs), 2,
  'one job per unique language (ta, en), not per recipient (3)');
select is((select count(*)::int from public.message_translations), 2, 'two pending translation rows');

-- Outsider cannot read anything.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e5","role":"authenticated"}', true);
select is((select count(*)::int from public.messages), 0, 'outsider cannot read messages');
select is((select count(*)::int from public.message_translations), 0, 'outsider cannot read translations');
select throws_ok($$ select public.send_message((select id from t_conv),
  '22222222-2222-2222-2222-222222222222', 'hi') $$, 'not_a_member', 'outsider cannot send');

-- Member B cannot administer the group.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
select throws_ok($$ select public.group_remove_member((select id from t_conv),
  '00000000-0000-0000-0000-0000000000c3') $$, 'forbidden', 'plain member cannot remove others');
select is((select count(*)::int from public.list_conversations() where unread_count = 1), 1, 'unread count is 1 for recipient');
select lives_ok($$ select public.mark_read((select id from t_conv), 1) $$, 'recipient can mark read');
select is((select unread_count::int from public.list_conversations() limit 1), 0, 'unread resets after read');

-- Removed members lose access to new messages.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
select public.group_remove_member((select id from t_conv), '00000000-0000-0000-0000-0000000000d4');
select public.send_message((select id from t_conv), '33333333-3333-3333-3333-333333333333', 'after removal');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d4","role":"authenticated"}', true);
select is((select count(*)::int from public.messages where original_text = 'after removal'), 0,
  'removed member cannot read messages sent after removal');

select * from finish();
rollback;
