import Link from "next/link";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { BrandLogo } from "@/components/ui/BrandLogo";
import { LanguageSwitch } from "@/components/ui/LanguageSwitch";

interface FooterProps {
  dict: SiteDictionary;
  basePath?: string;
  switchHrefOverride?: string;
}

export function Footer({ dict, basePath = "", switchHrefOverride }: FooterProps) {
  const { supportEmail, whatsappUrl } = siteConfig.links;
  const langQuery = `?lang=${dict.locale}`;

  return (
    <footer className="border-t border-[#F4F1EA]/[0.08] bg-[#101114]">
      <div className="mx-auto max-w-6xl px-4 py-10 sm:px-6 sm:py-12">
        <div className="flex flex-col justify-between gap-8 md:flex-row md:items-start">
          <div>
            <Link
              href={`/${dict.locale}`}
              className="inline-block rounded-lg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
            >
              <BrandLogo variant="compact" />
            </Link>
            <p className="mt-2.5 max-w-sm text-sm text-[#A7A6A3]">
              {dict.footer.tagline}
            </p>
            <p className="mt-1 text-xs text-[#9A9AA1]">
              {dict.footer.localPrivacyNote}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-x-5 gap-y-3 text-sm text-[#A7A6A3]">
            <a href={`${basePath}#screens`} className="transition-colors hover:text-[#F4F1EA]">
              {dict.nav.screens}
            </a>
            <a href={`${basePath}#features`} className="transition-colors hover:text-[#F4F1EA]">
              {dict.nav.features}
            </a>
            <a href={`${basePath}#pricing`} className="transition-colors hover:text-[#F4F1EA]">
              {dict.nav.pricing}
            </a>
            <Link href={`/beta${langQuery}`} className="transition-colors hover:text-[#F4F1EA]">
              {dict.footer.betaLabel}
            </Link>
            <Link href={`/guides${langQuery}`} className="transition-colors hover:text-[#F4F1EA]">
              {dict.footer.guidesLabel}
            </Link>
            <Link href={`/privacy${langQuery}`} className="transition-colors hover:text-[#F4F1EA]">
              {dict.footer.privacyLabel}
            </Link>
            <Link href={`/terms${langQuery}`} className="transition-colors hover:text-[#F4F1EA]">
              {dict.footer.termsLabel}
            </Link>

            {supportEmail ? (
              <a
                href={`mailto:${supportEmail}`}
                className="transition-colors hover:text-[#E7A15A]"
              >
                {dict.footer.supportEmailLabel}
              </a>
            ) : (
              /* TODO: Set NEXT_PUBLIC_SUPPORT_EMAIL to activate mailto support link */
              <span className="text-xs text-[#9A9AA1]">
                {dict.footer.supportTodoLabel}
              </span>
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

            <LanguageSwitch
              baseHref={switchHrefOverride ?? dict.nav.switchLangHref}
              label={dict.nav.switchLangLabel}
            />
          </div>
        </div>

        <div className="mt-8 border-t border-[#F4F1EA]/[0.06] pt-6 text-xs text-[#9A9AA1]">
          {dict.footer.copyright}
        </div>
      </div>
    </footer>
  );
}
