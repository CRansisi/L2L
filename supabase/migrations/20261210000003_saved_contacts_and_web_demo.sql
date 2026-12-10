-- Link To Lanka (L2L): Strict saved-contacts privacy + in-app exact-phone contact addition
-- + optional Web Demo Contact (without auto-reply) for Netlify evaluation.

-- 1. Look up a registered L2L user ONLY by exact normalized phone suffix (>= 7 digits)
--    and save them into caller's user_contacts so Web and Mobile users can add each other
--    without exposing a public user directory.
create or replace function public.add_contact_by_phone(
  p_phone text,
  p_custom_name text default null
)
returns table (
  id uuid,
  display_name text,
  phone text,
  avatar_url text,
  preferred_language text
)
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  suffix text;
  clean_name text := trim(coalesce(p_custom_name, ''));
  matched public.profiles%rowtype;
begin
  if uid is null then
    raise exception 'not_authenticated';
  end if;

  suffix := right(digits, 9);
  if char_length(suffix) < 7 then
    raise exception 'invalid_phone_number';
  end if;

  select p.*
    into matched
    from public.profiles p
   where p.id <> uid
     and p.phone is not null
     and char_length(regexp_replace(p.phone, '\D', '', 'g')) >= 7
     and right(regexp_replace(p.phone, '\D', '', 'g'), 9) = suffix
   limit 1;

  if not found then
    raise exception 'user_not_found';
  end if;

  if clean_name = '' then
    clean_name := coalesce(nullif(matched.display_name, ''), matched.phone);
  end if;

  insert into public.user_contacts (user_id, contact_user_id, custom_name, custom_phone)
  values (uid, matched.id, clean_name, matched.phone)
  on conflict (user_id, contact_user_id) do update
    set custom_name = excluded.custom_name,
        custom_phone = excluded.custom_phone,
        updated_at = now();

  return query
  select matched.id,
         clean_name,
         matched.phone,
         matched.avatar_url,
         matched.preferred_language;
end $$;

-- 2. Lists ONLY contacts explicitly saved by the caller in user_contacts,
--    plus (when p_include_demo = true on Web) any designated demo contact.
create or replace function public.list_saved_contacts(
  p_include_demo boolean default false
)
returns table (
  id uuid,
  display_name text,
  phone text,
  avatar_url text,
  preferred_language text,
  is_demo boolean
)
language sql stable security definer set search_path = public as $$
  select p.id,
         coalesce(nullif(uc.custom_name, ''), p.display_name, ''),
         coalesce(nullif(uc.custom_phone, ''), p.phone),
         p.avatar_url,
         p.preferred_language,
         coalesce((p.privacy_settings ->> 'is_demo')::boolean, false) as is_demo
  from public.profiles p
  left join public.user_contacts uc
    on uc.user_id = auth.uid()
   and uc.contact_user_id = p.id
  where auth.uid() is not null
    and p.id <> auth.uid()
    and (
      uc.user_id is not null
      or (p_include_demo and coalesce((p.privacy_settings ->> 'is_demo')::boolean, false))
    )
  order by coalesce((p.privacy_settings ->> 'is_demo')::boolean, false) asc,
           coalesce(nullif(uc.custom_name, ''), p.display_name, '');
$$;

-- 3. Lock down search_users so callers can only search within their saved contacts
--    or designated demo contact (never arbitrary registered strangers).
create or replace function public.search_users(p_query text default '', p_limit integer default 30)
returns table (id uuid, display_name text, avatar_url text, preferred_language text)
language sql stable security definer set search_path = public as $$
  select p.id,
         coalesce(nullif(uc.custom_name, ''), p.display_name),
         p.avatar_url,
         p.preferred_language
  from public.profiles p
  left join public.user_contacts uc
    on uc.user_id = auth.uid() and uc.contact_user_id = p.id
  where p.id <> auth.uid() and auth.uid() is not null
    and p.display_name <> ''
    and (
      uc.user_id is not null
      or coalesce((p.privacy_settings ->> 'is_demo')::boolean, false)
    )
    and (coalesce(trim(p_query), '') = ''
         or coalesce(nullif(uc.custom_name, ''), p.display_name) ilike '%' || trim(p_query) || '%'
         or p.display_name ilike '%' || trim(p_query) || '%'
         or p.username ilike trim(p_query)
         or p.phone = trim(p_query))
  order by coalesce(nullif(uc.custom_name, ''), p.display_name)
  limit least(greatest(p_limit, 1), 100);
$$;

revoke execute on function
  public.add_contact_by_phone(text, text),
  public.list_saved_contacts(boolean),
  public.search_users(text, integer)
  from public, anon;

grant execute on function
  public.add_contact_by_phone(text, text),
  public.list_saved_contacts(boolean),
  public.search_users(text, integer)
  to authenticated;

notify pgrst, 'reload schema';
