import { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { normalizeText } from "./normalize.ts";

export interface Expression {
  id: string;
  expression: string;
  intended_meaning: string;
  sinhala_equivalent: string | null;
  tamil_equivalent: string | null;
  english_meaning: string | null;
  tone: string | null;
  usage_context: string | null;
  verification_status: string;
  score: number;
}

/** RAG step: exact + trigram-fuzzy lookup over expression variants (pg_trgm). */
export async function retrieveExpressions(
  db: SupabaseClient,
  text: string,
  limit = 5,
): Promise<Expression[]> {
  const { data, error } = await db.rpc("match_expressions", {
    p_text: normalizeText(text),
    p_limit: limit,
  });
  if (error) return []; // knowledge base is optional; never block translation
  return (data ?? []) as Expression[];
}
