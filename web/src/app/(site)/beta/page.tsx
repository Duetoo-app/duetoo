import type { Metadata } from "next";
import { headers } from "next/headers";
import { getDictionary } from "@/content";
import type { Locale } from "@/lib/utils";
import { BetaPageClient } from "@/components/sections/BetaPageClient";

export const metadata: Metadata = {
  title: "14-Day Closed Beta & Setup Guide",
  description:
    "Join the 14-day closed beta for duetoo across macOS DMG, direct non-GMS Huawei MatePad APK, and Google Play Closed Testing.",
};

interface BetaRouteProps {
  searchParams: Promise<{ lang?: string }>;
}

export default async function BetaPage({ searchParams }: BetaRouteProps) {
  const params = await searchParams;
  let locale: Locale = "en";

  if (params.lang === "ar" || params.lang === "en") {
    locale = params.lang;
  } else {
    const hdrs = await headers();
    const accept = (hdrs.get("accept-language") || "").toLowerCase();
    if (accept.includes("ar") && (accept.indexOf("ar") < accept.indexOf("en") || !accept.includes("en"))) {
      locale = "ar";
    }
  }

  const dict = getDictionary(locale);
  return <BetaPageClient dict={dict} />;
}
