import { SupabaseClient } from "npm:@supabase/supabase-js@2";

export interface ContextMessage {
  id: string;
  speaker: string;
  text: string;
  is_reply_target: boolean;
}

const clip = (s: string, n = 500) => (s.length > n ? s.slice(0, n) + "…" : s);

/** Retrieves context for translating `message`:
 *  - the replied-to message (if any), then
 *  - the previous N original messages of the SAME conversation,
 *  in chronological order. Never reads other conversations or later messages. */
export async function retrieveContext(
  db: SupabaseClient,
  message: { id: string; conversation_id: string; conversation_sequence: number; reply_to_message_id: string | null },
  windowSize = Number(Deno.env.get("CONTEXT_WINDOW") ?? 5),
): Promise<ContextMessage[]> {
  const cols = "id, original_text, conversation_sequence, sender:profiles(display_name)";
  const byId = new Map<string, { seq: number; item: ContextMessage }>();

  const toItem = (r: any, isReply: boolean) => ({
    seq: r.conversation_sequence as number,
    item: {
      id: r.id as string,
      speaker: (r.sender?.display_name as string) || "Unknown",
      text: clip(r.original_text as string),
      is_reply_target: isReply,
    },
  });

  if (message.reply_to_message_id) {
    const { data } = await db.from("messages").select(cols)
      .eq("id", message.reply_to_message_id)
      .eq("conversation_id", message.conversation_id)
      .lt("conversation_sequence", message.conversation_sequence)
      .is("deleted_at", null).maybeSingle();
    if (data) byId.set(data.id, toItem(data, true));
  }

  const { data: prev } = await db.from("messages").select(cols)
    .eq("conversation_id", message.conversation_id)
    .lt("conversation_sequence", message.conversation_sequence)
    .is("deleted_at", null)
    .order("conversation_sequence", { ascending: false })
    .limit(windowSize);
  for (const r of prev ?? []) if (!byId.has(r.id)) byId.set(r.id, toItem(r, false));

  return [...byId.values()].sort((a, b) => a.seq - b.seq).map((v) => v.item);
}
