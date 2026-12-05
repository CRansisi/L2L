-- Link To Lanka (L2L) Phase 1: Group Management
-- Essential additions:
-- 1) Per-user cleared_before_sequence watermark + clear_conversation_history RPC
--    so clearing chat history hides prior messages only for the calling user
--    and never deletes messages for other conversation members.
-- 2) transfer_group_ownership RPC so a group owner can transfer ownership to
--    another active member before leaving the group.

alter table public.conversation_members
  add column if not exists cleared_before_sequence bigint not null default 0;

-- Update message visibility to also respect the caller's per-user clear watermark.
create or replace function public.can_read_message(p_message_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from messages m
    join conversation_members cm on cm.conversation_id = m.conversation_id
    where m.id = p_message_id and cm.user_id = auth.uid()
      and m.created_at >= cm.joined_at
      and m.conversation_sequence > cm.cleared_before_sequence
      and (cm.left_at is null or m.created_at <= cm.left_at));
$$;

-- Update inbox summary so cleared messages do not appear as last_message or unread.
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
  left join lateral (
    select m.* from messages m
    where m.conversation_id = c.id
      and m.created_at >= cm.joined_at
      and m.conversation_sequence > cm.cleared_before_sequence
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

-- Per-user persistent chat clear: only advances auth.uid()'s watermark.
create or replace function public.clear_conversation_history(p_conversation_id uuid)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  seq bigint;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  -- Check membership before reading conversations to avoid an existence oracle.
  if not exists (
    select 1 from conversation_members
    where conversation_id = p_conversation_id and user_id = uid
  ) then
    raise exception 'not_a_member';
  end if;

  -- FOR SHARE serializes with assign_message_sequence() so in-flight inserts
  -- commit their sequence before the clear watermark is captured.
  select last_sequence into seq
    from conversations
   where id = p_conversation_id
     for share;
  if not found then raise exception 'conversation_not_found'; end if;

  update conversation_members
     set cleared_before_sequence = greatest(cleared_before_sequence, coalesce(seq, 0)),
         last_read_sequence = greatest(last_read_sequence, coalesce(seq, 0))
   where conversation_id = p_conversation_id
     and user_id = uid;

  return coalesce(seq, 0);
end $$;

-- Allows a group owner to transfer ownership to another active member atomically.
create or replace function public.transfer_group_ownership(
  p_conversation_id uuid, p_new_owner_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  if p_new_owner_id is null or p_new_owner_id = uid then
    raise exception 'invalid_new_owner';
  end if;

  -- Lock the group row to serialize concurrent ownership changes / removals.
  perform 1 from conversations
   where id = p_conversation_id and conversation_type = 'group'
     for update;
  if not found then
    raise exception 'not_a_group';
  end if;

  if public.member_role(p_conversation_id, uid) is distinct from 'owner' then
    raise exception 'forbidden';
  end if;
  if public.member_role(p_conversation_id, p_new_owner_id) is null then
    raise exception 'target_not_a_member';
  end if;

  update conversation_members
     set role = 'owner'
   where conversation_id = p_conversation_id
     and user_id = p_new_owner_id
     and left_at is null;
  if not found then
    raise exception 'target_not_a_member';
  end if;

  update conversation_members
     set role = 'admin'
   where conversation_id = p_conversation_id
     and user_id = uid
     and role = 'owner'
     and left_at is null;
  if not found then
    raise exception 'forbidden';
  end if;
end $$;

-- Serialize member removal with transfer_group_ownership() on the same group row
-- so an admin or self-exiting member cannot remove a newly promoted owner mid-transfer.
create or replace function public.group_remove_member(
  p_conversation_id uuid, p_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  my_role text;
  target_role text;
begin
  if uid is null then raise exception 'not_authenticated'; end if;

  perform 1 from conversations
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

  update conversation_members set left_at = now()
   where conversation_id = p_conversation_id and user_id = p_user_id and left_at is null;
end $$;

revoke execute on function public.clear_conversation_history(uuid) from public, anon;
grant execute on function public.clear_conversation_history(uuid) to authenticated;

revoke execute on function public.transfer_group_ownership(uuid, uuid) from public, anon;
grant execute on function public.transfer_group_ownership(uuid, uuid) to authenticated;

revoke execute on function public.group_remove_member(uuid, uuid) from public, anon;
grant execute on function public.group_remove_member(uuid, uuid) to authenticated;
