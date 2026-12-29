import type { Metadata } from "next";
import { headers } from "next/headers";
import { getDictionary } from "@/content";
import { buildPageMetadata } from "@/lib/seo";
import type { Locale } from "@/lib/utils";
import { BetaPageClient } from "@/components/sections/BetaPageClient";

interface BetaRouteProps {
  searchParams: Promise<{ lang?: string }>;
}

async function resolveLocale(searchParams: Promise<{ lang?: string }>): Promise<Locale> {
  const params = await searchParams;
  if (params.lang === "ar" || params.lang === "en") return params.lang;
  const hdrs = await headers();
  return hdrs.get("x-duetoo-locale") === "ar" ? "ar" : "en";
}

export async function generateMetadata({ searchParams }: BetaRouteProps): Promise<Metadata> {
  const locale = await resolveLocale(searchParams);
  const dict = getDictionary(locale);
  return buildPageMetadata({
    locale,
    path: "/beta",
    title: dict.betaPage.seoTitle,
    description: dict.betaPage.seoDescription,
  });
}

export default async function BetaPage({ searchParams }: BetaRouteProps) {
  const locale = await resolveLocale(searchParams);
  const dict = getDictionary(locale);
  return <BetaPageClient dict={dict} />;
}
