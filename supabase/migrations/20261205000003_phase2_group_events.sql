-- Link To Lanka (L2L) Phase 2: Group Membership & Metadata Activity Events.
-- Stores WhatsApp-style group system events separately from user messages so
-- they never trigger translation jobs, delivery receipts, or unread counters,
-- while enforcing equivalent membership-interval RLS via can_read_group_event().

create table if not exists public.group_events (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  event_type text not null check (
    event_type in (
      'group_created',
      'member_added',
      'member_joined_invite',
      'member_left',
      'member_removed',
      'member_promoted',
      'member_demoted',
      'group_name_changed',
      'group_description_changed'
    )
  ),
  actor_id uuid references public.profiles (id) on delete set null,
  target_user_id uuid references public.profiles (id) on delete set null,
  conversation_sequence bigint not null default 0,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists group_events_conv_seq_idx
  on public.group_events (conversation_id, conversation_sequence desc, created_at desc);

create or replace function public.can_read_group_event(p_event_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from group_events ge
    join conversation_members cm on cm.conversation_id = ge.conversation_id
    where ge.id = p_event_id
      and cm.user_id = auth.uid()
      and ge.created_at >= cm.joined_at
      and (cm.left_at is null or ge.created_at <= cm.left_at)
  );
$$;

alter table public.group_events enable row level security;

revoke all on public.group_events from public, anon;
grant select on public.group_events to authenticated;

drop policy if exists group_events_select on public.group_events;
create policy group_events_select on public.group_events
  for select to authenticated
  using (public.can_read_group_event(id));

revoke execute on function public.can_read_group_event(uuid) from public, anon;
grant execute on function public.can_read_group_event(uuid) to authenticated;

-- Internal helper called only by SECURITY DEFINER RPCs inside the same txn.
create or replace function public._record_group_event(
  p_conversation_id uuid,
  p_event_type text,
  p_actor_id uuid,
  p_target_user_id uuid default null,
  p_sequence bigint default null,
  p_metadata jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  seq bigint := p_sequence;
  actor_display text;
  target_display text;
  merged_meta jsonb := coalesce(p_metadata, '{}'::jsonb);
begin
  if seq is null then
    select coalesce(last_sequence, 0) into seq
      from conversations
     where id = p_conversation_id;
  end if;

  if p_actor_id is not null then
    select nullif(trim(display_name), '') into actor_display
      from profiles
     where id = p_actor_id;
    if actor_display is not null then
      merged_meta := merged_meta || jsonb_build_object('actor_name', actor_display);
    end if;
  end if;

  if p_target_user_id is not null then
    select nullif(trim(display_name), '') into target_display
      from profiles
     where id = p_target_user_id;
    if target_display is not null then
      merged_meta := merged_meta || jsonb_build_object('target_name', target_display);
    end if;
  end if;

  insert into group_events (
    conversation_id, event_type, actor_id, target_user_id, conversation_sequence, metadata
  )
  values (
    p_conversation_id, p_event_type, p_actor_id, p_target_user_id, coalesce(seq, 0), merged_meta
  );
end $$;

revoke execute on function public._record_group_event(uuid, text, uuid, uuid, bigint, jsonb)
  from public, anon, authenticated;

-- ---------------------------------------------------------- RPC integrations

create or replace function public.create_group(
  p_name text,
  p_member_ids uuid[],
  p_description text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  conv uuid;
  clean_name text := trim(coalesce(p_name, ''));
  rec record;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if char_length(clean_name) not between 1 and 80 then
    raise exception 'invalid_group_name';
  end if;
  if coalesce(array_length(p_member_ids, 1), 0) > 255 then
    raise exception 'too_many_members';
  end if;

  insert into conversations (conversation_type, name, description, created_by)
    values ('group', clean_name, p_description, uid)
    returning id into conv;

  insert into conversation_members (conversation_id, user_id, role)
    values (conv, uid, 'owner');

  perform public._record_group_event(
    conv,
    'group_created',
    uid,
    null,
    0,
    jsonb_build_object('name', clean_name)
  );

  for rec in
    with inserted as (
      insert into conversation_members (conversation_id, user_id, role)
        select conv, p.id, 'member'
          from profiles p
         where p.id = any (coalesce(p_member_ids, '{}'))
           and p.id <> uid
      on conflict do nothing
      returning user_id
    )
    select user_id from inserted
  loop
    perform public._record_group_event(conv, 'member_added', uid, rec.user_id, 0);
  end loop;

  return conv;
end $$;

create or replace function public.update_group(
  p_conversation_id uuid,
  p_name text,
  p_description text default null,
  p_avatar_url text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  old_name text;
  old_desc text;
  conv_seq bigint;
  next_name text;
  trimmed_input_name text := nullif(trim(coalesce(p_name, '')), '');
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if coalesce(public.member_role(p_conversation_id, uid), '') not in ('owner', 'admin') then
    raise exception 'forbidden';
  end if;

  select name, description, last_sequence
    into old_name, old_desc, conv_seq
    from conversations
   where id = p_conversation_id and conversation_type = 'group'
     for update;
  if not found then raise exception 'not_a_group'; end if;

  next_name := coalesce(trimmed_input_name, old_name);

  update conversations
     set name = next_name,
         description = coalesce(p_description, description),
         avatar_url = coalesce(p_avatar_url, avatar_url)
   where id = p_conversation_id and conversation_type = 'group';

  if next_name is distinct from old_name then
    perform public._record_group_event(
      p_conversation_id,
      'group_name_changed',
      uid,
      null,
      coalesce(conv_seq, 0),
      jsonb_build_object('old_name', coalesce(old_name, ''), 'new_name', coalesce(next_name, ''))
    );
  end if;

  if p_description is not null
     and nullif(trim(p_description), '') is distinct from nullif(trim(coalesce(old_desc, '')), '') then
    perform public._record_group_event(
      p_conversation_id,
      'group_description_changed',
      uid,
      null,
      coalesce(conv_seq, 0),
      jsonb_build_object(
        'old_description', coalesce(old_desc, ''),
        'new_description', trim(p_description)
      )
    );
  end if;
end $$;

create or replace function public.group_add_members(
  p_conversation_id uuid,
  p_user_ids uuid[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  conv_seq bigint;
  rec record;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if coalesce(public.member_role(p_conversation_id, uid), '') not in ('owner', 'admin') then
    raise exception 'forbidden';
  end if;

  select last_sequence into conv_seq
    from conversations
   where id = p_conversation_id and conversation_type = 'group'
     for update;
  if not found then
    raise exception 'not_a_group';
  end if;

  for rec in
    with inserted as (
      insert into conversation_members (
        conversation_id, user_id, role, cleared_before_sequence, last_read_sequence
      )
        select p_conversation_id, p.id, 'member', coalesce(conv_seq, 0), coalesce(conv_seq, 0)
          from profiles p
         where p.id = any (p_user_ids)
           and not exists (
             select 1 from conversation_members
              where conversation_id = p_conversation_id
                and user_id = p.id
                and left_at is null
           )
      on conflict do nothing
      returning user_id
    )
    select user_id from inserted
  loop
    perform public._record_group_event(
      p_conversation_id,
      'member_added',
      uid,
      rec.user_id,
      coalesce(conv_seq, 0)
    );
  end loop;
end $$;

create or replace function public.group_remove_member(
  p_conversation_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  my_role text;
  target_role text;
  conv_type text;
  conv_seq bigint;
begin
  if uid is null then raise exception 'not_authenticated'; end if;

  select conversation_type, last_sequence
    into conv_type, conv_seq
    from conversations
   where id = p_conversation_id
     for update;
  if not found then raise exception 'forbidden'; end if;

  my_role := public.member_role(p_conversation_id, uid);
  target_role := public.member_role(p_conversation_id, p_user_id);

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

  update conversation_members
     set left_at = now()
   where conversation_id = p_conversation_id
     and user_id = p_user_id
     and left_at is null;

  if found and conv_type = 'group' then
    perform public._record_group_event(
      p_conversation_id,
      case when p_user_id = uid then 'member_left' else 'member_removed' end,
      uid,
      p_user_id,
      coalesce(conv_seq, 0)
    );
  end if;
end $$;

create or replace function public.group_set_role(
  p_conversation_id uuid,
  p_user_id uuid,
  p_role text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  conv_seq bigint;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if public.member_role(p_conversation_id, uid) is distinct from 'owner' then
    raise exception 'forbidden';
  end if;
  if p_role not in ('admin', 'member') or p_user_id = uid then
    raise exception 'invalid_role_change';
  end if;

  select last_sequence into conv_seq
    from conversations
   where id = p_conversation_id and conversation_type = 'group'
     for update;
  if not found then raise exception 'not_a_group'; end if;

  update conversation_members
     set role = p_role
   where conversation_id = p_conversation_id
     and user_id = p_user_id
     and left_at is null
     and role is distinct from p_role;

  if found then
    perform public._record_group_event(
      p_conversation_id,
      case when p_role = 'admin' then 'member_promoted' else 'member_demoted' end,
      uid,
      p_user_id,
      coalesce(conv_seq, 0)
    );
  end if;
end $$;

create or replace function public.join_group_by_invite(p_token text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  clean_token text := trim(coalesce(p_token, ''));
  conv_id uuid;
  conv_seq bigint;
  member_cnt bigint;
  inserted_id uuid;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if clean_token = '' then raise exception 'invite_invalid_or_revoked'; end if;
  if not exists (select 1 from profiles where id = uid) then
    raise exception 'profile_not_found';
  end if;

  select gi.conversation_id into conv_id
    from group_invites gi
   where gi.token = clean_token
     and gi.revoked_at is null
     and (gi.expires_at is null or gi.expires_at > now());
  if conv_id is null then raise exception 'invite_invalid_or_revoked'; end if;

  select last_sequence into conv_seq
    from conversations
   where id = conv_id and conversation_type = 'group'
     for update;
  if not found then raise exception 'invite_invalid_or_revoked'; end if;

  if not exists (
    select 1 from group_invites gi
     where gi.token = clean_token
       and gi.conversation_id = conv_id
       and gi.revoked_at is null
       and (gi.expires_at is null or gi.expires_at > now())
  ) then
    raise exception 'invite_invalid_or_revoked';
  end if;

  if exists (
    select 1 from conversation_members
     where conversation_id = conv_id and user_id = uid and left_at is null
  ) then
    return conv_id;
  end if;

  select count(*) into member_cnt
    from conversation_members
   where conversation_id = conv_id and left_at is null;
  if member_cnt >= 256 then
    raise exception 'too_many_members';
  end if;

  insert into conversation_members (
    conversation_id, user_id, role, cleared_before_sequence, last_read_sequence
  )
  values (
    conv_id, uid, 'member', coalesce(conv_seq, 0), coalesce(conv_seq, 0)
  )
  on conflict do nothing
  returning id into inserted_id;

  if inserted_id is not null then
    perform public._record_group_event(
      conv_id,
      'member_joined_invite',
      uid,
      uid,
      coalesce(conv_seq, 0)
    );
  end if;

  return conv_id;
end $$;

revoke execute on function public.create_group(text, uuid[], text) from public, anon;
grant execute on function public.create_group(text, uuid[], text) to authenticated;

revoke execute on function public.update_group(uuid, text, text, text) from public, anon;
grant execute on function public.update_group(uuid, text, text, text) to authenticated;

revoke execute on function public.group_add_members(uuid, uuid[]) from public, anon;
grant execute on function public.group_add_members(uuid, uuid[]) to authenticated;

revoke execute on function public.group_remove_member(uuid, uuid) from public, anon;
grant execute on function public.group_remove_member(uuid, uuid) to authenticated;

revoke execute on function public.group_set_role(uuid, uuid, text) from public, anon;
grant execute on function public.group_set_role(uuid, uuid, text) to authenticated;

revoke execute on function public.join_group_by_invite(text) from public, anon;
grant execute on function public.join_group_by_invite(text) to authenticated;

do $$
begin
  begin
    alter publication supabase_realtime add table public.group_events;
  exception when duplicate_object then null;
  end;
end $$;
