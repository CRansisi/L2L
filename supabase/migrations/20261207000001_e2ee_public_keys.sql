-- Add per-user X25519 public key column for opt-in client-side E2EE.
-- Private keys stay strictly on each user's device; Supabase only stores public keys
-- and opaque e2ee:v1:... ciphertext for encrypted messages.

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS e2ee_public_key text;

COMMENT ON COLUMN public.profiles.e2ee_public_key IS
  'Base64-encoded 32-byte X25519 public key used for client-side E2EE message key wrapping.';

NOTIFY pgrst, 'reload schema';
