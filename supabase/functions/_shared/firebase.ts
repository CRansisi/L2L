import { SupabaseClient } from "npm:@supabase/supabase-js@2";

/** Minimal FCM HTTP v1 client. Needs FIREBASE_SERVICE_ACCOUNT (JSON) as a secret.
 *  Returns false (no-op) when Firebase is not configured. */

const b64url = (data: ArrayBuffer | string) => {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

async function accessToken(sa: { client_email: string; private_key: string; token_uri?: string }) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: sa.token_uri ?? "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`));
  const res = await fetch(sa.token_uri ?? "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${header}.${claims}.${b64url(sig)}`,
    }),
  });
  if (!res.ok) throw new Error("fcm_auth_failed");
  return (await res.json()).access_token as string;
}

export async function sendPush(
  db: SupabaseClient,
  tokens: string[],
  notification: { title: string; body: string },
  data: Record<string, string>,
): Promise<boolean> {
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!raw || tokens.length === 0) return false;
  const sa = JSON.parse(raw);
  const token = await accessToken(sa);
  for (const deviceToken of tokens) {
    const res = await fetch(
      `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`,
      {
        method: "POST",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
        body: JSON.stringify({ message: { token: deviceToken, notification, data } }),
        signal: AbortSignal.timeout(8000),
      },
    );
    if (res.status === 404 || res.status === 400) {
      const body = await res.text();
      if (body.includes("UNREGISTERED") || body.includes("INVALID_ARGUMENT")) {
        await db.from("device_tokens").update({ is_active: false }).eq("device_token", deviceToken);
      }
    }
  }
  return true;
}

/** Notifies active recipients of a new message, honouring mute and preview settings. */
export async function notifyRecipients(
  db: SupabaseClient,
  message: { id: string; conversation_id: string; sender_id: string; original_text: string },
) {
  const [{ data: sender }, { data: members }] = await Promise.all([
    db.from("profiles").select("display_name").eq("id", message.sender_id).maybeSingle(),
    db.from("conversation_members").select("user_id, notification_preferences")
      .eq("conversation_id", message.conversation_id).is("left_at", null)
      .neq("user_id", message.sender_id),
  ]);
  for (const m of members ?? []) {
    const prefs = (m.notification_preferences ?? {}) as { muted?: boolean; preview?: boolean };
    if (prefs.muted) continue;
    const { data: tokens } = await db.from("device_tokens").select("device_token")
      .eq("user_id", m.user_id).eq("is_active", true);
    // Private by default: show text only if this user enabled previews and message is not E2EE.
    const isEncrypted = message.original_text.startsWith("e2ee:v1:");
    const body = isEncrypted
      ? "Encrypted message"
      : (prefs.preview ? message.original_text.slice(0, 80) : "New message");
    await sendPush(
      db,
      (tokens ?? []).map((t) => t.device_token),
      { title: sender?.display_name || "Link To Lanka", body },
      { conversation_id: message.conversation_id, message_id: message.id },
    );
  }
}
