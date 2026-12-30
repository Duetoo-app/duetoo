#!/usr/bin/env node
/**
 * Spec 053 — Zero-dependency Ed25519 keypair generator for Duetoo Licensing.
 *
 * Outputs:
 * 1) ED25519_PRIVATE_KEY_PKCS8_B64  -> paste into `npx wrangler secret put ED25519_PRIVATE_KEY_PKCS8_B64`
 * 2) DuetooLicensePublicKeyB64      -> raw 32-byte public key for `macos/Info.plist`
 */

import { generateKeyPairSync } from "node:crypto";

const { privateKey, publicKey } = generateKeyPairSync("ed25519");

const pkcs8Der = privateKey.export({ format: "der", type: "pkcs8" });
const spkiDer = publicKey.export({ format: "der", type: "spki" });
// Ed25519 SPKI DER is a fixed 12-byte ASN.1 header followed by the 32-byte raw public key.
const rawPublicKey = spkiDer.subarray(spkiDer.length - 32);

console.log("=== 1. Cloudflare Worker Secret (KEEP PRIVATE — NEVER COMMIT) ===");
console.log(`ED25519_PRIVATE_KEY_PKCS8_B64=${pkcs8Der.toString("base64")}`);
console.log("");
console.log("=== 2. macOS Info.plist Public Key (SAFE TO EMBED) ===");
console.log(`DuetooLicensePublicKeyB64=${rawPublicKey.toString("base64")}`);
