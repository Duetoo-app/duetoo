"use client";

import { useEffect, useState, type FormEvent } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowUpRight, CheckCircle2, Mail, ShieldCheck, Sparkles } from "lucide-react";
import {
  LICENSING_API_URL,
  createAccountSession,
} from "@/lib/accountSession";
import { cn } from "@/lib/utils";

const GOOGLE_CLIENT_ID = process.env.NEXT_PUBLIC_GOOGLE_CLIENT_ID || "";

interface GoogleCredentialResponse {
  credential?: string;
}

declare global {
  interface Window {
    google?: {
      accounts?: {
        id?: {
          initialize: (config: {
            client_id: string;
            callback: (res: GoogleCredentialResponse) => void;
          }) => void;
          renderButton: (
            parent: HTMLElement,
            options: Record<string, unknown>
          ) => void;
        };
      };
    };
  }
}

function decodeJwtEmail(jwt: string): string | null {
  try {
    const parts = jwt.split(".");
    if (parts.length !== 3) return null;
    const base64 = parts[1].replace(/-/g, "+").replace(/_/g, "/");
    const json = atob(base64);
    const parsed = JSON.parse(json) as { email?: string };
    return typeof parsed.email === "string" ? parsed.email : null;
  } catch {
    return null;
  }
}

interface AuthPageClientProps {
  initialLang: "ar" | "en";
  hostId: string;
  redirectScheme: string;
}

export function AuthPageClient({
  initialLang,
  hostId,
  redirectScheme,
}: AuthPageClientProps) {
  const router = useRouter();
  const [lang, setLang] = useState<"ar" | "en">(initialLang);
  const [email, setEmail] = useState("");
  const [status, setStatus] = useState<"idle" | "submitting" | "done" | "error">("idle");
  const [errorText, setErrorText] = useState<string | null>(null);
  const [deepLinkUrl, setDeepLinkUrl] = useState<string | null>(null);

  const isAr = lang === "ar";
  const isAppSso = hostId.trim().length >= 16;
  const safeRedirect = redirectScheme.startsWith("duetoo://")
    ? redirectScheme
    : "duetoo://auth";

  async function completeAuth(params: { googleCredential?: string; email?: string }) {
    const fallbackEmail = (params.email ?? "").trim();
    if (!params.googleCredential && (!fallbackEmail || !fallbackEmail.includes("@"))) {
      setErrorText(isAr ? "اكتب بريد إلكتروني صحيح." : "Please enter a valid email address.");
      setStatus("error");
      return;
    }

    setStatus("submitting");
    setErrorText(null);

    try {
      // 1) Always create & persist the signed Web Account Session (verifies Google ID token server-side).
      const sessionResult = await createAccountSession(params);
      const verifiedEmail = sessionResult.user.email;

      // 2) Web-only visitor (no Mac host_id): send them straight to their Web Account Portal with downloads.
      if (!isAppSso) {
        router.push(`/account?lang=${lang}&welcome=1`);
        return;
      }

      // 3) App SSO visitor (launched from Duetoo macOS Welcome Screen): issue signed Mac token & bounce back.
      const res = await fetch(`${LICENSING_API_URL}/v1/trial/start`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: verifiedEmail,
          host_id: hostId.trim(),
          label: "Mac (Web SSO)",
        }),
      });
      if (!res.ok) {
        throw new Error(`HTTP ${res.status}`);
      }
      const data = (await res.json()) as { token?: string };
      if (!data.token) {
        throw new Error("Missing signed token");
      }
      const target = `${safeRedirect}?token=${encodeURIComponent(data.token)}`;
      setDeepLinkUrl(target);
      setStatus("done");
      window.location.href = target;
    } catch {
      setErrorText(
        isAr
          ? "تعذّر الاتصال بسيرفر التفعيل حاليًا. حاول مرة أخرى."
          : "Could not reach the activation server. Please try again."
      );
      setStatus("error");
    }
  }

  useEffect(() => {
    if (!GOOGLE_CLIENT_ID) return;
    const container = document.getElementById("duetoo-google-btn");
    if (!container) return;

    const script = document.createElement("script");
    script.src = "https://accounts.google.com/gsi/client";
    script.async = true;
    script.defer = true;
    script.onload = () => {
      window.google?.accounts?.id?.initialize({
        client_id: GOOGLE_CLIENT_ID,
        callback: (response) => {
          if (response.credential) {
            const decoded = decodeJwtEmail(response.credential) ?? undefined;
            void completeAuth({
              googleCredential: response.credential,
              email: decoded,
            });
          }
        },
      });
      window.google?.accounts?.id?.renderButton(container, {
        theme: "filled_black",
        size: "large",
        shape: "pill",
        width: 340,
      });
    };
    document.head.appendChild(script);
    return () => {
      script.remove();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hostId, safeRedirect, lang]);

  function handleSubmit(e: FormEvent) {
    e.preventDefault();
    void completeAuth({ email });
  }

  return (
    <div
      dir={isAr ? "rtl" : "ltr"}
      lang={lang}
      className={cn(
        "flex min-h-screen flex-col items-center justify-center bg-[#101114] px-4 py-12 text-[#F4F1EA]",
        isAr ? "font-arabic" : "font-sans"
      )}
    >
      <div className="w-full max-w-md rounded-3xl border border-white/10 bg-[#17191E] p-7 shadow-2xl sm:p-8">
        <div className="flex items-center justify-between">
          <span className="inline-flex items-center gap-1.5 rounded-full border border-[#E7A15A]/30 bg-[#E7A15A]/10 px-3 py-1 text-xs font-semibold text-[#E7A15A]">
            <Sparkles className="h-3.5 w-3.5" aria-hidden="true" />
            {isAr ? "7 أيام مجانًا · بدون بطاقة" : "7 Days Free · No Card"}
          </span>
          <button
            type="button"
            onClick={() => setLang(isAr ? "en" : "ar")}
            className="rounded-full border border-white/15 px-3 py-1 text-xs font-semibold text-[#F4F1EA] hover:border-[#E7A15A]"
          >
            {isAr ? "EN" : "العربية"}
          </button>
        </div>

        <h1 className="mt-5 text-2xl font-bold text-[#F4F1EA]">
          {isAppSso
            ? isAr
              ? "سجّل دخولك وارجع لـ Duetoo"
              : "Sign in to activate Duetoo"
            : isAr
              ? "سجّل دخولك إلى حساب Duetoo"
              : "Sign in to your Duetoo account"}
        </h1>
        <p className="mt-2 text-sm text-[#A8A59C]">
          {isAppSso
            ? isAr
              ? "بعد التسجيل هنرجّعك تلقائيًا لشاشة الترحيب في تطبيق الماك وتبدأ تجربتك المجانية فورًا."
              : "Once signed in, we’ll bounce you straight back to the Duetoo Mac app with your 7-day Pro trial active."
            : isAr
              ? "ابدأ تجربتك المجانية 7 أيام، نزّل التطبيق، وأدِر أجهزتك ومفاتيح الترخيص من مكان واحد."
              : "Start your 7-day free trial, download Duetoo, and manage your devices and license keys from one place."}
        </p>

        {status === "done" && deepLinkUrl ? (
          <div className="mt-6 rounded-2xl border border-[#34D399]/35 bg-[#34D399]/10 p-5 text-center">
            <CheckCircle2 className="mx-auto h-10 w-10 text-[#34D399]" />
            <h2 className="mt-3 text-lg font-bold text-[#F4F1EA]">
              {isAr ? "تم التفعيل! جاري فتح Duetoo…" : "Activated! Opening Duetoo…"}
            </h2>
            <p className="mt-1 text-xs text-[#D8D4CA]">
              {isAr
                ? "لو المتصفح سألك، اضغط Allow لفتح تطبيق Duetoo."
                : "If your browser prompts you, click Allow to return to Duetoo."}
            </p>
            <div className="mt-4 flex flex-col items-center gap-2.5">
              <a
                href={deepLinkUrl}
                className="inline-flex items-center gap-2 rounded-full bg-gradient-to-r from-[#F0C88C] to-[#D4843E] px-5 py-2.5 text-sm font-semibold text-[#1A1208]"
              >
                <span>{isAr ? "افتح Duetoo الآن" : "Open Duetoo Now"}</span>
                <ArrowUpRight className="h-4 w-4" />
              </a>
              <Link
                href={`/account?lang=${lang}`}
                className="text-xs font-medium text-[#A8A59C] hover:text-[#F4F1EA]"
              >
                {isAr ? "أو افتح لوحة حسابي على الويب" : "Or open My Account on the web"}
              </Link>
            </div>
          </div>
        ) : (
          <div className="mt-6 space-y-5">
            {GOOGLE_CLIENT_ID ? (
              <div className="flex justify-center">
                <div id="duetoo-google-btn" />
              </div>
            ) : null}

            <form onSubmit={handleSubmit} className="space-y-4">
              <div>
                <label
                  htmlFor="sso-email"
                  className="block text-xs font-medium text-[#A8A59C]"
                >
                  {isAr ? "البريد الإلكتروني" : "Email address"}
                </label>
                <div className="relative mt-1.5">
                  <Mail className="pointer-events-none absolute top-1/2 h-4 w-4 -translate-y-1/2 text-[#A8A59C] ltr:left-3.5 rtl:right-3.5" />
                  <input
                    id="sso-email"
                    type="email"
                    required
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    placeholder={isAr ? "name@example.com" : "you@example.com"}
                    className="w-full rounded-xl border border-white/15 bg-[#101114] py-2.5 text-sm text-[#F4F1EA] placeholder:text-[#6E6E73] focus:border-[#E7A15A] focus:outline-none ltr:pl-10 ltr:pr-3.5 rtl:pl-3.5 rtl:pr-10"
                  />
                </div>
              </div>

              {errorText && (
                <p className="text-xs font-medium text-[#F0C88C]">{errorText}</p>
              )}

              <button
                type="submit"
                disabled={status === "submitting"}
                className="w-full rounded-full bg-gradient-to-r from-[#F0C88C] to-[#D4843E] py-3 text-sm font-semibold text-[#1A1208] transition hover:opacity-95 disabled:opacity-60"
              >
                {status === "submitting"
                  ? isAr
                    ? "جاري التفعيل…"
                    : "Activating…"
                  : isAr
                    ? "متابعة وتفعيل 7 أيام مجانًا"
                    : "Continue & Start 7-Day Free Trial"}
              </button>
            </form>
          </div>
        )}

        <div className="mt-6 flex items-center justify-center gap-2 border-t border-white/[0.07] pt-4 text-xs text-[#A8A59C]">
          <ShieldCheck className="h-4 w-4 text-[#34D399]" aria-hidden="true" />
          <span>
            {isAr
              ? "مشفّر بتوقيع Ed25519 · شغال 100% محليًا بعد التفعيل"
              : "Ed25519 signed · Works 100% locally after activation"}
          </span>
        </div>
      </div>
    </div>
  );
}
