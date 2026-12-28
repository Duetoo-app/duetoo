import { headers } from "next/headers";
import { redirect } from "next/navigation";

/**
 * Root route (/): detects Arabic preference from Accept-Language for Gulf/MENA
 * social traffic (X, TikTok, Reels, Shorts) and routes cleanly to /ar or /en.
 */
export default async function IndexPage() {
  const requestHeaders = await headers();
  const acceptLanguage = (requestHeaders.get("accept-language") || "").toLowerCase();

  const arIndex = acceptLanguage.indexOf("ar");
  const enIndex = acceptLanguage.indexOf("en");

  const prefersArabic =
    arIndex !== -1 && (enIndex === -1 || arIndex < enIndex);

  redirect(prefersArabic ? "/ar" : "/en");
}
