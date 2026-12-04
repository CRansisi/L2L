import { HttpError } from "./error-handler.ts";
import { adminClient } from "./supabase.ts";

function bearer(req: Request): string {
  const header = req.headers.get("Authorization") ?? "";
  const token = header.replace(/^Bearer\s+/i, "").trim();
  if (!token) throw new HttpError(401, "missing_token");
  return token;
}

/** Verifies the caller's JWT with Supabase Auth and returns their user id. */
export async function requireUser(req: Request): Promise<string> {
  const { data, error } = await adminClient().auth.getUser(bearer(req));
  if (error || !data.user) throw new HttpError(401, "invalid_token");
  return data.user.id;
}

/** True when the request carries the service-role key (cron / internal calls). */
export function isServiceRequest(req: Request): boolean {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const header = req.headers.get("Authorization") ?? "";
  return !!key && header.replace(/^Bearer\s+/i, "").trim() === key;
}
