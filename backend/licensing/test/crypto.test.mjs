import assert from "node:assert/strict";
import { generateKeyPairSync, verify } from "node:crypto";
import test from "node:test";

test("Ed25519 PKCS8 private key signs payload verifiable by raw 32-byte public key", async () => {
  const { privateKey, publicKey } = generateKeyPairSync("ed25519");
  const pkcs8Der = privateKey.export({ format: "der", type: "pkcs8" });
  const spkiDer = publicKey.export({ format: "der", type: "spki" });
  const rawPublic = spkiDer.subarray(spkiDer.length - 32);
  assert.equal(rawPublic.length, 32);

  // Import using WebCrypto exactly as src/crypto.ts does in Cloudflare Workers.
  const webPrivKey = await globalThis.crypto.subtle.importKey(
    "pkcs8",
    pkcs8Der,
    { name: "Ed25519" },
    false,
    ["sign"]
  );
  const payload = Buffer.from(JSON.stringify({ plan: "trial_7d", bound_host_id: "host123" }));
  const sigBuf = await globalThis.crypto.subtle.sign("Ed25519", webPrivKey, payload);
  const ok = verify(null, payload, publicKey, Buffer.from(sigBuf));
  assert.equal(ok, true);
});
