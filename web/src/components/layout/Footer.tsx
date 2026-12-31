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

        <div className="mt-8 flex flex-col items-start justify-between gap-4 border-t border-[#F4F1EA]/[0.06] pt-6 text-xs text-[#6E6E73] sm:flex-row sm:items-center">
          <div>{dict.footer.copyright}</div>

          <div
            className="flex flex-wrap items-center gap-2.5"
            dir="ltr"
            aria-label="Duetoo social channels"
          >
            {[
              {
                name: "YouTube",
                href: siteConfig.socials.youtube,
                icon: (
                  <svg viewBox="0 0 24 24" className="h-4 w-4 fill-current" aria-hidden="true">
                    <path d="M23.5 6.2a3 3 0 0 0-2.1-2.1C19.5 3.5 12 3.5 12 3.5s-7.5 0-9.4.6A3 3 0 0 0 .5 6.2 31.4 31.4 0 0 0 0 12a31.4 31.4 0 0 0 .5 5.8 3 3 0 0 0 2.1 2.1c1.9.6 9.4.6 9.4.6s7.5 0 9.4-.6a3 3 0 0 0 2.1-2.1c.5-1.9.5-5.8.5-5.8s0-3.9-.5-5.8ZM9.6 15.6V8.4l6.3 3.6-6.3 3.6Z" />
                  </svg>
                ),
              },
              {
                name: "X",
                href: siteConfig.socials.x,
                icon: (
                  <svg viewBox="0 0 24 24" className="h-3.5 w-3.5 fill-current" aria-hidden="true">
                    <path d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z" />
                  </svg>
                ),
              },
              {
                name: "Instagram",
                href: siteConfig.socials.instagram,
                icon: (
                  <svg viewBox="0 0 24 24" className="h-4 w-4 fill-current" aria-hidden="true">
                    <path d="M12 2.2c3.2 0 3.6 0 4.9.1 1.2.1 1.8.2 2.2.4.6.2 1 .5 1.4.9.4.4.7.8.9 1.4.2.4.4 1.1.4 2.2.1 1.3.1 1.6.1 4.8s0 3.6-.1 4.9c-.1 1.2-.2 1.8-.4 2.2-.2.6-.5 1-.9 1.4-.4.4-.8.7-1.4.9-.4.2-1.1.4-2.2.4-1.3.1-1.6.1-4.9.1s-3.6 0-4.9-.1c-1.2-.1-1.8-.2-2.2-.4a3.9 3.9 0 0 1-1.4-.9 3.9 3.9 0 0 1-.9-1.4c-.2-.4-.4-1.1-.4-2.2-.1-1.3-.1-1.6-.1-4.9s0-3.6.1-4.9c.1-1.2.2-1.8.4-2.2.2-.6.5-1 .9-1.4.4-.4.8-.7 1.4-.9.4-.2 1.1-.4 2.2-.4 1.3-.1 1.6-.1 4.9-.1Zm0-2.2C8.7 0 8.3 0 7 .1 5.7.1 4.8.3 4 .6c-.8.3-1.5.7-2.2 1.4A6 6 0 0 0 .6 4.2C.3 5 .1 5.9.1 7.2 0 8.5 0 8.9 0 12s0 3.5.1 4.8c.1 1.3.3 2.2.6 3 .3.8.7 1.5 1.4 2.2.7.7 1.4 1.1 2.2 1.4.8.3 1.7.5 3 .6 1.3.1 1.7.1 4.8.1s3.5 0 4.8-.1c1.3-.1 2.2-.3 3-.6a6 6 0 0 0 2.2-1.4c.7-.7 1.1-1.4 1.4-2.2.3-.8.5-1.7.6-3 .1-1.3.1-1.7.1-4.8s0-3.5-.1-4.8c-.1-1.3-.3-2.2-.6-3a6 6 0 0 0-1.4-2.2A6 6 0 0 0 19.8.6c-.8-.3-1.7-.5-3-.6C15.5 0 15.1 0 12 0Zm0 5.8a6.2 6.2 0 1 0 0 12.4 6.2 6.2 0 0 0 0-12.4Zm0 10.2a4 4 0 1 1 0-8 4 4 0 0 1 0 8Zm6.4-11.8a1.4 1.4 0 1 0 0 2.8 1.4 1.4 0 0 0 0-2.8Z" />
                  </svg>
                ),
              },
              {
                name: "TikTok",
                href: siteConfig.socials.tiktok,
                icon: (
                  <svg viewBox="0 0 24 24" className="h-4 w-4 fill-current" aria-hidden="true">
                    <path d="M19.6 6.7a4.8 4.8 0 0 1-3.8-4.7V1h-3.4v14.8a2.9 2.9 0 1 1-2.9-2.9c.3 0 .6 0 .9.1V9.5a6.3 6.3 0 1 0 5.4 6.2V8.2a8.2 8.2 0 0 0 4.8 1.5V6.3c-.4.1-.7.4-1 .4Z" />
                  </svg>
                ),
              },
              {
                name: "LinkedIn",
                href: siteConfig.socials.linkedin,
                icon: (
                  <svg viewBox="0 0 24 24" className="h-4 w-4 fill-current" aria-hidden="true">
                    <path d="M20.4 20.5h-3.6v-5.6c0-1.3 0-3-1.8-3s-2.1 1.4-2.1 2.9v5.7H9.3V9h3.4v1.6h.1c.5-.9 1.6-1.9 3.4-1.9 3.6 0 4.3 2.4 4.3 5.5v6.3ZM5.3 7.4a2.1 2.1 0 1 1 0-4.2 2.1 2.1 0 0 1 0 4.2ZM7.1 20.5H3.5V9h3.6v11.5ZM22.2 0H1.8C.8 0 0 .8 0 1.7v20.5c0 1 .8 1.8 1.8 1.8h20.4c1 0 1.8-.8 1.8-1.8V1.7c0-.9-.8-1.7-1.8-1.7Z" />
                  </svg>
                ),
              },
              {
                name: "Reddit",
                href: siteConfig.socials.reddit,
                icon: (
                  <svg viewBox="0 0 24 24" className="h-4 w-4 fill-current" aria-hidden="true">
                    <path d="M12 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0Zm5.1 13.8c0 .2.1.4.1.6 0 3.1-3.6 5.6-8 5.6s-8-2.5-8-5.6c0-.2 0-.4.1-.6a1.7 1.7 0 0 1-.8-1.5 1.8 1.8 0 0 1 3-1.3 8.8 8.8 0 0 1 4.9-1.5l.9-4.4a.4.4 0 0 1 .5-.3l3 .7a1.3 1.3 0 1 1-.2.8l-2.6-.6-.8 3.8a8.8 8.8 0 0 1 4.8 1.5 1.8 1.8 0 0 1 3 1.3c0 .6-.3 1.2-.9 1.5ZM9.2 13a1.3 1.3 0 1 0 0 2.6 1.3 1.3 0 0 0 0-2.6Zm5.6 0a1.3 1.3 0 1 0 0 2.6 1.3 1.3 0 0 0 0-2.6Zm-5.1 4.2a.4.4 0 0 0 .1.5c.8.6 1.9.9 3 .9s2.2-.3 3-.9a.4.4 0 0 0-.5-.6c-.6.5-1.5.7-2.5.7s-1.9-.2-2.5-.7a.4.4 0 0 0-.6.1Z" />
                  </svg>
                ),
              },
              {
                name: "Facebook",
                href: siteConfig.socials.facebook,
                icon: (
                  <svg viewBox="0 0 24 24" className="h-4 w-4 fill-current" aria-hidden="true">
                    <path d="M24 12.1C24 5.4 18.6 0 12 0S0 5.4 0 12.1C0 18.1 4.4 23.1 10.1 24v-8.4H7.1v-3.5h3V9.4c0-3 1.8-4.7 4.5-4.7 1.3 0 2.7.2 2.7.2v3h-1.5c-1.5 0-2 .9-2 1.9v2.3h3.3l-.5 3.5h-2.8V24C19.6 23.1 24 18.1 24 12.1Z" />
                  </svg>
                ),
              },
            ].map((item) => (
              <a
                key={item.name}
                href={item.href}
                target="_blank"
                rel="noopener noreferrer"
                aria-label={`${item.name} (${siteConfig.socials.handle})`}
                title={`${item.name} · ${siteConfig.socials.handle}`}
                className="inline-flex h-8 w-8 items-center justify-center rounded-lg border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]/70 text-[#A7A6A3] transition-colors hover:border-[#E7A15A]/45 hover:text-[#E7A15A] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
              >
                {item.icon}
              </a>
            ))}
            <span className="ml-1 font-mono text-[11px] text-[#A7A6A3]">
              / {siteConfig.socials.handle}
            </span>
          </div>
        </div>
      </div>
    </footer>
  );
}
