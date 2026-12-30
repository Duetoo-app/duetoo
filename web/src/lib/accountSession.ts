export const LICENSING_API_URL =
  process.env.NEXT_PUBLIC_LICENSING_API_URL ||
  "https://duetoo-licensing.duetoo-app.workers.dev";

const STORAGE_KEY = "duetoo_web_session";

export interface AccountUser {
  email: string;
  name: string | null;
  picture: string | null;
  auth_method: "google" | "email";
}

export interface AccountLicense {
  license_id: string;
  license_key: string | null;
  customer_email: string;
  plan: "beta_14d" | "trial_7d" | "standard" | "pro" | "founder_pro";
  status: "active" | "revoked" | "expired" | string;
  issued_at: string;
  expires_at: string | null;
  updates_until: string | null;
  max_hosts: number;
}

export interface AccountDevice {
  host_id: string;
  license_id: string;
  platform: string;
  label: string;
  activated_at: string;
  last_seen_at: string;
}

export interface StoredAccountSession {
  session_token: string;
  user: AccountUser;
}

export interface AccountSnapshot {
  user: AccountUser;
  licenses: AccountLicense[];
  devices: AccountDevice[];
}

export function readStoredSession(): StoredAccountSession | null {
  if (typeof window === "undefined") return null;
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<StoredAccountSession>;
    if (
      typeof parsed.session_token === "string" &&
      parsed.session_token.length > 10 &&
      parsed.user &&
      typeof parsed.user.email === "string"
    ) {
      return {
        session_token: parsed.session_token,
        user: parsed.user,
      };
    }
    return null;
  } catch {
    return null;
  }
}

export function saveStoredSession(session: StoredAccountSession): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(STORAGE_KEY, JSON.stringify(session));
  } catch {
    // Ignore storage quota / private mode errors gracefully.
  }
}

export function clearStoredSession(): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.removeItem(STORAGE_KEY);
  } catch {
    // Ignore storage errors.
  }
}

export async function createAccountSession(params: {
  googleCredential?: string;
  email?: string;
}): Promise<StoredAccountSession & AccountSnapshot> {
  const res = await fetch(`${LICENSING_API_URL}/v1/account/session`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(
      params.googleCredential
        ? { google_credential: params.googleCredential }
        : { email: params.email }
    ),
  });
  const data = (await res.json().catch(() => null)) as
    | (StoredAccountSession & AccountSnapshot & { error?: string })
    | null;
  if (!res.ok || !data?.session_token || !data?.user) {
    throw new Error(data?.error || `HTTP ${res.status}`);
  }
  saveStoredSession({ session_token: data.session_token, user: data.user });
  return data;
}

export async function fetchAccountMe(sessionToken: string): Promise<AccountSnapshot> {
  const res = await fetch(`${LICENSING_API_URL}/v1/account/me`, {
    method: "GET",
    headers: {
      Authorization: `Bearer ${sessionToken}`,
    },
  });
  const data = (await res.json().catch(() => null)) as
    | (AccountSnapshot & { error?: string })
    | null;
  if (!res.ok || !data?.user) {
    throw new Error(res.status === 401 ? "unauthorized" : data?.error || `HTTP ${res.status}`);
  }
  return data;
}

export async function deactivateAccountDevice(
  sessionToken: string,
  licenseId: string,
  hostId: string
): Promise<{ licenses: AccountLicense[]; devices: AccountDevice[] }> {
  const res = await fetch(`${LICENSING_API_URL}/v1/account/devices/deactivate`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${sessionToken}`,
    },
    body: JSON.stringify({ license_id: licenseId, host_id: hostId }),
  });
  const data = (await res.json().catch(() => null)) as
    | { licenses?: AccountLicense[]; devices?: AccountDevice[]; error?: string }
    | null;
  if (!res.ok || !data?.licenses || !data?.devices) {
    throw new Error(data?.error || `HTTP ${res.status}`);
  }
  return { licenses: data.licenses, devices: data.devices };
}

export async function redeemAccountLicenseKey(
  sessionToken: string,
  licenseKey: string
): Promise<{ licenses: AccountLicense[]; devices: AccountDevice[] }> {
  const res = await fetch(`${LICENSING_API_URL}/v1/account/redeem`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${sessionToken}`,
    },
    body: JSON.stringify({ license_key: licenseKey }),
  });
  const data = (await res.json().catch(() => null)) as
    | { licenses?: AccountLicense[]; devices?: AccountDevice[]; error?: string }
    | null;
  if (!res.ok || !data?.licenses || !data?.devices) {
    throw new Error(data?.error || `HTTP ${res.status}`);
  }
  return { licenses: data.licenses, devices: data.devices };
}
