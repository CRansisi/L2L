-- Link To Lanka (L2L): Direct Contact Info, Custom Contacts, Per-Chat Language, Groups in Common, and Blocking.

-- --------------------------------------------------- per-chat language override
alter table public.conversation_members
  add column if not exists preferred_language text
    check (preferred_language in ('si', 'ta', 'en', 'si-Latn', 'ta-Latn'));

-- ---------------------------------------------------------------- user_contacts
create table if not exists public.user_contacts (
  user_id uuid not null references public.profiles (id) on delete cascade,
  contact_user_id uuid not null references public.profiles (id) on delete cascade,
  custom_name text not null default '',
  custom_phone text,
  updated_at timestamptz not null default now(),
  primary key (user_id, contact_user_id),
  check (user_id <> contact_user_id)
);

alter table public.user_contacts enable row level security;

create policy user_contacts_own on public.user_contacts
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create trigger user_contacts_touch before update on public.user_contacts
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------- blocked_users
create table if not exists public.blocked_users (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

alter table public.blocked_users enable row level security;

create policy blocked_users_select on public.blocked_users
  for select to authenticated
  using (blocker_id = auth.uid() or blocked_id = auth.uid());

create policy blocked_users_insert on public.blocked_users
  for insert to authenticated
  with check (blocker_id = auth.uid());

-- Only the user who initiated the block can unblock.
create policy blocked_users_delete on public.blocked_users
  for delete to authenticated
  using (blocker_id = auth.uid());

do $$
declare t text;
begin
  foreach t in array array['blocked_users', 'user_contacts']
  loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- --------------------------------------------------------- block enforcement
create or replace function public.is_direct_conversation_blocked(
  p_conversation_id uuid, p_user_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from conversations c
    join conversation_members ocm
      on ocm.conversation_id = c.id
     and ocm.user_id <> p_user_id
     and ocm.left_at is null
    join blocked_users b
      on (b.blocker_id = p_user_id and b.blocked_id = ocm.user_id)
      or (b.blocker_id = ocm.user_id and b.blocked_id = p_user_id)
    where c.id = p_conversation_id
      and c.conversation_type = 'direct'
  );
$$;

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
  if public.is_direct_conversation_blocked(p_conversation_id, uid) then
    raise exception 'conversation_blocked';
  end if;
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

-- ---------------------------------------------------------------- RPCs
create or replace function public.get_direct_contact_info(p_conversation_id uuid)
returns table (
  user_id uuid,
  display_name text,
  phone text,
  avatar_url text,
  preferred_language text,
  custom_name text,
  custom_phone text,
  blocked_by_me boolean,
  blocked_by_other boolean
)
language sql stable security definer set search_path = public as $$
  select p.id,
         coalesce(p.display_name, ''),
         p.phone,
         p.avatar_url,
         p.preferred_language,
         uc.custom_name,
         uc.custom_phone,
         exists (
           select 1 from blocked_users b
           where b.blocker_id = auth.uid() and b.blocked_id = p.id
         ) as blocked_by_me,
         exists (
           select 1 from blocked_users b
           where b.blocker_id = p.id and b.blocked_id = auth.uid()
         ) as blocked_by_other
  from conversations c
  join conversation_members me
    on me.conversation_id = c.id and me.user_id = auth.uid() and me.left_at is null
  join conversation_members ocm
    on ocm.conversation_id = c.id and ocm.user_id <> auth.uid()
  join profiles p on p.id = ocm.user_id
  left join user_contacts uc
    on uc.user_id = auth.uid() and uc.contact_user_id = p.id
  where c.id = p_conversation_id
    and c.conversation_type = 'direct'
  limit 1;
$$;

create or replace function public.upsert_user_contact(
  p_contact_user_id uuid,
  p_custom_name text,
  p_custom_phone text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  clean_name text := trim(coalesce(p_custom_name, ''));
  clean_phone text := nullif(trim(coalesce(p_custom_phone, '')), '');
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_contact_user_id is null or p_contact_user_id = uid then
    raise exception 'invalid_user';
  end if;
  if char_length(clean_name) = 0 then
    raise exception 'invalid_contact_name';
  end if;

  insert into public.user_contacts (user_id, contact_user_id, custom_name, custom_phone)
  values (uid, p_contact_user_id, clean_name, clean_phone)
  on conflict (user_id, contact_user_id) do update
    set custom_name = excluded.custom_name,
        custom_phone = excluded.custom_phone,
        updated_at = now();
end $$;

create or replace function public.block_user(p_target_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_target_user_id is null or p_target_user_id = uid then
    raise exception 'invalid_user';
  end if;
  insert into public.blocked_users (blocker_id, blocked_id)
  values (uid, p_target_user_id)
  on conflict do nothing;
end $$;

create or replace function public.unblock_user(p_target_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  delete from public.blocked_users
   where blocker_id = uid and blocked_id = p_target_user_id;
end $$;

create or replace function public.groups_in_common(p_other_user_id uuid)
returns table (
  id uuid,
  name text,
  avatar_url text,
  member_count bigint,
  member_names text
)
language sql stable security definer set search_path = public as $$
  select c.id,
         coalesce(c.name, ''),
         c.avatar_url,
         (select count(*)
          from conversation_members cnt
          where cnt.conversation_id = c.id and cnt.left_at is null) as member_count,
         (select string_agg(coalesce(nullif(uc.custom_name, ''), mp.display_name), ', ' order by mp.display_name)
          from conversation_members m
          join profiles mp on mp.id = m.user_id
          left join user_contacts uc
            on uc.user_id = auth.uid() and uc.contact_user_id = mp.id
          where m.conversation_id = c.id
            and m.left_at is null
            and m.user_id <> auth.uid()) as member_names
  from conversations c
  join conversation_members me
    on me.conversation_id = c.id and me.user_id = auth.uid() and me.left_at is null
  join conversation_members other
    on other.conversation_id = c.id and other.user_id = p_other_user_id and other.left_at is null
  where c.conversation_type = 'group'
  order by c.updated_at desc;
$$;

-- Apply custom contact names and per-chat translation language in list_conversations.
create or replace function public.list_conversations()
returns table (
  id uuid, conversation_type text, name text, avatar_url text,
  last_message_text text, last_message_at timestamptz, unread_count bigint,
  is_favourite boolean, other_user_id uuid)
language sql stable security definer set search_path = public as $$
  select c.id, c.conversation_type,
    case when c.conversation_type = 'direct'
         then coalesce(nullif(uc.custom_name, ''), op.display_name, '')
         else coalesce(c.name, '') end,
    case when c.conversation_type = 'direct' then op.avatar_url else c.avatar_url end,
    case when lm.id is null then null
         when lm.deleted_at is not null then ''
         when lm.sender_id = auth.uid() then lm.original_text
         else coalesce(tr.translated_text, lm.original_text) end,
    lm.created_at,
    (select count(*) from messages um
      where um.conversation_id = c.id and um.sender_id <> auth.uid() and um.deleted_at is null
        and um.conversation_sequence > cm.last_read_sequence
        and um.conversation_sequence > cm.cleared_before_sequence
        and um.created_at >= cm.joined_at),
    cm.is_favourite,
    op.id
  from conversation_members cm
  join conversations c on c.id = cm.conversation_id
  left join lateral (
    select p.id, p.display_name, p.avatar_url from conversation_members ocm
    join profiles p on p.id = ocm.user_id
    where c.conversation_type = 'direct' and ocm.conversation_id = c.id and ocm.user_id <> auth.uid()
    limit 1) op on true
  left join user_contacts uc
    on uc.user_id = auth.uid() and uc.contact_user_id = op.id
  left join lateral (
    select m.* from messages m
    where m.conversation_id = c.id
      and m.created_at >= cm.joined_at
      and m.conversation_sequence > cm.cleared_before_sequence
    order by m.conversation_sequence desc limit 1) lm on true
  left join lateral (
    select t.translated_text from message_translations t, profiles me
    where t.message_id = lm.id and t.message_revision = lm.revision and me.id = auth.uid()
      and t.target_language = coalesce(cm.preferred_language, me.preferred_language)
      and t.translation_style = me.preferred_translation_style
      and t.translation_status = 'completed') tr on true
  where cm.user_id = auth.uid() and cm.left_at is null
  order by coalesce(lm.created_at, c.created_at) desc;
$$;

create or replace function public.enqueue_translations(p_message_id uuid, p_exclude_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare m messages;
begin
  select * into m from messages where id = p_message_id;
  insert into translation_jobs (message_id, message_revision, target_language, translation_style)
    select distinct m.id, m.revision, coalesce(cm.preferred_language, p.preferred_language), p.preferred_translation_style
    from conversation_members cm join profiles p on p.id = cm.user_id
    where cm.conversation_id = m.conversation_id and cm.left_at is null
      and cm.user_id <> p_exclude_user
  on conflict do nothing;
  insert into message_translations
      (message_id, message_revision, target_language, translation_style, translation_status)
    select distinct m.id, m.revision, coalesce(cm.preferred_language, p.preferred_language), p.preferred_translation_style, 'pending'
    from conversation_members cm join profiles p on p.id = cm.user_id
    where cm.conversation_id = m.conversation_id and cm.left_at is null
      and cm.user_id <> p_exclude_user
  on conflict do nothing;
end $$;
revoke execute on function public.enqueue_translations(uuid, uuid) from public, anon, authenticated;

create or replace function public.ensure_translations(p_conversation_id uuid, p_limit integer default 50)
returns integer language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  lang text; style text; n integer := 0; r record;
begin
  if not public.is_active_member(p_conversation_id) then raise exception 'not_a_member'; end if;
  select coalesce(cm.preferred_language, p.preferred_language), p.preferred_translation_style
    into lang, style
    from profiles p
    join conversation_members cm
      on cm.conversation_id = p_conversation_id
     and cm.user_id = p.id
     and cm.left_at is null
   where p.id = uid;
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

create or replace function public.set_conversation_language(
  p_conversation_id uuid,
  p_language text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  clean_lang text := nullif(trim(coalesce(p_language, '')), '');
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if not public.is_active_member(p_conversation_id) then raise exception 'not_a_member'; end if;
  if clean_lang is not null and clean_lang not in ('si', 'ta', 'en', 'si-Latn', 'ta-Latn') then
    raise exception 'invalid_language';
  end if;

  update public.conversation_members
     set preferred_language = clean_lang
   where conversation_id = p_conversation_id
     and user_id = uid
     and left_at is null;
end $$;

create or replace function public.search_users(p_query text default '', p_limit integer default 30)
returns table (id uuid, display_name text, avatar_url text, preferred_language text)
language sql stable security definer set search_path = public as $$
  select p.id,
         coalesce(nullif(uc.custom_name, ''), p.display_name),
         p.avatar_url,
         p.preferred_language
  from profiles p
  left join user_contacts uc
    on uc.user_id = auth.uid() and uc.contact_user_id = p.id
  where p.id <> auth.uid() and auth.uid() is not null
    and coalesce((p.privacy_settings ->> 'discoverable')::boolean, true)
    and p.display_name <> ''
    and (coalesce(trim(p_query), '') = ''
         or coalesce(nullif(uc.custom_name, ''), p.display_name) ilike '%' || trim(p_query) || '%'
         or p.display_name ilike '%' || trim(p_query) || '%'
         or p.username ilike trim(p_query)
         or p.phone = trim(p_query))
  order by coalesce(nullif(uc.custom_name, ''), p.display_name)
  limit least(greatest(p_limit, 1), 100);
$$;

create or replace function public.lookup_avatars_by_phone(p_phones text[])
returns table (
  user_id uuid,
  phone text,
  avatar_url text
)
language sql stable security definer set search_path = public as $$
  select p.id, p.phone, p.avatar_url
  from profiles p
  where auth.uid() is not null
    and p.avatar_url is not null
    and p.phone is not null
    and exists (
      select 1
      from unnest(coalesce(p_phones, '{}')) as req
      where right(regexp_replace(req, '\D', '', 'g'), 9) <> ''
        and right(regexp_replace(p.phone, '\D', '', 'g'), 9) =
            right(regexp_replace(req, '\D', '', 'g'), 9)
    );
$$;

revoke execute on function
  public.is_direct_conversation_blocked(uuid, uuid),
  public.get_direct_contact_info(uuid),
  public.upsert_user_contact(uuid, text, text),
  public.block_user(uuid),
  public.unblock_user(uuid),
  public.groups_in_common(uuid),
  public.set_conversation_language(uuid, text),
  public.lookup_avatars_by_phone(text[])
  from public, anon;

grant execute on function
  public.is_direct_conversation_blocked(uuid, uuid),
  public.get_direct_contact_info(uuid),
  public.upsert_user_contact(uuid, text, text),
  public.block_user(uuid),
  public.unblock_user(uuid),
  public.groups_in_common(uuid),
  public.set_conversation_language(uuid, text),
  public.lookup_avatars_by_phone(text[])
  to authenticated;
