-- Link To Lanka (L2L): Phone Number Change Notifications & Group Last-Message Sender.
-- 1. Allows 'phone_number_changed' events in group_events across both direct & group chats.
-- 2. Adds notify_phone_number_changed(p_old_phone, p_new_phone) RPC.
-- 3. Extends list_conversations() to include last_message_sender_id,
--    last_message_sender_name, last_message_attachment_mime, and
--    last_message_attachment_name so group previews display "<Sender>: <msg>".

do $$
declare
  c_name text;
begin
  select conname into c_name
    from pg_constraint
   where conrelid = 'public.group_events'::regclass
     and contype = 'c'
     and pg_get_constraintdef(oid) like '%event_type%';

  if c_name is not null then
    execute format('alter table public.group_events drop constraint %I', c_name);
  end if;
end $$;

alter table public.group_events
  add constraint group_events_event_type_check
  check (
    event_type in (
      'group_created',
      'member_added',
      'member_joined_invite',
      'member_left',
      'member_removed',
      'member_promoted',
      'member_demoted',
      'group_name_changed',
      'group_description_changed',
      'phone_number_changed'
    )
  );

create or replace function public.notify_phone_number_changed(
  p_old_phone text,
  p_new_phone text
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  display_name_val text;
  rec record;
  latest_seq bigint;
  notified_count integer := 0;
begin
  if uid is null then
    raise exception 'not_authenticated';
  end if;

  select nullif(trim(display_name), '')
    into display_name_val
    from profiles
   where id = uid;

  for rec in
    select distinct c.id
      from conversation_members cm
      join conversations c on c.id = cm.conversation_id
     where cm.user_id = uid
       and cm.left_at is null
  loop
    select coalesce(max(m.conversation_sequence), 0)
      into latest_seq
      from messages m
     where m.conversation_id = rec.id;

    perform public._record_group_event(
      rec.id,
      'phone_number_changed',
      uid,
      uid,
      latest_seq,
      jsonb_build_object(
        'old_phone', coalesce(trim(p_old_phone), ''),
        'new_phone', coalesce(trim(p_new_phone), ''),
        'actor_name', coalesce(display_name_val, '')
      )
    );
    notified_count := notified_count + 1;
  end loop;

  return notified_count;
end $$;

revoke execute on function public.notify_phone_number_changed(text, text) from public, anon;
grant execute on function public.notify_phone_number_changed(text, text) to authenticated;

drop function if exists public.list_conversations();

create or replace function public.list_conversations()
returns table (
  id uuid, conversation_type text, name text, avatar_url text,
  last_message_text text, last_message_at timestamptz, unread_count bigint,
  is_favourite boolean, other_user_id uuid,
  last_message_sender_id uuid, last_message_sender_name text,
  last_message_attachment_mime text, last_message_attachment_name text)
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
    op.id,
    lm.sender_id,
    case when lm.id is null or lm.deleted_at is not null then null
         when lm.sender_id = auth.uid() then 'You'
         else coalesce(nullif(lm_uc.custom_name, ''), nullif(lm_sender.display_name, ''), lm_sender.phone, '') end,
    case when lm.id is null or lm.deleted_at is not null then null else lm_att.mime_type end,
    case when lm.id is null or lm.deleted_at is not null then null else lm_att.file_name end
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
  left join profiles lm_sender on lm_sender.id = lm.sender_id
  left join user_contacts lm_uc
    on lm_uc.user_id = auth.uid() and lm_uc.contact_user_id = lm.sender_id
  left join lateral (
    select ma.mime_type, ma.file_name from message_attachments ma
    where ma.message_id = lm.id
    order by ma.created_at asc limit 1) lm_att on true
  left join lateral (
    select t.translated_text from message_translations t, profiles me
    where t.message_id = lm.id and t.message_revision = lm.revision and me.id = auth.uid()
      and t.target_language = coalesce(cm.preferred_language, me.preferred_language)
      and t.translation_style = me.preferred_translation_style
      and t.translation_status = 'completed') tr on true
  where cm.user_id = auth.uid() and cm.left_at is null
  order by coalesce(lm.created_at, c.created_at) desc;
$$;
