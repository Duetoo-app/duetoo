import assert from "node:assert/strict";

function toBase64Url(bytes) {
  return Buffer.from(bytes)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/g, "");
}

function fromBase64Url(b64u) {
  const padded = b64u.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (b64u.length % 4)) % 4);
  return new Uint8Array(Buffer.from(padded, "base64"));
}

async function deriveKey(seed) {
  const raw = new TextEncoder().encode(`duetoo-web-session-v1:${seed}`);
  const digest = await crypto.subtle.digest("SHA-256", raw);
  return crypto.subtle.importKey("raw", digest, { name: "HMAC", hash: "SHA-256" }, false, ["sign", "verify"]);
}

async function sign(payload, seed) {
  const payloadB64 = toBase64Url(new TextEncoder().encode(JSON.stringify(payload)));
  const key = await deriveKey(seed);
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(payloadB64));
  return `${payloadB64}.${toBase64Url(new Uint8Array(sig))}`;
}

async function verify(token, seed, nowMs) {
  const [payloadB64, sigB64] = token.split(".");
  const key = await deriveKey(seed);
  const ok = await crypto.subtle.verify("HMAC", key, fromBase64Url(sigB64), new TextEncoder().encode(payloadB64));
  if (!ok) return null;
  const parsed = JSON.parse(new TextDecoder().decode(fromBase64Url(payloadB64)));
  if (parsed.exp * 1000 <= nowMs) return null;
  return parsed;
}

const seed = "test-ed25519-pkcs8-seed";
const now = 1_800_000_000_000;
const token = await sign(
  { email: "founder@duetoo.app", auth_method: "google", iat: Math.floor(now / 1000), exp: Math.floor(now / 1000) + 3600 },
  seed
);

const verified = await verify(token, seed, now + 1000);
assert.equal(verified?.email, "founder@duetoo.app");
assert.equal(verified?.auth_method, "google");

// Tampered token must fail
const [p, s] = token.split(".");
const tampered = `${p}.${s.slice(0, -2)}AA`;
assert.equal(await verify(tampered, seed, now + 1000), null);

// Expired token must fail
assert.equal(await verify(token, seed, now + 3700 * 1000), null);

console.log("PASS: Web account HMAC-SHA256 session sign, verify, tamper & expiry checks passed.");
