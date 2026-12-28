import Link from "next/link";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { BrandLogo } from "@/components/ui/BrandLogo";

interface FooterProps {
  dict: SiteDictionary;
  basePath?: string;
}

export function Footer({ dict, basePath = "" }: FooterProps) {
  const { supportEmail, whatsappUrl } = siteConfig.links;
  const langQuery = `?lang=${dict.locale}`;

  return (
    <footer className="border-t border-[#F4F1EA]/[0.08] bg-[#101114]">
      <div className="mx-auto max-w-6xl px-4 py-12 sm:px-6">
        <div className="flex flex-col justify-between gap-8 md:flex-row md:items-center">
          <div>
            <Link
              href={`/${dict.locale}`}
              className="inline-block rounded-lg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
            >
              <BrandLogo variant="compact" />
            </Link>
            <p className="mt-2.5 max-w-md text-sm text-[#A7A6A3]">
              {dict.footer.tagline}
            </p>
            <p className="mt-1 text-xs text-[#6E6E73]">
              {dict.footer.localPrivacyNote}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-x-5 gap-y-3 text-sm text-[#A7A6A3]">
            <a
              href={`${basePath}#demo`}
              className="transition-colors hover:text-[#F4F1EA]"
            >
              {dict.nav.demo}
            </a>
            <a
              href={`${basePath}#features`}
              className="transition-colors hover:text-[#F4F1EA]"
            >
              {dict.nav.features}
            </a>
            <a
              href={`${basePath}#pricing`}
              className="transition-colors hover:text-[#F4F1EA]"
            >
              {dict.nav.pricing}
            </a>
            <Link
              href={`/beta${langQuery}`}
              className="transition-colors hover:text-[#F4F1EA]"
            >
              {dict.footer.betaLabel}
            </Link>
            <Link
              href={`/guides${langQuery}`}
              className="text-[#6E6E73] transition-colors hover:text-[#A7A6A3]"
            >
              {dict.footer.guidesLabel}
            </Link>

            {supportEmail && (
              <a
                href={`mailto:${supportEmail}`}
                className="transition-colors hover:text-[#E7A15A]"
              >
                {dict.footer.supportEmailLabel}
              </a>
            )}

            {whatsappUrl && (
              <a
                href={whatsappUrl}
                target="_blank"
                rel="noopener noreferrer"
                className="transition-colors hover:text-[#E7A15A]"
              >
                {dict.footer.whatsappLabel}
              </a>
            )}

            <Link
              href={dict.nav.switchLangHref}
              className="rounded-lg border border-[#F4F1EA]/12 bg-[#1A1B1F] px-2.5 py-1 text-xs font-semibold text-[#F4F1EA] transition-colors hover:border-[#E7A15A]/40"
            >
              {dict.nav.switchLangLabel}
            </Link>
          </div>
        </div>

        <div className="mt-8 border-t border-[#F4F1EA]/[0.06] pt-6 text-xs text-[#6E6E73]">
          {dict.footer.copyright}
        </div>
      </div>
    </footer>
  );
}
