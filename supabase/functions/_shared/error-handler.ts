export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export class HttpError extends Error {
  constructor(public status: number, public code: string, message?: string) {
    super(message ?? code);
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/** Wraps a handler: CORS preflight, method check and uniform error output.
 *  Never logs message content, only error codes. */
export function handle(
  fn: (req: Request) => Promise<Response>,
): (req: Request) => Promise<Response> {
  return async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
    if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
    try {
      return await fn(req);
    } catch (e) {
      if (e instanceof HttpError) return json({ error: e.code, message: e.message }, e.status);
      console.error("unhandled_error", (e as Error)?.name, (e as Error)?.message);
      return json({ error: "internal_error" }, 500);
    }
  };
}

/** Maps Postgres exceptions raised by our RPCs to HTTP errors. */
export function rpcError(message: string): HttpError {
  const map: Record<string, number> = {
    not_authenticated: 401,
    not_a_member: 403,
    forbidden: 403,
    rate_limited: 429,
    invalid_message_length: 400,
    invalid_reply_target: 400,
  };
  const code = Object.keys(map).find((k) => message.includes(k));
  return new HttpError(code ? map[code] : 400, code ?? "rpc_failed");
}
