/**
 * Spec 051 — Duetoo Cloudflare Worker for 7-Day Free Trial, 14-Day Closed Beta,
 * and Buy-Once Perpetual License activation (D1 + Ed25519).
 */

import { signLicenseEntity } from "./crypto";
import { signSessionToken, verifySessionToken, type SessionPayload } from "./session";

export interface Env {
  DB: D1Database;
  ED25519_PRIVATE_KEY_PKCS8_B64?: string;
  TRIAL_DAYS?: string;
  BETA_DAYS?: string;
}

type PlanId = "beta_14d" | "trial_7d" | "standard" | "pro" | "founder_pro";

interface FeatureFlags {
  extend_mirror: boolean;
  file_drop: boolean;
  clipboard: boolean;
  reverse_cast_control: boolean;
  shared_km: boolean;
  webcam_mic: boolean;
  multi_tablet: boolean;
}

function featuresForPlan(plan: PlanId): FeatureFlags {
  if (plan === "standard") {
    return {
      extend_mirror: true,
      file_drop: true,
      clipboard: true,
      reverse_cast_control: false,
      shared_km: false,
      webcam_mic: false,
      multi_tablet: false,
    };
  }
  return {
    extend_mirror: true,
    file_drop: true,
    clipboard: true,
    reverse_cast_control: true,
    shared_km: true,
    webcam_mic: true,
    multi_tablet: true,
  };
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type, Authorization",
    },
  });
}

function isValidEmail(raw: unknown): raw is string {
  return typeof raw === "string" && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(raw.trim());
}

function isValidHostId(raw: unknown): raw is string {
  return typeof raw === "string" && raw.trim().length >= 16 && raw.trim().length <= 128;
}

function addDaysIso(from: Date, days: number): string {
  return new Date(from.getTime() + days * 24 * 60 * 60 * 1000).toISOString();
}

async function buildSignedResponse(
  env: Env,
  row: {
    license_id: string;
    customer_email: string;
    plan: PlanId;
    status: string;
    issued_at: string;
    expires_at: string | null;
    updates_until: string | null;
    max_hosts: number;
  },
  hostId: string
): Promise<Response> {
  const entity = {
    schema_version: 1,
    license_id: row.license_id,
    customer_email: row.customer_email,
    plan: row.plan,
    status: row.status,
    issued_at: row.issued_at,
    expires_at: row.expires_at,
    updates_until: row.updates_until,
    max_hosts: row.max_hosts,
    bound_host_id: hostId,
    features: featuresForPlan(row.plan),
  };
  const signed = await signLicenseEntity(entity, env.ED25519_PRIVATE_KEY_PKCS8_B64);
  return jsonResponse({ entity, token: signed.token });
}

async function handleTrialStart(req: Request, env: Env): Promise<Response> {
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (!body || !isValidEmail(body.email) || !isValidHostId(body.host_id)) {
    return jsonResponse({ error: "valid email and host_id required" }, 400);
  }
  const email = body.email.trim().toLowerCase();
  const hostId = body.host_id.trim();
  const label = typeof body.label === "string" && body.label.trim() ? body.label.trim() : "Mac";

  // Return existing trial if this host or email already claimed one (anti-reset).
  const existingClaim = await env.DB.prepare(
    `SELECT l.* FROM trial_claims t
     JOIN licenses l ON l.license_id = t.license_id
     WHERE t.host_id = ?1 OR t.email = ?2
     LIMIT 1`
  )
    .bind(hostId, email)
    .first<{
      license_id: string;
      customer_email: string;
      plan: PlanId;
      status: string;
      issued_at: string;
      expires_at: string | null;
      updates_until: string | null;
      max_hosts: number;
    }>();

  if (existingClaim) {
    if (!hostId.startsWith("web_")) {
      const nowIso = new Date().toISOString();
      await env.DB.prepare(
        `INSERT INTO host_bindings (host_id, license_id, platform, label, activated_at, last_seen_at)
         VALUES (?1, ?2, 'macos', ?3, ?4, ?4)
         ON CONFLICT(host_id, license_id) DO UPDATE SET last_seen_at = excluded.last_seen_at, label = excluded.label`
      )
        .bind(hostId, existingClaim.license_id, label, nowIso)
        .run();
    }
    return buildSignedResponse(env, existingClaim, hostId);
  }

  const now = new Date();
  const trialDays = Number(env.TRIAL_DAYS ?? "7") || 7;
  const licenseId = `trl_${crypto.randomUUID().replace(/-/g, "").slice(0, 16)}`;
  const issuedAt = now.toISOString();
  const expiresAt = addDaysIso(now, trialDays);

  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO licenses (license_id, customer_email, plan, status, issued_at, expires_at, max_hosts)
       VALUES (?1, ?2, 'trial_7d', 'active', ?3, ?4, 1)`
    ).bind(licenseId, email, issuedAt, expiresAt),
    env.DB.prepare(
      `INSERT INTO host_bindings (host_id, license_id, platform, label, activated_at, last_seen_at)
       VALUES (?1, ?2, 'macos', ?3, ?4, ?4)`
    ).bind(hostId, licenseId, label, issuedAt),
    env.DB.prepare(
      `INSERT INTO trial_claims (host_id, email, license_id, claimed_at)
       VALUES (?1, ?2, ?3, ?4)`
    ).bind(hostId, email, licenseId, issuedAt),
  ]);

  return buildSignedResponse(
    env,
    {
      license_id: licenseId,
      customer_email: email,
      plan: "trial_7d",
      status: "active",
      issued_at: issuedAt,
      expires_at: expiresAt,
      updates_until: null,
      max_hosts: 1,
    },
    hostId
  );
}

async function handleBetaActivate(req: Request, env: Env): Promise<Response> {
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (
    !body ||
    !isValidEmail(body.email) ||
    !isValidHostId(body.host_id) ||
    typeof body.invite_code !== "string" ||
    !body.invite_code.trim()
  ) {
    return jsonResponse({ error: "valid email, invite_code, and host_id required" }, 400);
  }
  const email = body.email.trim().toLowerCase();
  const hostId = body.host_id.trim();
  const code = body.invite_code.trim().toUpperCase();

  const invite = await env.DB.prepare(
    `SELECT * FROM beta_invites WHERE invite_code = ?1 LIMIT 1`
  )
    .bind(code)
    .first<{ invite_code: string; assigned_email: string | null; max_uses: number; uses_count: number }>();

  if (!invite || invite.uses_count >= invite.max_uses) {
    return jsonResponse({ error: "invalid or exhausted invite_code" }, 403);
  }
  if (invite.assigned_email && invite.assigned_email.toLowerCase() !== email) {
    return jsonResponse({ error: "invite_code assigned to a different email" }, 403);
  }

  const now = new Date();
  const betaDays = Number(env.BETA_DAYS ?? "14") || 14;
  const licenseId = `beta_${crypto.randomUUID().replace(/-/g, "").slice(0, 16)}`;
  const issuedAt = now.toISOString();
  const expiresAt = addDaysIso(now, betaDays);

  await env.DB.batch([
    env.DB.prepare(`UPDATE beta_invites SET uses_count = uses_count + 1 WHERE invite_code = ?1`).bind(code),
    env.DB.prepare(
      `INSERT INTO licenses (license_id, customer_email, plan, status, issued_at, expires_at, max_hosts)
       VALUES (?1, ?2, 'beta_14d', 'active', ?3, ?4, 2)`
    ).bind(licenseId, email, issuedAt, expiresAt),
    env.DB.prepare(
      `INSERT INTO host_bindings (host_id, license_id, platform, label, activated_at, last_seen_at)
       VALUES (?1, ?2, 'macos', 'Mac', ?3, ?3)`
    ).bind(hostId, licenseId, issuedAt),
  ]);

  return buildSignedResponse(
    env,
    {
      license_id: licenseId,
      customer_email: email,
      plan: "beta_14d",
      status: "active",
      issued_at: issuedAt,
      expires_at: expiresAt,
      updates_until: null,
      max_hosts: 2,
    },
    hostId
  );
}

async function handleLicenseActivate(req: Request, env: Env): Promise<Response> {
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (!body || typeof body.license_key !== "string" || !isValidHostId(body.host_id)) {
    return jsonResponse({ error: "license_key and host_id required" }, 400);
  }
  const key = body.license_key.trim().toUpperCase();
  const hostId = body.host_id.trim();
  const label = typeof body.label === "string" && body.label.trim() ? body.label.trim() : "Mac";

  const license = await env.DB.prepare(
    `SELECT * FROM licenses WHERE license_key = ?1 AND status = 'active' LIMIT 1`
  )
    .bind(key)
    .first<{
      license_id: string;
      customer_email: string;
      plan: PlanId;
      status: string;
      issued_at: string;
      expires_at: string | null;
      updates_until: string | null;
      max_hosts: number;
    }>();

  if (!license) {
    return jsonResponse({ error: "license not found or inactive" }, 404);
  }

  const bindings = await env.DB.prepare(
    `SELECT host_id FROM host_bindings WHERE license_id = ?1`
  )
    .bind(license.license_id)
    .all<{ host_id: string }>();

  const alreadyBound = bindings.results.some((b) => b.host_id === hostId);
  if (!alreadyBound && bindings.results.length >= license.max_hosts) {
    return jsonResponse({ error: "max_hosts limit reached; deactivate another Mac first" }, 409);
  }

  const nowIso = new Date().toISOString();
  if (alreadyBound) {
    await env.DB.prepare(
      `UPDATE host_bindings SET last_seen_at = ?1 WHERE host_id = ?2 AND license_id = ?3`
    )
      .bind(nowIso, hostId, license.license_id)
      .run();
  } else {
    await env.DB.prepare(
      `INSERT INTO host_bindings (host_id, license_id, platform, label, activated_at, last_seen_at)
       VALUES (?1, ?2, 'macos', ?3, ?4, ?4)`
    )
      .bind(hostId, license.license_id, label, nowIso)
      .run();
  }

  return buildSignedResponse(env, license, hostId);
}

async function handleLicenseDeactivate(req: Request, env: Env): Promise<Response> {
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (!body || typeof body.license_id !== "string" || !isValidHostId(body.host_id)) {
    return jsonResponse({ error: "license_id and host_id required" }, 400);
  }
  await env.DB.prepare(
    `DELETE FROM host_bindings WHERE license_id = ?1 AND host_id = ?2`
  )
    .bind(body.license_id.trim(), body.host_id.trim())
    .run();
  return jsonResponse({ ok: true });
}

function compareSemver(a: string, b: string): number {
  const pa = a.split(".").map((n) => parseInt(n, 10) || 0);
  const pb = b.split(".").map((n) => parseInt(n, 10) || 0);
  for (let i = 0; i < Math.max(pa.length, pb.length, 3); i += 1) {
    const va = pa[i] ?? 0;
    const vb = pb[i] ?? 0;
    if (va !== vb) return va < vb ? -1 : 1;
  }
  return 0;
}

async function handleAppVersion(url: URL, env: Env): Promise<Response> {
  const platform = (url.searchParams.get("platform") || "macos").trim().toLowerCase();
  const current = (url.searchParams.get("current_version") || "1.0.0").trim();
  const row = await env.DB.prepare(
    `SELECT platform, latest_version, min_supported_version, download_url, release_notes_en, release_notes_ar
     FROM app_releases WHERE platform = ?1 LIMIT 1`
  )
    .bind(platform)
    .first<{
      platform: string;
      latest_version: string;
      min_supported_version: string;
      download_url: string;
      release_notes_en: string;
      release_notes_ar: string;
    }>();

  if (!row) {
    return jsonResponse({ error: "platform release metadata not found" }, 404);
  }
  const updateRequired = compareSemver(current, row.min_supported_version) < 0;
  const updateAvailable = compareSemver(current, row.latest_version) < 0;
  return jsonResponse({
    ...row,
    update_required: updateRequired,
    update_available: updateAvailable,
  });
}

async function handleCrashReport(req: Request, env: Env): Promise<Response> {
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (
    !body ||
    !isValidHostId(body.host_id) ||
    typeof body.platform !== "string" ||
    typeof body.app_version !== "string" ||
    typeof body.reason !== "string"
  ) {
    return jsonResponse({ error: "host_id, platform, app_version, and reason required" }, 400);
  }
  const osVersion = typeof body.os_version === "string" ? body.os_version.slice(0, 64) : "unknown";
  const detail = typeof body.detail === "string" ? body.detail.slice(0, 2000) : "";
  await env.DB.prepare(
    `INSERT INTO crash_reports (host_id, platform, app_version, os_version, reason, detail)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6)`
  )
    .bind(
      body.host_id.trim(),
      body.platform.trim().slice(0, 16),
      body.app_version.trim().slice(0, 32),
      osVersion,
      body.reason.trim().slice(0, 200),
      detail
    )
    .run();
  return jsonResponse({ ok: true }, 201);
}

interface AccountLicenseRow {
  license_id: string;
  license_key: string | null;
  customer_email: string;
  plan: PlanId;
  status: string;
  issued_at: string;
  expires_at: string | null;
  updates_until: string | null;
  max_hosts: number;
}

interface AccountDeviceRow {
  host_id: string;
  license_id: string;
  platform: string;
  label: string;
  activated_at: string;
  last_seen_at: string;
}

async function verifyGoogleIdToken(
  idToken: string
): Promise<{ email: string; name?: string; picture?: string } | null> {
  try {
    const res = await fetch(
      `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`
    );
    if (!res.ok) return null;
    const data = (await res.json()) as {
      email?: string;
      email_verified?: string | boolean;
      name?: string;
      picture?: string;
    };
    const verified = data.email_verified === true || data.email_verified === "true";
    if (!verified || !isValidEmail(data.email)) return null;
    return {
      email: data.email.trim().toLowerCase(),
      ...(typeof data.name === "string" && data.name.trim() ? { name: data.name.trim() } : {}),
      ...(typeof data.picture === "string" && data.picture.trim() ? { picture: data.picture.trim() } : {}),
    };
  } catch {
    return null;
  }
}

async function loadAccountData(env: Env, email: string): Promise<{
  licenses: AccountLicenseRow[];
  devices: AccountDeviceRow[];
}> {
  const [licensesRes, devicesRes] = await Promise.all([
    env.DB.prepare(
      `SELECT license_id, license_key, customer_email, plan, status, issued_at, expires_at, updates_until, max_hosts
       FROM licenses
       WHERE lower(customer_email) = ?1
       ORDER BY
         CASE plan
           WHEN 'founder_pro' THEN 1
           WHEN 'pro' THEN 2
           WHEN 'standard' THEN 3
           WHEN 'beta_14d' THEN 4
           ELSE 5
         END ASC,
         issued_at DESC`
    )
      .bind(email)
      .all<AccountLicenseRow>(),
    env.DB.prepare(
      `SELECT hb.host_id, hb.license_id, hb.platform, hb.label, hb.activated_at, hb.last_seen_at
       FROM host_bindings hb
       JOIN licenses l ON l.license_id = hb.license_id
       WHERE lower(l.customer_email) = ?1
       ORDER BY hb.last_seen_at DESC`
    )
      .bind(email)
      .all<AccountDeviceRow>(),
  ]);

  return {
    licenses: licensesRes.results ?? [],
    devices: devicesRes.results ?? [],
  };
}

async function authenticateAccountRequest(
  req: Request,
  env: Env
): Promise<SessionPayload | null> {
  const auth = req.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return null;
  const token = auth.slice("Bearer ".length).trim();
  if (!token) return null;
  return verifySessionToken(token, env.ED25519_PRIVATE_KEY_PKCS8_B64);
}

async function handleAccountSession(req: Request, env: Env): Promise<Response> {
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (!body) {
    return jsonResponse({ error: "google_credential or email required" }, 400);
  }

  let email = "";
  let name: string | undefined;
  let picture: string | undefined;
  let authMethod: "google" | "email" = "email";

  if (typeof body.google_credential === "string" && body.google_credential.trim()) {
    const googleUser = await verifyGoogleIdToken(body.google_credential.trim());
    if (!googleUser) {
      return jsonResponse({ error: "invalid Google credential" }, 401);
    }
    email = googleUser.email;
    name = googleUser.name;
    picture = googleUser.picture;
    authMethod = "google";
  } else if (isValidEmail(body.email)) {
    email = body.email.trim().toLowerCase();
    authMethod = "email";
  } else {
    return jsonResponse({ error: "valid google_credential or email required" }, 400);
  }

  // Ensure the user has at least a 7-day trial record so their portal immediately reflects an active trial.
  let account = await loadAccountData(env, email);
  if (account.licenses.length === 0) {
    const now = new Date();
    const trialDays = Number(env.TRIAL_DAYS ?? "7") || 7;
    const licenseId = `trl_${crypto.randomUUID().replace(/-/g, "").slice(0, 16)}`;
    const issuedAt = now.toISOString();
    const expiresAt = addDaysIso(now, trialDays);
    const webClaimId = `web_${crypto.randomUUID().replace(/-/g, "")}`;

    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO licenses (license_id, customer_email, plan, status, issued_at, expires_at, max_hosts)
         VALUES (?1, ?2, 'trial_7d', 'active', ?3, ?4, 1)`
      ).bind(licenseId, email, issuedAt, expiresAt),
      env.DB.prepare(
        `INSERT OR IGNORE INTO trial_claims (host_id, email, license_id, claimed_at)
         VALUES (?1, ?2, ?3, ?4)`
      ).bind(webClaimId, email, licenseId, issuedAt),
    ]);
    account = await loadAccountData(env, email);
  }

  const sessionToken = await signSessionToken(
    { email, name, picture, auth_method: authMethod },
    env.ED25519_PRIVATE_KEY_PKCS8_B64
  );

  return jsonResponse({
    session_token: sessionToken,
    user: { email, name: name ?? null, picture: picture ?? null, auth_method: authMethod },
    licenses: account.licenses,
    devices: account.devices,
  });
}

async function handleAccountMe(req: Request, env: Env): Promise<Response> {
  const session = await authenticateAccountRequest(req, env);
  if (!session) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }
  const account = await loadAccountData(env, session.email);
  return jsonResponse({
    user: {
      email: session.email,
      name: session.name ?? null,
      picture: session.picture ?? null,
      auth_method: session.auth_method,
    },
    licenses: account.licenses,
    devices: account.devices,
  });
}

async function handleAccountDeviceDeactivate(req: Request, env: Env): Promise<Response> {
  const session = await authenticateAccountRequest(req, env);
  if (!session) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (!body || typeof body.license_id !== "string" || !isValidHostId(body.host_id)) {
    return jsonResponse({ error: "license_id and host_id required" }, 400);
  }

  const owned = await env.DB.prepare(
    `SELECT license_id FROM licenses WHERE license_id = ?1 AND lower(customer_email) = ?2 LIMIT 1`
  )
    .bind(body.license_id.trim(), session.email)
    .first<{ license_id: string }>();

  if (!owned) {
    return jsonResponse({ error: "license not owned by this account" }, 403);
  }

  await env.DB.prepare(
    `DELETE FROM host_bindings WHERE license_id = ?1 AND host_id = ?2`
  )
    .bind(owned.license_id, body.host_id.trim())
    .run();

  const account = await loadAccountData(env, session.email);
  return jsonResponse({ ok: true, licenses: account.licenses, devices: account.devices });
}

async function handleAccountRedeem(req: Request, env: Env): Promise<Response> {
  const session = await authenticateAccountRequest(req, env);
  if (!session) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }
  const body = (await req.json().catch(() => null)) as Record<string, unknown> | null;
  if (!body || typeof body.license_key !== "string" || !body.license_key.trim()) {
    return jsonResponse({ error: "license_key required" }, 400);
  }
  const key = body.license_key.trim().toUpperCase();
  const license = await env.DB.prepare(
    `SELECT license_id, customer_email, status FROM licenses WHERE license_key = ?1 LIMIT 1`
  )
    .bind(key)
    .first<{ license_id: string; customer_email: string; status: string }>();

  if (!license || license.status !== "active") {
    return jsonResponse({ error: "license key not found or inactive" }, 404);
  }
  if (license.customer_email.toLowerCase() !== session.email) {
    return jsonResponse({ error: "license key belongs to a different email address" }, 403);
  }

  const account = await loadAccountData(env, session.email);
  return jsonResponse({ ok: true, licenses: account.licenses, devices: account.devices });
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === "OPTIONS") {
      return jsonResponse({ ok: true });
    }
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/v1/health") {
      return jsonResponse({ ok: true, service: "duetoo-licensing" });
    }
    if (request.method === "GET" && url.pathname === "/v1/app/version") {
      return handleAppVersion(url, env);
    }
    if (request.method === "GET" && url.pathname === "/v1/account/me") {
      return handleAccountMe(request, env);
    }
    if (request.method === "POST") {
      switch (url.pathname) {
        case "/v1/trial/start":
          return handleTrialStart(request, env);
        case "/v1/beta/activate":
          return handleBetaActivate(request, env);
        case "/v1/license/activate":
          return handleLicenseActivate(request, env);
        case "/v1/license/deactivate":
          return handleLicenseDeactivate(request, env);
        case "/v1/crash/report":
          return handleCrashReport(request, env);
        case "/v1/account/session":
          return handleAccountSession(request, env);
        case "/v1/account/devices/deactivate":
          return handleAccountDeviceDeactivate(request, env);
        case "/v1/account/redeem":
          return handleAccountRedeem(request, env);
        default:
          break;
      }
    }
    return jsonResponse({ error: "not found" }, 404);
  },
};
