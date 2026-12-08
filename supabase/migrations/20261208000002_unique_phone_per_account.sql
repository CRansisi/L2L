-- Enforce strict 1 phone number = 1 account across public.profiles
-- and provide a pre-OTP availability check RPC that never leaks user emails.

CREATE UNIQUE INDEX IF NOT EXISTS profiles_phone_digits_unique_idx
  ON public.profiles (regexp_replace(phone, '\D', '', 'g'))
  WHERE phone IS NOT NULL AND trim(phone) <> '';

CREATE OR REPLACE FUNCTION public.check_phone_email_availability(
  p_phone text,
  p_email text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  v_email  text := lower(trim(coalesce(p_email, '')));
  v_owner_email text;
BEGIN
  IF v_digits = '' OR v_email = '' THEN
    RETURN 'ok';
  END IF;

  SELECT lower(trim(u.email))
    INTO v_owner_email
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  WHERE regexp_replace(coalesce(p.phone, ''), '\D', '', 'g') = v_digits
  LIMIT 1;

  IF v_owner_email IS NULL THEN
    RETURN 'ok';
  END IF;

  IF v_owner_email = v_email THEN
    RETURN 'ok';
  END IF;

  RETURN 'phone_taken';
END;
$$;

GRANT EXECUTE ON FUNCTION public.check_phone_email_availability(text, text)
  TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
