import type { Metadata } from "next";
import { headers } from "next/headers";
import Link from "next/link";
import { ArrowLeft, ArrowRight, BookOpen } from "lucide-react";
import { getDictionary } from "@/content";
import { cn, getDirection, isRtl, type Locale } from "@/lib/utils";
import { Footer } from "@/components/layout/Footer";
import { BrandLogo } from "@/components/ui/BrandLogo";
import { Pill } from "@/components/ui/Pill";

export const metadata: Metadata = {
  title: "Setup & Comparison Guides",
  description:
    "Technical setup walkthroughs and honest comparisons for running Android tablets as extended macOS displays.",
};

interface GuidesRouteProps {
  searchParams: Promise<{ lang?: string }>;
}

/**
 * Scaffolded SEO guides index ready for future articles under
 * `src/app/(site)/guides/[slug]/page.tsx`.
 */
export default async function GuidesIndexPage({ searchParams }: GuidesRouteProps) {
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
  const rtl = isRtl(locale);
  const dir = getDirection(locale);
  const BackArrow = rtl ? ArrowRight : ArrowLeft;
  const switchHref = locale === "ar" ? "/guides?lang=en" : "/guides?lang=ar";

  return (
    <div
      dir={dir}
      lang={locale}
      className={cn(
        "min-h-screen bg-[#101114] text-[#F4F1EA] flex flex-col justify-between",
        rtl ? "font-arabic" : "font-sans"
      )}
    >
      <div>
        <header className="border-b border-[#F4F1EA]/[0.08] bg-[#101114]/80 backdrop-blur-md">
          <div className="mx-auto flex h-16 max-w-5xl items-center justify-between px-4 sm:px-6">
            <Link href={`/${locale}`}>
              <BrandLogo variant="compact" />
            </Link>
            <Link
              href={switchHref}
              className="rounded-xl border border-[#F4F1EA]/12 bg-[#1A1B1F] px-3 py-1.5 text-xs font-semibold text-[#F4F1EA] hover:border-[#E7A15A]/45"
            >
              {dict.nav.switchLangLabel}
            </Link>
          </div>
        </header>

        <main className="mx-auto max-w-5xl px-4 py-12 sm:px-6 sm:py-16">
          <Link
            href={`/${locale}`}
            className="inline-flex items-center gap-2 text-xs font-medium text-[#A7A6A3] hover:text-[#F4F1EA]"
          >
            <BackArrow className="h-3.5 w-3.5" />
            <span>{dict.guidesPage.backHome}</span>
          </Link>

          <div className="mt-6">
            <Pill className="mb-4">{dict.guidesPage.eyebrow}</Pill>
            <h1 className="text-balance text-3xl font-semibold tracking-tight text-[#F4F1EA] sm:text-4xl">
              {dict.guidesPage.title}
            </h1>
            <p className="mt-3 max-w-2xl text-sm leading-relaxed text-[#A7A6A3] sm:text-base">
              {dict.guidesPage.subtitle}
            </p>
          </div>

          <div className="mt-10 grid grid-cols-1 gap-4 md:grid-cols-3">
            {dict.guidesPage.plannedTopics.map((topic) => (
              <article
                key={topic.slug}
                className="flex flex-col justify-between rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-6"
              >
                <div>
                  <div className="flex items-center justify-between gap-2">
                    <BookOpen className="h-4 w-4 text-[#E7A15A]" />
                    <span className="rounded-full border border-[#F4F1EA]/10 bg-[#101114] px-2.5 py-0.5 text-[11px] text-[#A7A6A3]">
                      {dict.guidesPage.upcomingBadge}
                    </span>
                  </div>
                  <h2 className="mt-4 text-base font-semibold leading-snug text-[#F4F1EA]">
                    {topic.title}
                  </h2>
                  <p className="mt-2 text-xs leading-relaxed text-[#A7A6A3]">
                    {topic.summary}
                  </p>
                </div>
              </article>
            ))}
          </div>
        </main>
      </div>

      <Footer dict={dict} basePath={`/${locale}`} />
    </div>
  );
}
