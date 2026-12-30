-- Spec 051 / Spec 031 — Duetoo Cloudflare D1 schema for Trials, Closed Beta & Buy-Once Licenses.

CREATE TABLE IF NOT EXISTS licenses (
  license_id TEXT PRIMARY KEY,
  license_key TEXT UNIQUE,
  customer_email TEXT NOT NULL,
  plan TEXT NOT NULL CHECK (plan IN ('beta_14d', 'trial_7d', 'standard', 'pro', 'founder_pro')),
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'revoked', 'expired')),
  issued_at TEXT NOT NULL,
  expires_at TEXT,
  updates_until TEXT,
  max_hosts INTEGER NOT NULL DEFAULT 2,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX IF NOT EXISTS idx_licenses_email ON licenses (customer_email);
CREATE INDEX IF NOT EXISTS idx_licenses_plan ON licenses (plan);

CREATE TABLE IF NOT EXISTS host_bindings (
  host_id TEXT NOT NULL,
  license_id TEXT NOT NULL REFERENCES licenses(license_id) ON DELETE CASCADE,
  platform TEXT NOT NULL DEFAULT 'macos',
  label TEXT NOT NULL DEFAULT 'Mac',
  activated_at TEXT NOT NULL,
  last_seen_at TEXT NOT NULL,
  PRIMARY KEY (host_id, license_id)
);

CREATE INDEX IF NOT EXISTS idx_host_bindings_host ON host_bindings (host_id);

CREATE TABLE IF NOT EXISTS trial_claims (
  host_id TEXT PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  license_id TEXT NOT NULL REFERENCES licenses(license_id),
  claimed_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS beta_invites (
  invite_code TEXT PRIMARY KEY,
  assigned_email TEXT,
  max_uses INTEGER NOT NULL DEFAULT 1,
  uses_count INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
