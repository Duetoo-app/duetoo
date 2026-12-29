import type { Metadata } from "next";
import { headers } from "next/headers";
import Link from "next/link";
import { ArrowLeft, ArrowRight, ArrowUpRight } from "lucide-react";
import { getDictionary } from "@/content";
import { buildPageMetadata } from "@/lib/seo";
import { cn, getDirection, isRtl, type Locale } from "@/lib/utils";
import { Footer } from "@/components/layout/Footer";
import { Navbar } from "@/components/layout/Navbar";
import { CopperButton } from "@/components/ui/CopperButton";

interface GuidesRouteProps {
  searchParams: Promise<{ lang?: string }>;
}

async function resolveLocale(searchParams: Promise<{ lang?: string }>): Promise<Locale> {
  const params = await searchParams;
  if (params.lang === "ar" || params.lang === "en") return params.lang;
  const hdrs = await headers();
  return hdrs.get("x-duetoo-locale") === "ar" ? "ar" : "en";
}

export async function generateMetadata({ searchParams }: GuidesRouteProps): Promise<Metadata> {
  const locale = await resolveLocale(searchParams);
  const dict = getDictionary(locale);
  return buildPageMetadata({
    locale,
    path: "/guides",
    title: dict.guidesPage.seoTitle,
    description: dict.guidesPage.seoDescription,
  });
}

export default async function GuidesIndexPage({ searchParams }: GuidesRouteProps) {
  const locale = await resolveLocale(searchParams);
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
        <Navbar dict={dict} basePath={`/${locale}`} switchHrefOverride={switchHref} />

        <main className="mx-auto max-w-5xl px-4 py-12 sm:px-6 sm:py-16">
          <Link
            href={`/${locale}`}
            className="inline-flex items-center gap-2 text-xs font-medium text-[#A7A6A3] hover:text-[#F4F1EA]"
          >
            <BackArrow className="h-3.5 w-3.5" />
            <span>{dict.guidesPage.backHome}</span>
          </Link>

          <div className="mt-6">
            <p className="text-xs font-semibold uppercase tracking-[0.14em] text-[#E7A15A]">
              {dict.guidesPage.eyebrow}
            </p>
            <h1 className="mt-2 text-balance text-3xl font-semibold tracking-tight text-[#F4F1EA] sm:text-4xl">
              {dict.guidesPage.title}
            </h1>
            <p className="mt-3 max-w-2xl text-sm leading-relaxed text-[#A7A6A3] sm:text-base">
              {dict.guidesPage.subtitle}
            </p>
          </div>

          <div className="mt-10 space-y-5">
            {dict.guidesPage.guides.map((guide) => (
              <article
                key={guide.slug}
                id={guide.slug}
                className="rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-6 sm:p-8"
              >
                <span className="font-mono text-xs font-semibold text-[#E7A15A]">
                  {guide.badge}
                </span>
                <h2 className="mt-2 text-xl font-semibold text-[#F4F1EA]">
                  {guide.title}
                </h2>
                <p className="mt-2 text-sm text-[#A7A6A3]">{guide.summary}</p>
                <ol className="mt-4 space-y-2.5 text-sm leading-relaxed text-[#F4F1EA]/90">
                  {guide.steps.map((step, i) => (
                    <li key={step} className="flex items-start gap-3">
                      <span
                        dir="ltr"
                        className="mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-[#E7A15A]/20 font-mono text-[11px] font-bold text-[#E7A15A]"
                      >
                        {i + 1}
                      </span>
                      <span>{step}</span>
                    </li>
                  ))}
                </ol>
              </article>
            ))}
          </div>

          <div className="mt-10">
            <CopperButton href={`/beta?lang=${locale}`}>
              <span>{dict.guidesPage.betaCta}</span>
              <ArrowUpRight className="h-4 w-4" />
            </CopperButton>
          </div>
        </main>
      </div>

      <Footer dict={dict} basePath={`/${locale}`} switchHrefOverride={switchHref} />
    </div>
  );
}
