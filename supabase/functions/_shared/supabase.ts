import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

const url = () => Deno.env.get("SUPABASE_URL")!;

/** Service-role client. Bypasses RLS: use only after authorizing the caller. */
export function adminClient(): SupabaseClient {
  return createClient(url(), Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** Client acting as the calling user (RLS and auth.uid() apply). */
export function userClient(req: Request): SupabaseClient {
  return createClient(url(), Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
