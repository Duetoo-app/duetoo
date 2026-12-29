import type { Metadata } from "next";
import { headers } from "next/headers";
import Link from "next/link";
import { ArrowLeft, ArrowRight } from "lucide-react";
import { getDictionary } from "@/content";
import { buildPageMetadata } from "@/lib/seo";
import { cn, getDirection, isRtl, type Locale } from "@/lib/utils";
import { Footer } from "@/components/layout/Footer";
import { Navbar } from "@/components/layout/Navbar";

interface LegalRouteProps {
  searchParams: Promise<{ lang?: string }>;
}

async function resolveLocale(searchParams: Promise<{ lang?: string }>): Promise<Locale> {
  const params = await searchParams;
  if (params.lang === "ar" || params.lang === "en") return params.lang;
  const hdrs = await headers();
  return hdrs.get("x-duetoo-locale") === "ar" ? "ar" : "en";
}

export async function generateMetadata({ searchParams }: LegalRouteProps): Promise<Metadata> {
  const locale = await resolveLocale(searchParams);
  const dict = getDictionary(locale);
  return buildPageMetadata({
    locale,
    path: "/privacy",
    title: dict.privacyPage.seoTitle,
    description: dict.privacyPage.seoDescription,
  });
}

export default async function PrivacyPage({ searchParams }: LegalRouteProps) {
  const locale = await resolveLocale(searchParams);
  const dict = getDictionary(locale);
  const page = dict.privacyPage;
  const rtl = isRtl(locale);
  const dir = getDirection(locale);
  const BackArrow = rtl ? ArrowRight : ArrowLeft;
  const switchHref = locale === "ar" ? "/privacy?lang=en" : "/privacy?lang=ar";

  return (
    <div
      dir={dir}
      lang={locale}
      className={cn(
        "min-h-screen bg-bg text-cream flex flex-col justify-between",
        rtl ? "font-arabic" : "font-sans"
      )}
    >
      <div>
        <Navbar dict={dict} basePath={`/${locale}`} switchHrefOverride={switchHref} />

        <main className="mx-auto max-w-3xl px-4 py-12 sm:px-6 sm:py-16">
          <Link
            href={`/${locale}`}
            className="inline-flex items-center gap-2 text-xs font-medium text-muted hover:text-cream"
          >
            <BackArrow className="h-3.5 w-3.5" />
            <span>{page.backHome}</span>
          </Link>

          <div className="mt-6 rounded-2xl border border-cta/35 bg-cta/10 px-4 py-3 text-xs leading-relaxed text-cream">
            {page.draftNotice}
          </div>

          <h1 className="mt-6 text-3xl font-semibold tracking-tight text-cream">
            {page.title}
          </h1>
          <p className="mt-2 text-xs text-muted">{page.lastUpdated}</p>

          <div className="mt-8 space-y-6">
            {page.sections.map((section) => (
              <section
                key={section.heading}
                className="rounded-2xl border border-cream/10 bg-surface p-6"
              >
                <h2 className="text-base font-semibold text-cream">
                  {section.heading}
                </h2>
                <p className="mt-2 text-sm leading-relaxed text-muted">
                  {section.body}
                </p>
              </section>
            ))}
          </div>
        </main>
      </div>

      <Footer dict={dict} basePath={`/${locale}`} switchHrefOverride={switchHref} />
    </div>
  );
}
