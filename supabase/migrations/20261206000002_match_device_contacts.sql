-- Link To Lanka (L2L): Privacy-preserving device contact matching.
-- Returns ONLY registered L2L users whose phone number matches one of the
-- caller's device contact phone numbers (normalized by last 9 digits).

create or replace function public.match_contacts_by_phone(p_phones text[])
returns table (
  id uuid,
  display_name text,
  phone text,
  avatar_url text,
  preferred_language text
)
language sql stable security definer set search_path = public as $$
  select p.id,
         coalesce(p.display_name, ''),
         p.phone,
         p.avatar_url,
         p.preferred_language
  from profiles p
  where auth.uid() is not null
    and p.id <> auth.uid()
    and coalesce((p.privacy_settings ->> 'discoverable')::boolean, true)
    and p.phone is not null
    and exists (
      select 1
      from unnest(coalesce(p_phones, '{}')) as req
      where right(regexp_replace(req, '\D', '', 'g'), 9) <> ''
        and right(regexp_replace(p.phone, '\D', '', 'g'), 9) =
            right(regexp_replace(req, '\D', '', 'g'), 9)
    )
  order by p.display_name;
$$;

revoke execute on function public.match_contacts_by_phone(text[]) from public, anon;
grant execute on function public.match_contacts_by_phone(text[]) to authenticated;

notify pgrst, 'reload schema';
