import { Detection } from "./language-detection.ts";

export interface ModelOutput {
  normalized_text: string;
  model_identifier: string;
  model_version: string;
}

/** Calls the optional specialized inference service (Cloud Run).
 *  Returns null on any failure so the pipeline falls back to Gemini-only. */
export async function callModelService(
  text: string,
  language: "si-Latn" | "ta-Latn",
): Promise<ModelOutput | null> {
  const base = Deno.env.get("MODEL_SERVICE_URL");
  if (!base) return null;
  try {
    const res = await fetch(`${base.replace(/\/$/, "")}/normalize`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${Deno.env.get("MODEL_SERVICE_TOKEN") ?? ""}`,
      },
      body: JSON.stringify({ text, language }),
      signal: AbortSignal.timeout(8000),
    });
    if (!res.ok) return null;
    const body = await res.json();
    if (typeof body?.normalized_text !== "string" || !body.normalized_text.trim()) return null;
    return {
      normalized_text: body.normalized_text,
      model_identifier: String(body.model_identifier ?? "unknown"),
      model_version: String(body.model_version ?? "unknown"),
    };
  } catch {
    return null;
  }
}

export type ProcessingRoute =
  | "passthrough"
  | "native-script"
  | "english"
  | "romanized-model"
  | "romanized-gemini-only"
  | "ambiguous-gemini";

export interface Routed {
  route: ProcessingRoute;
  model?: ModelOutput;
}

/** Chooses how a message is prepared before the Gemini contextual step. */
export async function routeMessage(text: string, d: Detection): Promise<Routed> {
  if (d.language === "si" || d.language === "ta") return { route: "native-script" };
  if (d.language === "en" && !d.codeMixed) return { route: "english" };
  if (d.language === "si-Latn" || d.language === "ta-Latn") {
    const model = await callModelService(text, d.language);
    return model ? { route: "romanized-model", model } : { route: "romanized-gemini-only" };
  }
  return { route: "ambiguous-gemini" };
}
