/**
 * Spec 059 — Stateless HMAC-SHA256 signed Web Account Session tokens (WebCrypto).
 */

import { toBase64Url } from "./crypto";

export interface SessionPayload {
  email: string;
  name?: string;
  picture?: string;
  auth_method: "google" | "email";
  iat: number;
  exp: number;
}

const SESSION_TTL_SECONDS = 7 * 24 * 60 * 60; // 7 days

function fromBase64Url(b64u: string): Uint8Array {
  const padded = b64u.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (b64u.length % 4)) % 4);
  const binary = atob(padded);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

async function deriveHmacKey(secretSeed?: string): Promise<CryptoKey> {
  const raw = new TextEncoder().encode(`duetoo-web-session-v1:${secretSeed || "dev-local-fallback"}`);
  const digest = await crypto.subtle.digest("SHA-256", raw);
  return crypto.subtle.importKey(
    "raw",
    digest,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  );
}

export async function signSessionToken(
  input: Omit<SessionPayload, "iat" | "exp">,
  secretSeed?: string,
  nowMs: number = Date.now(),
  ttlSeconds: number = SESSION_TTL_SECONDS
): Promise<string> {
  const iat = Math.floor(nowMs / 1000);
  const payload: SessionPayload = {
    email: input.email.trim().toLowerCase(),
    ...(input.name ? { name: input.name } : {}),
    ...(input.picture ? { picture: input.picture } : {}),
    auth_method: input.auth_method,
    iat,
    exp: iat + ttlSeconds,
  };
  const payloadBytes = new TextEncoder().encode(JSON.stringify(payload));
  const payloadB64 = toBase64Url(payloadBytes);
  const key = await deriveHmacKey(secretSeed);
  const sigBuf = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(payloadB64));
  const sigB64 = toBase64Url(new Uint8Array(sigBuf));
  return `${payloadB64}.${sigB64}`;
}

export async function verifySessionToken(
  token: string,
  secretSeed?: string,
  nowMs: number = Date.now()
): Promise<SessionPayload | null> {
  const parts = token.trim().split(".");
  if (parts.length !== 2) return null;
  const [payloadB64, sigB64] = parts;
  if (!payloadB64 || !sigB64) return null;

  try {
    const key = await deriveHmacKey(secretSeed);
    const sigBytes = fromBase64Url(sigB64);
    const ok = await crypto.subtle.verify(
      "HMAC",
      key,
      sigBytes.buffer as ArrayBuffer,
      new TextEncoder().encode(payloadB64)
    );
    if (!ok) return null;

    const json = new TextDecoder().decode(fromBase64Url(payloadB64));
    const parsed = JSON.parse(json) as Partial<SessionPayload>;
    if (
      typeof parsed.email !== "string" ||
      typeof parsed.iat !== "number" ||
      typeof parsed.exp !== "number" ||
      (parsed.auth_method !== "google" && parsed.auth_method !== "email")
    ) {
      return null;
    }
    if (parsed.exp * 1000 <= nowMs) {
      return null;
    }
    return {
      email: parsed.email,
      ...(typeof parsed.name === "string" ? { name: parsed.name } : {}),
      ...(typeof parsed.picture === "string" ? { picture: parsed.picture } : {}),
      auth_method: parsed.auth_method,
      iat: parsed.iat,
      exp: parsed.exp,
    };
  } catch {
    return null;
  }
}
