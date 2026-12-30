#!/usr/bin/env node
/**
 * Spec 058 — Founder CLI to issue a buy-once license key and print the exact
 * Cloudflare D1 insert command.
 *
 * Usage:
 *   node scripts/issue-license.mjs buyer@example.com founder_pro
 */

import { randomBytes } from "node:crypto";

const [, , emailArg, planArg = "founder_pro"] = process.argv;
const VALID_PLANS = new Set(["founder_pro", "standard", "pro"]);

if (!emailArg || !emailArg.includes("@") || !VALID_PLANS.has(planArg)) {
  console.error("Usage: node scripts/issue-license.mjs <email> [founder_pro|standard|pro]");
  process.exit(2);
}

const email = emailArg.trim().toLowerCase().replace(/'/g, "''");
const hex = randomBytes(8).toString("hex").toUpperCase();
const licenseKey = `DUETOO-${hex.slice(0, 4)}-${hex.slice(4, 8)}-${hex.slice(8, 12)}`;
const licenseId = `lic_${randomBytes(8).toString("hex")}`;
const nowIso = new Date().toISOString();

const sql = `INSERT INTO licenses (license_id, license_key, customer_email, plan, status, issued_at, max_hosts) VALUES ('${licenseId}', '${licenseKey}', '${email}', '${planArg}', 'active', '${nowIso}', 2);`;

console.log("=== New Duetoo License ===");
console.log(`Email:       ${emailArg.trim()}`);
console.log(`Plan:        ${planArg}`);
console.log(`License Key: ${licenseKey}`);
console.log("");
console.log("Run this command to activate in Cloudflare D1:");
console.log(`npx wrangler d1 execute duetoo-licensing-db --remote --command "${sql}"`);
