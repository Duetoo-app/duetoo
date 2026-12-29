"use client";

import Link from "next/link";
import type { SiteDictionary } from "@/content/types";
import { BrandLogo } from "@/components/ui/BrandLogo";
import { CopperButton } from "@/components/ui/CopperButton";
import { LanguageSwitch } from "@/components/ui/LanguageSwitch";

interface NavbarProps {
  dict: SiteDictionary;
  basePath?: string;
  switchHrefOverride?: string;
}

export function Navbar({
  dict,
  basePath = "",
  switchHrefOverride,
}: NavbarProps) {
  const homeHref = `/${dict.locale}`;
  const anchorPrefix = basePath;

  // Spec / mobile concept: Features, Screens, Compare, Pricing (beta lives in CTA)
  const navItems = [
    { label: dict.nav.features, href: `${anchorPrefix}#features` },
    { label: dict.nav.screens, href: `${anchorPrefix}#screens` },
    { label: dict.nav.compare, href: `${anchorPrefix}#compare` },
    { label: dict.nav.pricing, href: `${anchorPrefix}#pricing` },
  ];

  return (
    <header className="sticky top-0 z-40 w-full border-b border-cream/10 bg-bg/90 backdrop-blur-md">
      <div className="mx-auto flex h-14 sm:h-16 max-w-6xl items-center justify-between gap-2 px-3 sm:px-6">
        <Link
          href={homeHref}
          className="shrink-0 rounded-lg py-1 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cta"
        >
          <BrandLogo variant="compact" />
        </Link>

        <nav aria-label="Primary" className="hidden items-center gap-6 md:flex">
          {navItems.map((item) => (
            <a
              key={item.href}
              href={item.href}
              className="whitespace-nowrap text-sm font-medium text-muted transition-colors hover:text-cream focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cta rounded-md px-1 py-0.5"
            >
              {item.label}
            </a>
          ))}
        </nav>

        <div className="flex shrink-0 items-center gap-1.5 sm:gap-2.5">
          <LanguageSwitch
            baseHref={switchHrefOverride ?? dict.nav.switchLangHref}
            label={dict.nav.switchLangLabel}
          />

          <CopperButton
            href={`/beta?lang=${dict.locale}`}
            size="sm"
            className="h-8 sm:h-9 whitespace-nowrap px-2.5 sm:px-3.5 text-body-min sm:text-sm"
          >
            {dict.nav.cta}
          </CopperButton>
        </div>
      </div>

      <nav
        aria-label="Mobile sections"
        className="flex items-center justify-between gap-1 overflow-x-auto border-t border-cream/10 px-3 py-1.5 text-body-min text-muted md:hidden no-scrollbar"
      >
        {navItems.map((item) => (
          <a
            key={item.href}
            href={item.href}
            className="shrink-0 whitespace-nowrap rounded-md px-2 py-1 font-medium transition-colors hover:text-cream"
          >
            {item.label}
          </a>
        ))}
      </nav>
    </header>
  );
}
