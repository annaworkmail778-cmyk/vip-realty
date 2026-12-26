import { createHmac, timingSafeEqual } from "node:crypto";

/* ----------------------------------------------------------------------------
   Second sign-in step: a 6-digit code from an authenticator app (TOTP, RFC 6238,
   SHA-1, 30 s — what Google Authenticator and 1Password use). No dependencies.

   The shared key is ADMIN_TOTP_SECRET (base32), created by
   `npm run admin:totp-setup`. Imported only by server modules and that script.
---------------------------------------------------------------------------- */

const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
const STEP_SECONDS = 30;
/** Steps accepted either side of now, for a phone whose clock is slightly off. */
const DRIFT = 1;

/** The key bytes, or null when the value is not base32 or is shorter than 160 bits. */
export function parseTotpSecret(value: string | undefined | null): Buffer | null {
  const text = (value ?? "").replace(/[\s-]/g, "").replace(/=+$/, "").toUpperCase();
  if (text.length < 32 || !/^[A-Z2-7]+$/.test(text)) return null;
  const out: number[] = [];
  let bits = 0, acc = 0;
  for (const c of text) {
    acc = ((acc << 5) | ALPHABET.indexOf(c)) & 0xfff;
    bits += 5;
    if (bits >= 8) { bits -= 8; out.push((acc >> bits) & 0xff); }
  }
  return Buffer.from(out);
}

export function encodeTotpSecret(key: Buffer): string {
  let bits = 0, acc = 0, out = "";
  for (const b of key) {
    acc = ((acc << 8) | b) & 0xffff;
    bits += 8;
    while (bits >= 5) { bits -= 5; out += ALPHABET[(acc >> bits) & 31]; }
  }
  return bits ? out + ALPHABET[(acc << (5 - bits)) & 31] : out;
}

export function totpCode(key: Buffer, step: number): string {
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(step));
  const mac = createHmac("sha1", key).update(counter).digest();
  const at = mac[mac.length - 1] & 15;
  return String((mac.readUInt32BE(at) & 0x7fffffff) % 1_000_000).padStart(6, "0");
}

/** The time step a code belongs to, or null when it is wrong, expired or not newer than `after` (already used). */
export function verifyTotp(secret: string, code: string, { now = Date.now(), after = -1 } = {}): number | null {
  const key = parseTotpSecret(secret);
  const candidate = code.replace(/\s/g, "");
  if (!key || !/^\d{6}$/.test(candidate)) return null;
  const current = Math.floor(now / 1000 / STEP_SECONDS);
  let match: number | null = null;
  for (let step = current - DRIFT; step <= current + DRIFT; step++) {
    if (timingSafeEqual(Buffer.from(totpCode(key, step)), Buffer.from(candidate)) && step > after) match = step;
  }
  return match;
}
