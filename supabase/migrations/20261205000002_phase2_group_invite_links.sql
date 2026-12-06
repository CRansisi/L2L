-- Link To Lanka (L2L) Phase 2: WhatsApp-style Group Invite Links.
-- Adds group_invites table, RLS, and SECURITY DEFINER RPCs for creating,
-- resetting, revoking, previewing, and joining groups via invite links.

create table if not exists public.group_invites (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  token text not null unique,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  revoked_at timestamptz
);

create unique index if not exists group_invites_active_conv_uniq
  on public.group_invites (conversation_id)
  where revoked_at is null;

create index if not exists group_invites_token_active_idx
  on public.group_invites (token)
  where revoked_at is null;

alter table public.group_invites enable row level security;

revoke all on public.group_invites from public, anon;
grant select on public.group_invites to authenticated;

drop policy if exists group_invites_admin_read on public.group_invites;
create policy group_invites_admin_read on public.group_invites
  for select to authenticated
  using (coalesce(public.member_role(conversation_id, auth.uid()), '') in ('owner', 'admin'));

-- Returns the active invite link for a group, or creates/resets one atomically.
create or replace function public.get_or_create_group_invite(
  p_conversation_id uuid,
  p_force_reset boolean default false
)
returns table (
  token text,
  created_at timestamptz,
  expires_at timestamptz
)
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  uid uuid := auth.uid();
  existing public.group_invites;
  new_token text;
begin
  if uid is null then raise exception 'not_authenticated'; end if;

  perform 1 from conversations
   where id = p_conversation_id and conversation_type = 'group'
     for update;
  if not found then raise exception 'not_a_group'; end if;

  if coalesce(public.member_role(p_conversation_id, uid), '') not in ('owner', 'admin') then
    raise exception 'forbidden';
  end if;

  if not coalesce(p_force_reset, false) then
    select * into existing
      from group_invites gi
     where gi.conversation_id = p_conversation_id
       and gi.revoked_at is null
       and (gi.expires_at is null or gi.expires_at > now())
     limit 1;
    if found then
      return query select existing.token, existing.created_at, existing.expires_at;
      return;
    end if;
  end if;

  update group_invites
     set revoked_at = now()
   where conversation_id = p_conversation_id
     and revoked_at is null;

  new_token := replace(
    replace(rtrim(encode(extensions.gen_random_bytes(18), 'base64'), '='), '+', '-'),
    '/', '_'
  );

  return query
    insert into group_invites (conversation_id, token, created_by)
    values (p_conversation_id, new_token, uid)
    returning group_invites.token, group_invites.created_at, group_invites.expires_at;
end $$;

-- Deactivates the current invite link for a group without creating a replacement.
create or replace function public.revoke_group_invite(p_conversation_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not_authenticated'; end if;

  perform 1 from conversations
   where id = p_conversation_id and conversation_type = 'group'
     for update;
  if not found then raise exception 'not_a_group'; end if;

  if coalesce(public.member_role(p_conversation_id, uid), '') not in ('owner', 'admin') then
    raise exception 'forbidden';
  end if;

  update group_invites
     set revoked_at = now()
   where conversation_id = p_conversation_id
     and revoked_at is null;
end $$;

-- Returns minimal group metadata for a valid invite link preview before joining.
create or replace function public.get_group_invite_info(p_token text)
returns table (
  conversation_id uuid,
  name text,
  description text,
  avatar_url text,
  member_count bigint,
  is_member boolean,
  expires_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  clean_token text := trim(coalesce(p_token, ''));
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if clean_token = '' then raise exception 'invite_invalid_or_revoked'; end if;

  return query
    select c.id,
           coalesce(c.name, ''),
           c.description,
           c.avatar_url,
           (select count(*) from conversation_members cm
             where cm.conversation_id = c.id and cm.left_at is null),
           exists (
             select 1 from conversation_members cm
              where cm.conversation_id = c.id
                and cm.user_id = uid
                and cm.left_at is null
           ),
           gi.expires_at
      from group_invites gi
      join conversations c on c.id = gi.conversation_id
     where gi.token = clean_token
       and gi.revoked_at is null
       and (gi.expires_at is null or gi.expires_at > now())
       and c.conversation_type = 'group';

  if not found then
    raise exception 'invite_invalid_or_revoked';
  end if;
end $$;

-- Joins the authenticated caller to the group associated with an active invite token.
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

  -- Re-check after locking the conversation row to avoid races with concurrent revoke/reset.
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
  on conflict do nothing;

  return conv_id;
end $$;

revoke execute on function public.get_or_create_group_invite(uuid, boolean) from public, anon;
grant execute on function public.get_or_create_group_invite(uuid, boolean) to authenticated;

revoke execute on function public.revoke_group_invite(uuid) from public, anon;
grant execute on function public.revoke_group_invite(uuid) to authenticated;

revoke execute on function public.get_group_invite_info(text) from public, anon;
grant execute on function public.get_group_invite_info(text) to authenticated;

revoke execute on function public.join_group_by_invite(text) from public, anon;
grant execute on function public.join_group_by_invite(text) to authenticated;
