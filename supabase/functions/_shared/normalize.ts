/** Light, deterministic normalization used for matching and retrieval.
 *  The original message is never replaced by this output. */
export function normalizeText(input: string): string {
  return input
    .normalize("NFC")
    .toLowerCase()
    // keep letters, combining marks (Sinhala/Tamil vowel signs), digits and spaces
    .replace(/[^\p{L}\p{M}\p{N}\s]/gu, " ")
    // collapse elongated Latin letters: "machaaaan" -> "machaan"
    .replace(/([a-z])\1{2,}/g, "$1$1")
    .replace(/\s+/g, " ")
    .trim();
}

export function tokenize(input: string): string[] {
  return normalizeText(input).split(" ").filter(Boolean);
}

export async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input));
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, "0")).join("");
}
