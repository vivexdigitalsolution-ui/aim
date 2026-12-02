// Billplz X Signature: HMAC-SHA256 (hex) over "key+value" strings of every field except x_signature, sorted A to Z ignoring case, joined with "|".
// Pure code (no network, no database), so it can be tested on its own.

export function signatureSource(params: Record<string, string>): string {
  return Object.keys(params)
    .filter((k) => k !== 'x_signature')
    .map((k) => k + (params[k] ?? ''))
    .sort((a, b) => {
      const x = a.toLowerCase(), y = b.toLowerCase()
      return x < y ? -1 : x > y ? 1 : 0
    })
    .join('|')
}

export async function hmacHex(key: string, text: string): Promise<string> {
  const enc = new TextEncoder()
  const k = await crypto.subtle.importKey('raw', enc.encode(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', k, enc.encode(text)))
  return [...sig].map((b) => b.toString(16).padStart(2, '0')).join('')
}

/** Compares without stopping at the first different letter. */
export function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false
  let d = 0
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return d === 0
}

/** True only when the message carries a signature and it matches. A missing key or a missing signature is always false. */
export async function verifySignature(params: Record<string, string>, key: string | undefined): Promise<boolean> {
  const given = (params['x_signature'] || '').toLowerCase()
  if (!key || !given) return false
  return sameText(given, await hmacHex(key, signatureSource(params)))
}
