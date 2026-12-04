import { createClient } from "npm:@supabase/supabase-js@2";
import { handle, HttpError, json } from "../_shared/error-handler.ts";
import { sha256Hex } from "../_shared/normalize.ts";
import { adminClient } from "../_shared/supabase.ts";

const ALLOWED_LANGUAGES = new Set(["si", "ta", "en", "si-Latn", "ta-Latn"]);

/**
 * Temporary OTP-bypass login for development/demo while SMS OTP is deferred.
 * Creates (or signs into) a real Supabase Auth user keyed by phone number,
 * updates their profile, and returns a real Supabase session so all RLS
 * policies, Realtime channels, and Edge Functions work normally.
 *
 * Remove or disable this function before production launch once SMS OTP is wired.
 */
Deno.serve(handle(async (req) => {
  const body = await req.json().catch(() => null);
  const rawPhone = typeof body?.phone === "string" ? body.phone.trim() : "";
  const name = typeof body?.name === "string" ? body.name.trim() : "";
  const lang = typeof body?.preferred_language === "string"
    ? body.preferred_language.trim()
    : "en";

  const digits = rawPhone.replace(/\D/g, "");
  if (digits.length < 9 || digits.length > 15) {
    throw new HttpError(400, "invalid_phone");
  }
  if (name.length < 1 || name.length > 80) {
    throw new HttpError(400, "invalid_name");
  }
  const preferredLanguage = ALLOWED_LANGUAGES.has(lang) ? lang : "en";
  const normalizedPhone = rawPhone.startsWith("+") ? rawPhone : `+${digits}`;

  const email = `u${digits}@l2l.app`;
  const secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const password = await sha256Hex(`l2l-dev-login:${digits}:${secret}`);

  const admin = adminClient();

  // Create user if new (confirmed immediately, no SMS/email needed).
  const { error: createErr } = await admin.auth.admin.createUser({
    email,
    phone: normalizedPhone,
    password,
    email_confirm: true,
    phone_confirm: true,
    user_metadata: {
      display_name: name,
      preferred_language: preferredLanguage,
    },
  });
  if (createErr && !/already|exists|registered/i.test(createErr.message)) {
    throw new HttpError(400, "create_user_failed", createErr.message);
  }

  // Sign in using a fresh anon client to mint a standard user JWT + refresh token.
  const anon = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
  const { data: signInData, error: signInErr } = await anon.auth.signInWithPassword({
    email,
    password,
  });
  if (signInErr || !signInData.session || !signInData.user) {
    throw new HttpError(401, "sign_in_failed", signInErr?.message ?? "No session");
  }

  // Ensure profile reflects the latest name, phone, and preferred language.
  await admin.from("profiles").upsert({
    id: signInData.user.id,
    display_name: name,
    phone: normalizedPhone,
    preferred_language: preferredLanguage,
  });

  return json({
    access_token: signInData.session.access_token,
    refresh_token: signInData.session.refresh_token,
    user_id: signInData.user.id,
  });
}));
