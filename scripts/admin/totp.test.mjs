// Authenticator codes. Run: npm run test:config
import { test } from "node:test";
import assert from "node:assert/strict";
import { encodeTotpSecret, parseTotpSecret, totpCode, verifyTotp } from "../../lib/admin/totp.ts";

const key = Buffer.from("12345678901234567890"); // RFC 6238 appendix B
const secret = encodeTotpSecret(key);

test("codes match the RFC 6238 test vectors", () => {
  assert.equal(secret, "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ");
  assert.deepEqual(parseTotpSecret(secret), key);
  for (const [seconds, code] of [[59, "287082"], [1111111109, "081804"], [1234567890, "005924"], [20000000000, "353130"]]) {
    assert.equal(totpCode(key, Math.floor(seconds / 30)), code);
  }
});

test("a code works within 30 s of its time, once", () => {
  const now = 1_800_000_015_000, step = Math.floor(now / 30_000);
  assert.equal(verifyTotp(secret, totpCode(key, step), { now }), step);
  assert.equal(verifyTotp(secret, totpCode(key, step - 1), { now }), step - 1);
  assert.equal(verifyTotp(secret, totpCode(key, step + 2), { now }), null);
  assert.equal(verifyTotp(secret, totpCode(key, step), { now, after: step }), null, "used code");
  for (const bad of ["", "12345", "abcdef", "1234567"]) assert.equal(verifyTotp(secret, bad, { now }), null);
});

test("a malformed or short secret is refused", () => {
  for (const bad of ["", "short", "0189".repeat(10), undefined]) assert.equal(parseTotpSecret(bad), null);
});
