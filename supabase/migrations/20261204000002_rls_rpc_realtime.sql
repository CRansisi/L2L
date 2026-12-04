-- Link To Lanka (L2L): Row Level Security, RPC functions, realtime, storage.

-- ------------------------------------------------------------- helpers
create or replace function public.is_active_member(p_conversation_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from conversation_members
    where conversation_id = p_conversation_id and user_id = auth.uid() and left_at is null);
$$;

create or replace function public.my_conversation_ids()
returns setof uuid language sql stable security definer set search_path = public as $$
  select conversation_id from conversation_members where user_id = auth.uid();
$$;

-- A user can read a message only if it was created during one of their memberships.
create or replace function public.can_read_message(p_message_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from messages m
    join conversation_members cm on cm.conversation_id = m.conversation_id
    where m.id = p_message_id and cm.user_id = auth.uid()
      and m.created_at >= cm.joined_at
      and (cm.left_at is null or m.created_at <= cm.left_at));
$$;

create or replace function public.shares_conversation(p_user_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from conversation_members a
    join conversation_members b on a.conversation_id = b.conversation_id
    where a.user_id = auth.uid() and b.user_id = p_user_id);
$$;

-- ------------------------------------------------------------------ RLS
alter table public.profiles enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.message_translations enable row level security;
alter table public.message_receipts enable row level security;
alter table public.translation_jobs enable row level security;
alter table public.linguistic_expressions enable row level security;
alter table public.expression_variants enable row level security;
alter table public.translation_feedback enable row level security;
alter table public.message_attachments enable row level security;
alter table public.device_tokens enable row level security;
alter table public.model_registry enable row level security;
alter table public.dataset_registry enable row level security;
alter table public.translation_processing_metadata enable row level security;
alter table public.rate_limit_events enable row level security;

-- Nothing is exposed to anonymous clients.
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;

create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.shares_conversation(id));
create policy profiles_insert on public.profiles for insert to authenticated
  with check (id = auth.uid());
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy conversations_select on public.conversations for select to authenticated
  using (id in (select public.my_conversation_ids()));

create policy members_select on public.conversation_members for select to authenticated
  using (conversation_id in (select public.my_conversation_ids()));
-- Members may only change their own favourite/notification columns (see grants).
create policy members_update_own on public.conversation_members for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke update on public.conversation_members from authenticated;
grant update (is_favourite, notification_preferences) on public.conversation_members to authenticated;

create policy messages_select on public.messages for select to authenticated
  using (public.can_read_message(id));

create policy translations_select on public.message_translations for select to authenticated
  using (public.can_read_message(message_id));

create policy receipts_select on public.message_receipts for select to authenticated
  using (user_id = auth.uid()
    or exists (select 1 from messages m where m.id = message_id and m.sender_id = auth.uid()));

create policy expressions_select on public.linguistic_expressions for select to authenticated
  using (verification_status <> 'rejected');
create policy variants_select on public.expression_variants for select to authenticated
  using (true);

create policy feedback_select_own on public.translation_feedback for select to authenticated
  using (user_id = auth.uid());
create policy feedback_insert_own on public.translation_feedback for insert to authenticated
  with check (user_id = auth.uid() and review_status = 'pending'
    and exists (select 1 from message_translations t
                where t.id = translation_id and public.can_read_message(t.message_id)));

create policy attachments_select on public.message_attachments for select to authenticated
  using (public.can_read_message(message_id));
create policy attachments_insert on public.message_attachments for insert to authenticated
  with check (exists (select 1 from messages m
                      where m.id = message_id and m.sender_id = auth.uid()));

create policy device_tokens_own on public.device_tokens for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy model_registry_select on public.model_registry for select to authenticated using (true);
create policy dataset_registry_select on public.dataset_registry for select to authenticated using (true);
-- translation_jobs, translation_processing_metadata, rate_limit_events: no policies
-- => reachable only with the service role (Edge Functions).

-- ----------------------------------------------------------- conversations
create or replace function public.create_direct_conversation(p_other_user uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  key text;
  conv uuid;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_other_user is null or p_other_user = uid then raise exception 'invalid_user'; end if;
  if not exists (select 1 from profiles where id = p_other_user) then
    raise exception 'user_not_found';
  end if;
  key := least(uid::text, p_other_user::text) || ':' || greatest(uid::text, p_other_user::text);
  select id into conv from conversations where direct_key = key;
  if conv is not null then
    -- Re-activate our membership if we had left.
    insert into conversation_members (conversation_id, user_id)
      select conv, u from unnest(array[uid, p_other_user]) u
      where not exists (select 1 from conversation_members
                        where conversation_id = conv and user_id = u and left_at is null);
    return conv;
  end if;
  insert into conversations (conversation_type, created_by, direct_key)
    values ('direct', uid, key)
    on conflict (direct_key) do nothing returning id into conv;
  if conv is null then select id into conv from conversations where direct_key = key; end if;
  insert into conversation_members (conversation_id, user_id, role)
    select conv, u, 'member' from unnest(array[uid, p_other_user]) u
    where not exists (select 1 from conversation_members
                      where conversation_id = conv and user_id = u and left_at is null);
  return conv;
end $$;

create or replace function public.create_group(
  p_name text, p_member_ids uuid[], p_description text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  conv uuid;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_name is null or char_length(trim(p_name)) not between 1 and 80 then
    raise exception 'invalid_group_name';
  end if;
  if coalesce(array_length(p_member_ids, 1), 0) > 255 then raise exception 'too_many_members'; end if;
  insert into conversations (conversation_type, name, description, created_by)
    values ('group', trim(p_name), p_description, uid) returning id into conv;
  insert into conversation_members (conversation_id, user_id, role) values (conv, uid, 'owner');
  insert into conversation_members (conversation_id, user_id, role)
    select conv, p.id, 'member' from profiles p
    where p.id = any (coalesce(p_member_ids, '{}')) and p.id <> uid;
  return conv;
end $$;

create or replace function public.member_role(p_conversation_id uuid, p_user_id uuid)
returns text language sql stable security definer set search_path = public as $$
  select role from conversation_members
  where conversation_id = p_conversation_id and user_id = p_user_id and left_at is null;
$$;

create or replace function public.update_group(
  p_conversation_id uuid, p_name text, p_description text default null, p_avatar_url text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(public.member_role(p_conversation_id, auth.uid()), '') not in ('owner', 'admin') then
    raise exception 'forbidden';
  end if;
  update conversations set name = coalesce(nullif(trim(p_name), ''), name),
    description = coalesce(p_description, description),
    avatar_url = coalesce(p_avatar_url, avatar_url)
  where id = p_conversation_id and conversation_type = 'group';
end $$;

create or replace function public.group_add_members(p_conversation_id uuid, p_user_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(public.member_role(p_conversation_id, auth.uid()), '') not in ('owner', 'admin') then
    raise exception 'forbidden';
  end if;
  if not exists (select 1 from conversations
                 where id = p_conversation_id and conversation_type = 'group') then
    raise exception 'not_a_group';
  end if;
  insert into conversation_members (conversation_id, user_id, role)
    select p_conversation_id, p.id, 'member' from profiles p
    where p.id = any (p_user_ids)
      and not exists (select 1 from conversation_members
                      where conversation_id = p_conversation_id and user_id = p.id and left_at is null);
end $$;

create or replace function public.group_remove_member(p_conversation_id uuid, p_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  my_role text := public.member_role(p_conversation_id, auth.uid());
  target_role text := public.member_role(p_conversation_id, p_user_id);
begin
  if my_role is null or target_role is null then raise exception 'forbidden'; end if;
  if p_user_id = uid then
    if my_role = 'owner' then raise exception 'owner_must_transfer'; end if;
  elsif my_role = 'owner' then
    null;
  elsif my_role = 'admin' and target_role = 'member' then
    null;
  else
    raise exception 'forbidden';
  end if;
  update conversation_members set left_at = now()
   where conversation_id = p_conversation_id and user_id = p_user_id and left_at is null;
end $$;

create or replace function public.group_set_role(
  p_conversation_id uuid, p_user_id uuid, p_role text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.member_role(p_conversation_id, auth.uid()) is distinct from 'owner' then
    raise exception 'forbidden';
  end if;
  if p_role not in ('admin', 'member') or p_user_id = auth.uid() then
    raise exception 'invalid_role_change';
  end if;
  update conversation_members set role = p_role
   where conversation_id = p_conversation_id and user_id = p_user_id and left_at is null;
end $$;

-- ---------------------------------------------------------------- messaging
create or replace function public.enqueue_translations(p_message_id uuid, p_exclude_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare m messages;
begin
  select * into m from messages where id = p_message_id;
  -- One job per unique (language, style) among active recipients.
  insert into translation_jobs (message_id, message_revision, target_language, translation_style)
    select distinct m.id, m.revision, p.preferred_language, p.preferred_translation_style
    from conversation_members cm join profiles p on p.id = cm.user_id
    where cm.conversation_id = m.conversation_id and cm.left_at is null
      and cm.user_id <> p_exclude_user
  on conflict do nothing;
  insert into message_translations
      (message_id, message_revision, target_language, translation_style, translation_status)
    select distinct m.id, m.revision, p.preferred_language, p.preferred_translation_style, 'pending'
    from conversation_members cm join profiles p on p.id = cm.user_id
    where cm.conversation_id = m.conversation_id and cm.left_at is null
      and cm.user_id <> p_exclude_user
  on conflict do nothing;
end $$;
revoke execute on function public.enqueue_translations(uuid, uuid) from public, anon, authenticated;

create or replace function public.send_message(
  p_conversation_id uuid, p_client_message_id uuid, p_text text, p_reply_to uuid default null)
returns public.messages language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  clean text := trim(coalesce(p_text, ''));
  m messages;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if not public.is_active_member(p_conversation_id) then raise exception 'not_a_member'; end if;
  if char_length(clean) not between 1 and 4000 then raise exception 'invalid_message_length'; end if;
  if p_reply_to is not null and not exists (
      select 1 from messages where id = p_reply_to and conversation_id = p_conversation_id) then
    raise exception 'invalid_reply_target';
  end if;

  -- Idempotency: a retried send returns the original row.
  select * into m from messages
   where conversation_id = p_conversation_id and sender_id = uid and client_message_id = p_client_message_id;
  if found then return m; end if;

  if (select count(*) from rate_limit_events
      where user_id = uid and action = 'send_message' and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'rate_limited';
  end if;
  insert into rate_limit_events (user_id, action) values (uid, 'send_message');

  insert into messages (conversation_id, sender_id, original_text, reply_to_message_id, client_message_id)
    values (p_conversation_id, uid, clean, p_reply_to, p_client_message_id)
    on conflict (conversation_id, sender_id, client_message_id) do nothing
    returning * into m;
  if m.id is null then
    select * into m from messages
     where conversation_id = p_conversation_id and sender_id = uid and client_message_id = p_client_message_id;
    return m;
  end if;

  insert into message_receipts (message_id, user_id)
    select m.id, cm.user_id from conversation_members cm
    where cm.conversation_id = p_conversation_id and cm.left_at is null and cm.user_id <> uid
  on conflict do nothing;

  perform public.enqueue_translations(m.id, uid);
  return m;
end $$;

create or replace function public.edit_message(p_message_id uuid, p_text text)
returns public.messages language plpgsql security definer set search_path = public as $$
declare m messages; clean text := trim(coalesce(p_text, ''));
begin
  if char_length(clean) not between 1 and 4000 then raise exception 'invalid_message_length'; end if;
  update messages set original_text = clean, detected_language = null
   where id = p_message_id and sender_id = auth.uid() and deleted_at is null
  returning * into m;
  if m.id is null then raise exception 'forbidden'; end if;
  perform public.enqueue_translations(m.id, auth.uid());
  return m;
end $$;

create or replace function public.delete_message(p_message_id uuid)
returns void language sql security definer set search_path = public as $$
  update messages set deleted_at = now()
   where id = p_message_id and sender_id = auth.uid() and deleted_at is null;
$$;

-- Create translation work for the caller's current language (e.g. after a language change).
create or replace function public.ensure_translations(p_conversation_id uuid, p_limit integer default 50)
returns integer language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  lang text; style text; n integer := 0; r record;
begin
  if not public.is_active_member(p_conversation_id) then raise exception 'not_a_member'; end if;
  select preferred_language, preferred_translation_style into lang, style from profiles where id = uid;
  for r in
    select m.id, m.revision from messages m
    where m.conversation_id = p_conversation_id and m.sender_id <> uid and m.deleted_at is null
      and public.can_read_message(m.id)
      and not exists (select 1 from message_translations t
                      where t.message_id = m.id and t.message_revision = m.revision
                        and t.target_language = lang and t.translation_style = style)
    order by m.conversation_sequence desc limit least(greatest(p_limit, 1), 200)
  loop
    insert into translation_jobs (message_id, message_revision, target_language, translation_style)
      values (r.id, r.revision, lang, style) on conflict do nothing;
    insert into message_translations (message_id, message_revision, target_language, translation_style)
      values (r.id, r.revision, lang, style) on conflict do nothing;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.mark_delivered(p_conversation_id uuid)
returns void language sql security definer set search_path = public as $$
  update message_receipts r set delivered_at = now()
   from messages m
   where r.message_id = m.id and r.user_id = auth.uid() and r.delivered_at is null
     and m.conversation_id = p_conversation_id;
$$;

create or replace function public.mark_read(p_conversation_id uuid, p_up_to_sequence bigint)
returns void language plpgsql security definer set search_path = public as $$
declare last_id uuid;
begin
  if not public.is_active_member(p_conversation_id) then raise exception 'not_a_member'; end if;
  select id into last_id from messages
   where conversation_id = p_conversation_id and conversation_sequence <= p_up_to_sequence
   order by conversation_sequence desc limit 1;
  update conversation_members
     set last_read_sequence = greatest(last_read_sequence, p_up_to_sequence),
         last_read_message_id = coalesce(last_id, last_read_message_id)
   where conversation_id = p_conversation_id and user_id = auth.uid() and left_at is null;
  update message_receipts r
     set read_at = coalesce(r.read_at, now()), delivered_at = coalesce(r.delivered_at, now())
    from messages m
   where r.message_id = m.id and r.user_id = auth.uid()
     and m.conversation_id = p_conversation_id and m.conversation_sequence <= p_up_to_sequence;
end $$;

create or replace function public.list_conversations()
returns table (
  id uuid, conversation_type text, name text, avatar_url text,
  last_message_text text, last_message_at timestamptz, unread_count bigint,
  is_favourite boolean, other_user_id uuid)
language sql stable security definer set search_path = public as $$
  select c.id, c.conversation_type,
    case when c.conversation_type = 'direct' then coalesce(op.display_name, '') else coalesce(c.name, '') end,
    case when c.conversation_type = 'direct' then op.avatar_url else c.avatar_url end,
    case when lm.id is null then null
         when lm.deleted_at is not null then ''
         when lm.sender_id = auth.uid() then lm.original_text
         else coalesce(tr.translated_text, lm.original_text) end,
    lm.created_at,
    (select count(*) from messages um
      where um.conversation_id = c.id and um.sender_id <> auth.uid() and um.deleted_at is null
        and um.conversation_sequence > cm.last_read_sequence and um.created_at >= cm.joined_at),
    cm.is_favourite,
    op.id
  from conversation_members cm
  join conversations c on c.id = cm.conversation_id
  left join lateral (
    select p.id, p.display_name, p.avatar_url from conversation_members ocm
    join profiles p on p.id = ocm.user_id
    where c.conversation_type = 'direct' and ocm.conversation_id = c.id and ocm.user_id <> auth.uid()
    limit 1) op on true
  left join lateral (
    select m.* from messages m where m.conversation_id = c.id and m.created_at >= cm.joined_at
    order by m.conversation_sequence desc limit 1) lm on true
  left join lateral (
    select t.translated_text from message_translations t, profiles me
    where t.message_id = lm.id and t.message_revision = lm.revision and me.id = auth.uid()
      and t.target_language = me.preferred_language
      and t.translation_style = me.preferred_translation_style
      and t.translation_status = 'completed') tr on true
  where cm.user_id = auth.uid() and cm.left_at is null
  order by coalesce(lm.created_at, c.created_at) desc;
$$;

create or replace function public.search_users(p_query text default '', p_limit integer default 30)
returns table (id uuid, display_name text, avatar_url text, preferred_language text)
language sql stable security definer set search_path = public as $$
  select p.id, p.display_name, p.avatar_url, p.preferred_language
  from profiles p
  where p.id <> auth.uid() and auth.uid() is not null
    and coalesce((p.privacy_settings ->> 'discoverable')::boolean, true)
    and p.display_name <> ''
    and (coalesce(trim(p_query), '') = ''
         or p.display_name ilike '%' || trim(p_query) || '%'
         or p.username ilike trim(p_query)
         or p.phone = trim(p_query))
  order by p.display_name limit least(greatest(p_limit, 1), 100);
$$;

-- ------------------------------------------------- service-role only (jobs)
create or replace function public.claim_translation_jobs(
  p_limit integer default 10, p_lock_seconds integer default 120, p_max_attempts integer default 5)
returns setof public.translation_jobs language sql security definer set search_path = public as $$
  with c as (
    select id from translation_jobs
    where attempts < p_max_attempts
      and ((status = 'pending' and (next_retry_at is null or next_retry_at <= now()))
        or (status = 'processing' and locked_until < now()))
    order by created_at limit p_limit
    for update skip locked)
  update translation_jobs j
     set status = 'processing', attempts = j.attempts + 1,
         locked_until = now() + make_interval(secs => p_lock_seconds)
    from c where j.id = c.id
  returning j.*;
$$;

create or replace function public.match_expressions(p_text text, p_limit integer default 5)
returns table (
  id uuid, expression text, intended_meaning text, sinhala_equivalent text,
  tamil_equivalent text, english_meaning text, tone text, usage_context text,
  verification_status text, score real)
language sql stable security definer set search_path = public, extensions as $$
  select e.id, e.expression, e.intended_meaning, e.sinhala_equivalent, e.tamil_equivalent,
         e.english_meaning, e.tone, e.usage_context, e.verification_status,
         max(case when p_text like '%' || v.normalized_variant || '%' then 1.0::real
                  else word_similarity(v.normalized_variant, p_text) end) as score
  from expression_variants v join linguistic_expressions e on e.id = v.expression_id
  where e.verification_status <> 'rejected'
    and (p_text like '%' || v.normalized_variant || '%'
         or word_similarity(v.normalized_variant, p_text) >= 0.6)
  group by e.id order by score desc limit p_limit;
$$;

-- Lock down function execution.
revoke execute on all functions in schema public from public, anon;
grant execute on function
  public.create_direct_conversation(uuid), public.create_group(text, uuid[], text),
  public.update_group(uuid, text, text, text), public.group_add_members(uuid, uuid[]),
  public.group_remove_member(uuid, uuid), public.group_set_role(uuid, uuid, text),
  public.send_message(uuid, uuid, text, uuid), public.edit_message(uuid, text),
  public.delete_message(uuid), public.ensure_translations(uuid, integer),
  public.mark_delivered(uuid), public.mark_read(uuid, bigint),
  public.list_conversations(), public.search_users(text, integer),
  public.is_active_member(uuid), public.my_conversation_ids(),
  public.can_read_message(uuid), public.shares_conversation(uuid),
  public.member_role(uuid, uuid)
  to authenticated;
revoke execute on function public.claim_translation_jobs(integer, integer, integer) from authenticated;
revoke execute on function public.match_expressions(text, integer) from authenticated;
grant execute on function public.claim_translation_jobs(integer, integer, integer) to service_role;
grant execute on function public.match_expressions(text, integer) to service_role;

-- --------------------------------------------------------------- realtime
do $$
declare t text;
begin
  foreach t in array array['messages', 'message_translations', 'message_receipts',
                           'conversation_members', 'conversations']
  loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------- storage
insert into storage.buckets (id, name, public, file_size_limit)
  values ('attachments', 'attachments', false, 10485760)
  on conflict (id) do nothing;

create policy attachments_read on storage.objects for select to authenticated
  using (bucket_id = 'attachments'
         and public.is_active_member(((storage.foldername(name))[1])::uuid));
create policy attachments_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'attachments'
         and public.is_active_member(((storage.foldername(name))[1])::uuid));
