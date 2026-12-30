"use client";

import { useEffect, useState, type FormEvent } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  Check,
  Copy,
  Download,
  KeyRound,
  Laptop,
  LogOut,
  Monitor,
  RefreshCw,
  ShieldCheck,
  Smartphone,
  Sparkles,
  Trash2,
} from "lucide-react";
import { BrandLogo } from "@/components/ui/BrandLogo";
import { siteConfig } from "@/config/site";
import {
  clearStoredSession,
  deactivateAccountDevice,
  fetchAccountMe,
  readStoredSession,
  redeemAccountLicenseKey,
  type AccountDevice,
  type AccountLicense,
  type AccountUser,
} from "@/lib/accountSession";
import { cn } from "@/lib/utils";

interface AccountPageClientProps {
  initialLang: "ar" | "en";
  showWelcome: boolean;
}

function formatPlanLabel(plan: AccountLicense["plan"], isAr: boolean): string {
  switch (plan) {
    case "founder_pro":
      return isAr ? "Pro — عرض المؤسسين (مدى الحياة)" : "Founder Pro (Lifetime)";
    case "pro":
      return isAr ? "Duetoo Pro (ترخيص دائم)" : "Duetoo Pro (Perpetual)";
    case "standard":
      return isAr ? "Duetoo Standard (ترخيص دائم)" : "Duetoo Standard (Perpetual)";
    case "beta_14d":
      return isAr ? "النسخة التجريبية المغلقة (14 يوم)" : "Closed Beta (14 Days)";
    case "trial_7d":
    default:
      return isAr ? "تجربة Pro المجانية (7 أيام)" : "7-Day Pro Free Trial";
  }
}

function computeDaysLeft(expiresAt: string | null): number | null {
  if (!expiresAt) return null;
  const diffMs = new Date(expiresAt).getTime() - Date.now();
  return Math.max(0, Math.ceil(diffMs / (24 * 60 * 60 * 1000)));
}

function formatDate(iso: string | null, isAr: boolean): string {
  if (!iso) return isAr ? "مدى الحياة" : "Lifetime";
  try {
    return new Intl.DateTimeFormat(isAr ? "ar-EG" : "en-US", {
      year: "numeric",
      month: "short",
      day: "numeric",
    }).format(new Date(iso));
  } catch {
    return iso.slice(0, 10);
  }
}

export function AccountPageClient({
  initialLang,
  showWelcome,
}: AccountPageClientProps) {
  const router = useRouter();
  const [lang, setLang] = useState<"ar" | "en">(initialLang);
  const [loading, setLoading] = useState(true);
  const [sessionToken, setSessionToken] = useState<string | null>(null);
  const [user, setUser] = useState<AccountUser | null>(null);
  const [licenses, setLicenses] = useState<AccountLicense[]>([]);
  const [devices, setDevices] = useState<AccountDevice[]>([]);
  const [errorText, setErrorText] = useState<string | null>(null);

  const [copiedKey, setCopiedKey] = useState(false);
  const [deactivatingId, setDeactivatingId] = useState<string | null>(null);
  const [redeemKey, setRedeemKey] = useState("");
  const [redeemStatus, setRedeemStatus] = useState<"idle" | "submitting" | "ok" | "error">("idle");
  const [redeemMessage, setRedeemMessage] = useState<string | null>(null);

  const isAr = lang === "ar";

  useEffect(() => {
    const stored = readStoredSession();
    if (!stored) {
      setLoading(false);
      return;
    }
    setSessionToken(stored.session_token);
    setUser(stored.user);

    void fetchAccountMe(stored.session_token)
      .then((snapshot) => {
        setUser(snapshot.user);
        setLicenses(snapshot.licenses);
        setDevices(snapshot.devices);
      })
      .catch((err: unknown) => {
        const msg = err instanceof Error ? err.message : "";
        if (msg === "unauthorized") {
          clearStoredSession();
          setSessionToken(null);
          setUser(null);
        } else {
          setErrorText(
            isAr
              ? "تعذّر تحديث بيانات الحساب حاليًا. حاول مرة أخرى."
              : "Could not refresh account details right now. Please try again."
          );
        }
      })
      .finally(() => setLoading(false));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  function handleSignOut() {
    clearStoredSession();
    setSessionToken(null);
    setUser(null);
    setLicenses([]);
    setDevices([]);
    router.push(`/${lang}`);
  }

  async function handleDeactivate(device: AccountDevice) {
    if (!sessionToken) return;
    setDeactivatingId(`${device.license_id}:${device.host_id}`);
    try {
      const updated = await deactivateAccountDevice(
        sessionToken,
        device.license_id,
        device.host_id
      );
      setLicenses(updated.licenses);
      setDevices(updated.devices);
    } catch {
      setErrorText(
        isAr
          ? "لم نتمكن من إلغاء تفعيل الجهاز. حاول مرة أخرى."
          : "Could not deactivate device. Please try again."
      );
    } finally {
      setDeactivatingId(null);
    }
  }

  async function handleRedeem(e: FormEvent) {
    e.preventDefault();
    if (!sessionToken || !redeemKey.trim()) return;
    setRedeemStatus("submitting");
    setRedeemMessage(null);
    try {
      const updated = await redeemAccountLicenseKey(sessionToken, redeemKey.trim());
      setLicenses(updated.licenses);
      setDevices(updated.devices);
      setRedeemKey("");
      setRedeemStatus("ok");
      setRedeemMessage(
        isAr ? "تم ربط مفتاح الترخيص بحسابك بنجاح!" : "License key verified and linked to your account!"
      );
    } catch (err: unknown) {
      const raw = err instanceof Error ? err.message : "";
      setRedeemStatus("error");
      setRedeemMessage(
        raw.includes("different email")
          ? isAr
            ? "مفتاح الترخيص ده مرتبط بإيميل مختلف."
            : "This license key belongs to a different email address."
          : isAr
            ? "مفتاح الترخيص غير صحيح أو غير نشط."
            : "License key not found or inactive."
      );
    }
  }

  async function handleCopyKey(key: string) {
    try {
      await navigator.clipboard.writeText(key);
      setCopiedKey(true);
      window.setTimeout(() => setCopiedKey(false), 1800);
    } catch {
      // Ignore clipboard failure.
    }
  }

  const primaryLicense = licenses[0] ?? null;
  const daysLeft = primaryLicense ? computeDaysLeft(primaryLicense.expires_at) : null;
  const isExpired =
    primaryLicense !== null &&
    (primaryLicense.status !== "active" ||
      (primaryLicense.expires_at !== null &&
        new Date(primaryLicense.expires_at).getTime() <= Date.now()));

  return (
    <div
      dir={isAr ? "rtl" : "ltr"}
      lang={lang}
      className={cn(
        "min-h-screen bg-[#101114] text-[#F4F1EA]",
        isAr ? "font-arabic" : "font-sans"
      )}
    >
      {/* Top Bar */}
      <header className="sticky top-0 z-30 border-b border-white/[0.08] bg-[#101114]/85 backdrop-blur-md">
        <div className="mx-auto flex h-16 max-w-5xl items-center justify-between px-4 sm:px-6">
          <Link href={`/${lang}`} className="rounded-lg py-1">
            <BrandLogo variant="compact" />
          </Link>
          <div className="flex items-center gap-2.5">
            <button
              type="button"
              onClick={() => setLang(isAr ? "en" : "ar")}
              className="rounded-xl border border-white/15 bg-[#1A1B1F] px-3 py-1.5 text-xs font-semibold text-[#F4F1EA] hover:border-[#E7A15A]/50"
            >
              {isAr ? "EN" : "العربية"}
            </button>
            {user && (
              <button
                type="button"
                onClick={handleSignOut}
                className="inline-flex items-center gap-1.5 rounded-xl border border-white/12 bg-[#1A1B1F] px-3 py-1.5 text-xs font-semibold text-[#A8A59C] hover:border-red-400/40 hover:text-[#F4F1EA]"
              >
                <LogOut className="h-3.5 w-3.5" aria-hidden="true" />
                <span>{isAr ? "تسجيل خروج" : "Sign out"}</span>
              </button>
            )}
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-5xl px-4 py-10 sm:px-6">
        {loading ? (
          <div className="flex min-h-[50vh] flex-col items-center justify-center gap-3 text-sm text-[#A8A59C]">
            <RefreshCw className="h-6 w-6 animate-spin text-[#E7A15A]" />
            <span>{isAr ? "جاري تحميل بيانات حسابك…" : "Loading your account…"}</span>
          </div>
        ) : !user ? (
          <div className="mx-auto mt-10 max-w-md rounded-3xl border border-white/10 bg-[#17191E] p-8 text-center shadow-2xl">
            <Sparkles className="mx-auto h-9 w-9 text-[#E7A15A]" />
            <h1 className="mt-4 text-2xl font-bold">
              {isAr ? "سجّل دخولك للوصول لحسابك" : "Sign in to view your account"}
            </h1>
            <p className="mt-2 text-sm text-[#A8A59C]">
              {isAr
                ? "شوف حالة تجربتك المجانية أو ترخيصك، نزّل Duetoo، وأدِر أجهزتك المفعّلة من مكان واحد."
                : "View your trial or license status, download Duetoo, and manage your activated Macs from one place."}
            </p>
            <Link
              href={`/auth?lang=${lang}`}
              className="mt-6 inline-flex w-full items-center justify-center rounded-full bg-gradient-to-r from-[#F0C88C] to-[#D4843E] py-3 text-sm font-semibold text-[#1A1208]"
            >
              {isAr ? "تسجيل الدخول عبر Google أو الإيميل" : "Sign in with Google or Email"}
            </Link>
          </div>
        ) : (
          <div className="space-y-6">
            {showWelcome && (
              <div className="rounded-2xl border border-[#34D399]/35 bg-[#34D399]/10 px-5 py-4 text-sm text-[#E8FBF3]">
                <p className="font-semibold">
                  {isAr
                    ? "أهلًا بك في Duetoo! تجربتك المجانية 7 أيام جاهزة."
                    : "Welcome to Duetoo! Your 7-day Pro trial is ready."}
                </p>
                <p className="mt-1 text-xs text-[#C7F3DF]">
                  {isAr
                    ? "نزّل تطبيق الماك من تحت وسجّل بنفس الإيميل عشان يشتغل معاك فورًا."
                    : "Download the Mac app below and sign in with the same email to activate immediately."}
                </p>
              </div>
            )}

            {errorText && (
              <div className="rounded-2xl border border-[#E7A15A]/40 bg-[#E7A15A]/10 px-4 py-3 text-xs text-[#F0C88C]">
                {errorText}
              </div>
            )}

            {/* Profile Header */}
            <section className="flex flex-wrap items-center justify-between gap-4 rounded-3xl border border-white/10 bg-[#17191E] p-6">
              <div className="flex items-center gap-4">
                <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-gradient-to-br from-[#F0C88C] to-[#D4843E] text-lg font-bold text-[#1A1208]">
                  {(user.name || user.email).slice(0, 1).toUpperCase()}
                </div>
                <div>
                  <h1 className="text-xl font-bold text-[#F4F1EA]">
                    {user.name || (isAr ? "حساب Duetoo" : "Duetoo Account")}
                  </h1>
                  <p className="text-sm text-[#A8A59C]">{user.email}</p>
                </div>
              </div>
              <span className="inline-flex items-center gap-1.5 rounded-full border border-[#34D399]/30 bg-[#34D399]/10 px-3 py-1 text-xs font-semibold text-[#34D399]">
                <ShieldCheck className="h-3.5 w-3.5" aria-hidden="true" />
                {user.auth_method === "google"
                  ? isAr
                    ? "موثّق عبر Google"
                    : "Verified with Google"
                  : isAr
                    ? "دخول بالبريد الإلكتروني"
                    : "Email session"}
              </span>
            </section>

            {/* Grid: Plan + Downloads */}
            <div className="grid gap-6 lg:grid-cols-2">
              {/* Plan & License Card */}
              <section className="rounded-3xl border border-white/10 bg-[#17191E] p-6">
                <div className="flex items-center justify-between gap-2">
                  <h2 className="text-base font-bold text-[#F4F1EA]">
                    {isAr ? "الباقة والترخيص" : "Plan & License"}
                  </h2>
                  {primaryLicense && (
                    <span
                      className={cn(
                        "rounded-full px-3 py-1 text-xs font-semibold",
                        isExpired
                          ? "bg-red-500/15 text-red-300"
                          : "bg-[#34D399]/15 text-[#34D399]"
                      )}
                    >
                      {isExpired
                        ? isAr
                          ? "منتهي"
                          : "Expired"
                        : isAr
                          ? "نشط"
                          : "Active"}
                    </span>
                  )}
                </div>

                {primaryLicense ? (
                  <div className="mt-4 space-y-4">
                    <div className="rounded-2xl border border-white/[0.08] bg-[#101114] p-4">
                      <p className="text-xs text-[#A8A59C]">
                        {isAr ? "الباقة الحالية" : "Current plan"}
                      </p>
                      <p className="mt-1 text-lg font-bold text-[#F0C88C]">
                        {formatPlanLabel(primaryLicense.plan, isAr)}
                      </p>
                      <div className="mt-3 flex flex-wrap gap-4 text-xs text-[#A8A59C]">
                        <span>
                          {isAr ? "ينتهي في: " : "Expires: "}
                          <strong className="text-[#F4F1EA]">
                            {formatDate(primaryLicense.expires_at, isAr)}
                          </strong>
                        </span>
                        {daysLeft !== null && !isExpired && (
                          <span>
                            {isAr ? `متبقي ${daysLeft} يوم` : `${daysLeft} days left`}
                          </span>
                        )}
                        <span>
                          {isAr
                            ? `الأجهزة: ${devices.length} / ${primaryLicense.max_hosts}`
                            : `Seats: ${devices.length} / ${primaryLicense.max_hosts}`}
                        </span>
                      </div>
                    </div>

                    {primaryLicense.license_key && (
                      <div className="flex items-center justify-between gap-2 rounded-2xl border border-[#E7A15A]/30 bg-[#E7A15A]/5 px-4 py-3">
                        <div className="min-w-0">
                          <p className="text-[11px] text-[#A8A59C]">
                            {isAr ? "مفتاح الترخيص" : "License Key"}
                          </p>
                          <p className="truncate font-mono text-sm font-semibold text-[#F4F1EA]">
                            {primaryLicense.license_key}
                          </p>
                        </div>
                        <button
                          type="button"
                          onClick={() => void handleCopyKey(primaryLicense.license_key!)}
                          className="inline-flex shrink-0 items-center gap-1.5 rounded-xl border border-white/15 bg-[#1A1B1F] px-3 py-1.5 text-xs font-semibold text-[#F4F1EA] hover:border-[#E7A15A]"
                        >
                          {copiedKey ? (
                            <>
                              <Check className="h-3.5 w-3.5 text-[#34D399]" />
                              <span>{isAr ? "تم النسخ" : "Copied"}</span>
                            </>
                          ) : (
                            <>
                              <Copy className="h-3.5 w-3.5" />
                              <span>{isAr ? "نسخ" : "Copy"}</span>
                            </>
                          )}
                        </button>
                      </div>
                    )}

                    {/* Redeem License Key */}
                    <form onSubmit={handleRedeem} className="space-y-2 pt-2">
                      <label
                        htmlFor="redeem-key"
                        className="flex items-center gap-1.5 text-xs font-medium text-[#A8A59C]"
                      >
                        <KeyRound className="h-3.5 w-3.5 text-[#E7A15A]" />
                        <span>
                          {isAr ? "عندك مفتاح ترخيص؟" : "Have a license key?"}
                        </span>
                      </label>
                      <div className="flex gap-2">
                        <input
                          id="redeem-key"
                          type="text"
                          value={redeemKey}
                          onChange={(e) => setRedeemKey(e.target.value)}
                          placeholder="DUETOO-XXXX-XXXX-XXXX"
                          className="w-full rounded-xl border border-white/15 bg-[#101114] px-3 py-2 font-mono text-xs text-[#F4F1EA] placeholder:text-[#6E6E73] focus:border-[#E7A15A] focus:outline-none"
                        />
                        <button
                          type="submit"
                          disabled={redeemStatus === "submitting"}
                          className="shrink-0 rounded-xl bg-gradient-to-r from-[#F0C88C] to-[#D4843E] px-4 py-2 text-xs font-semibold text-[#1A1208] disabled:opacity-60"
                        >
                          {isAr ? "تحقّق" : "Verify"}
                        </button>
                      </div>
                      {redeemMessage && (
                        <p
                          className={cn(
                            "text-xs",
                            redeemStatus === "ok" ? "text-[#34D399]" : "text-[#F0C88C]"
                          )}
                        >
                          {redeemMessage}
                        </p>
                      )}
                    </form>

                    {(primaryLicense.plan === "trial_7d" || primaryLicense.plan === "beta_14d") && (
                      <Link
                        href={`/${lang}#pricing`}
                        className="inline-flex items-center gap-1.5 text-xs font-semibold text-[#E7A15A] hover:underline"
                      >
                        {isAr
                          ? "شوف باقات الشراء مرة واحدة (عرض المؤسسين $19) ←"
                          : "View Buy-Once Founder Pricing ($19) →"}
                      </Link>
                    )}
                  </div>
                ) : (
                  <p className="mt-4 text-sm text-[#A8A59C]">
                    {isAr
                      ? "لا يوجد ترخيص مسجل بعد."
                      : "No license recorded yet."}
                  </p>
                )}
              </section>

              {/* Downloads Card */}
              <section className="rounded-3xl border border-white/10 bg-[#17191E] p-6">
                <h2 className="text-base font-bold text-[#F4F1EA]">
                  {isAr ? "تحميل التطبيقات" : "Download Duetoo"}
                </h2>
                <p className="mt-1 text-xs text-[#A8A59C]">
                  {isAr
                    ? "نزّل التطبيق وسجّل بنفس الإيميل لتفعيل تجربتك أو ترخيصك تلقائيًا."
                    : "Install the app and sign in with this same email to activate automatically."}
                </p>

                <div className="mt-4 space-y-3">
                  {/* macOS */}
                  <div className="flex items-center justify-between gap-3 rounded-2xl border border-white/[0.08] bg-[#101114] p-4">
                    <div className="flex items-center gap-3">
                      <Laptop className="h-5 w-5 text-[#E7A15A]" />
                      <div>
                        <p className="text-sm font-semibold text-[#F4F1EA]">
                          {isAr ? "Duetoo للماك (macOS 14+)" : "Duetoo for Mac (macOS 14+)"}
                        </p>
                        <p className="text-xs text-[#A8A59C]">
                          Apple Silicon & Intel · Duetoo.dmg
                        </p>
                      </div>
                    </div>
                    <a
                      href={siteConfig.links.macDmgUrl}
                      className="inline-flex shrink-0 items-center gap-1.5 rounded-full bg-gradient-to-r from-[#F0C88C] to-[#D4843E] px-4 py-2 text-xs font-semibold text-[#1A1208]"
                    >
                      <Download className="h-3.5 w-3.5" />
                      <span>{isAr ? "تحميل DMG" : "Download DMG"}</span>
                    </a>
                  </div>

                  {/* Android */}
                  <div className="flex items-center justify-between gap-3 rounded-2xl border border-white/[0.08] bg-[#101114] p-4">
                    <div className="flex items-center gap-3">
                      <Smartphone className="h-5 w-5 text-[#34D399]" />
                      <div>
                        <p className="text-sm font-semibold text-[#F4F1EA]">
                          {isAr ? "Duetoo للأندرويد وهواوي" : "Duetoo for Android & Huawei"}
                        </p>
                        <p className="text-xs text-[#A8A59C]">
                          Android 8.0+ · Direct APK
                        </p>
                      </div>
                    </div>
                    {siteConfig.links.androidApkUrl ? (
                      <a
                        href={siteConfig.links.androidApkUrl}
                        className="inline-flex shrink-0 items-center gap-1.5 rounded-full border border-white/15 bg-[#1A1B1F] px-4 py-2 text-xs font-semibold text-[#F4F1EA] hover:border-[#E7A15A]"
                      >
                        <Download className="h-3.5 w-3.5" />
                        <span>{isAr ? "تحميل APK" : "Download APK"}</span>
                      </a>
                    ) : (
                      <Link
                        href={`/${lang}#beta`}
                        className="inline-flex shrink-0 items-center gap-1.5 rounded-full border border-white/15 bg-[#1A1B1F] px-4 py-2 text-xs font-semibold text-[#F4F1EA] hover:border-[#E7A15A]"
                      >
                        {isAr ? "نسخة البيتا" : "Get Beta APK"}
                      </Link>
                    )}
                  </div>

                  {/* Windows Coming Soon */}
                  <div className="flex items-center justify-between gap-3 rounded-2xl border border-white/[0.06] bg-[#101114]/60 p-4 opacity-75">
                    <div className="flex items-center gap-3">
                      <Monitor className="h-5 w-5 text-[#A8A59C]" />
                      <div>
                        <p className="text-sm font-semibold text-[#F4F1EA]">
                          {isAr ? "Duetoo للويندوز (.exe)" : "Duetoo for Windows (.exe)"}
                        </p>
                        <p className="text-xs text-[#A8A59C]">
                          Windows 10 / 11
                        </p>
                      </div>
                    </div>
                    <span className="rounded-full border border-white/12 bg-white/5 px-3 py-1 text-[11px] font-semibold text-[#A8A59C]">
                      {isAr ? "قريبًا" : "Coming Soon"}
                    </span>
                  </div>
                </div>
              </section>
            </div>

            {/* Activated Devices Card */}
            <section className="rounded-3xl border border-white/10 bg-[#17191E] p-6">
              <div className="flex items-center justify-between gap-2">
                <div>
                  <h2 className="text-base font-bold text-[#F4F1EA]">
                    {isAr ? "أجهزة الماك المفعّلة" : "Activated Macs"}
                  </h2>
                  <p className="mt-0.5 text-xs text-[#A8A59C]">
                    {isAr
                      ? "تقدر تلغي تفعيل أي جهاز من هنا عشان تنقل الترخيص لماك تاني في أي وقت."
                      : "Deactivate any Mac here to free up a seat and move your license anytime."}
                  </p>
                </div>
              </div>

              {devices.length === 0 ? (
                <div className="mt-4 rounded-2xl border border-dashed border-white/12 bg-[#101114]/60 p-6 text-center text-sm text-[#A8A59C]">
                  {isAr
                    ? "مفيش أجهزة ماك مربوطة بحسابك لسه. نزّل Duetoo.dmg فوق وسجّل بنفس الإيميل وهيظهر جهازك هنا فورًا."
                    : "No Macs activated yet. Download Duetoo.dmg above and sign in with this email — your Mac will appear here automatically."}
                </div>
              ) : (
                <div className="mt-4 divide-y divide-white/[0.07] rounded-2xl border border-white/[0.08] bg-[#101114]">
                  {devices.map((device) => {
                    const rowKey = `${device.license_id}:${device.host_id}`;
                    const busy = deactivatingId === rowKey;
                    return (
                      <div
                        key={rowKey}
                        className="flex flex-wrap items-center justify-between gap-3 p-4"
                      >
                        <div className="flex items-center gap-3">
                          <Laptop className="h-5 w-5 text-[#E7A15A]" />
                          <div>
                            <p className="text-sm font-semibold text-[#F4F1EA]">
                              {device.label || "Mac"}
                            </p>
                            <p className="text-xs text-[#A8A59C]">
                              {isAr ? "مفعّل منذ " : "Activated "}
                              {formatDate(device.activated_at, isAr)}
                            </p>
                          </div>
                        </div>
                        <button
                          type="button"
                          disabled={busy}
                          onClick={() => void handleDeactivate(device)}
                          className="inline-flex items-center gap-1.5 rounded-xl border border-red-400/25 bg-red-500/10 px-3 py-1.5 text-xs font-semibold text-red-300 hover:bg-red-500/20 disabled:opacity-50"
                        >
                          <Trash2 className="h-3.5 w-3.5" />
                          <span>
                            {busy
                              ? isAr
                                ? "جاري الإلغاء…"
                                : "Deactivating…"
                              : isAr
                                ? "إلغاء التفعيل"
                                : "Deactivate"}
                          </span>
                        </button>
                      </div>
                    );
                  })}
                </div>
              )}
            </section>
          </div>
        )}
      </main>
    </div>
  );
}
