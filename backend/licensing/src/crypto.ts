/**
 * Spec 051 / Spec 031 — Ed25519 token signing using WebCrypto (Cloudflare Workers native).
 */

export function toBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

export function fromBase64(b64: string): Uint8Array {
  const binary = atob(b64.trim());
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

export async function signLicenseEntity(
  payload: Record<string, unknown>,
  pkcs8PrivateKeyBase64?: string
): Promise<{ payloadB64: string; signatureB64: string; token: string }> {
  const json = JSON.stringify(payload);
  const payloadBytes = new TextEncoder().encode(json);
  const payloadB64 = toBase64Url(payloadBytes);

  if (!pkcs8PrivateKeyBase64) {
    return {
      payloadB64,
      signatureB64: "unsigned-dev",
      token: `${payloadB64}.unsigned-dev`,
    };
  }

  const keyBytes = fromBase64(pkcs8PrivateKeyBase64);
  const privateKey = await crypto.subtle.importKey(
    "pkcs8",
    keyBytes.buffer as ArrayBuffer,
    { name: "Ed25519" },
    false,
    ["sign"]
  );
  const sigBuf = await crypto.subtle.sign("Ed25519", privateKey, payloadBytes);
  const signatureB64 = toBase64Url(new Uint8Array(sigBuf));
  return {
    payloadB64,
    signatureB64,
    token: `${payloadB64}.${signatureB64}`,
  };
}
