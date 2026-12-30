"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { User } from "lucide-react";
import type { SiteDictionary } from "@/content/types";
import { BrandLogo } from "@/components/ui/BrandLogo";
import { CopperButton } from "@/components/ui/CopperButton";
import { readStoredSession } from "@/lib/accountSession";

interface NavbarProps {
  dict: SiteDictionary;
  onOpenCheckout: () => void;
  basePath?: string;
  switchHrefOverride?: string;
}

export function Navbar({
  dict,
  onOpenCheckout,
  basePath = "",
  switchHrefOverride,
}: NavbarProps) {
  const homeHref = `/${dict.locale}`;
  const anchorPrefix = basePath;
  const isAr = dict.locale === "ar";
  const [signedInEmail, setSignedInEmail] = useState<string | null>(null);

  useEffect(() => {
    const stored = readStoredSession();
    setSignedInEmail(stored?.user.email ?? null);
  }, []);

  const navItems = [
    { label: dict.nav.demo, href: `${anchorPrefix}#demo` },
    { label: dict.nav.features, href: `${anchorPrefix}#features` },
    { label: dict.nav.compare, href: `${anchorPrefix}#compare` },
    { label: dict.nav.pricing, href: `${anchorPrefix}#pricing` },
    { label: dict.nav.beta, href: `${anchorPrefix}#beta` },
  ];

  return (
    <header className="sticky top-0 z-40 w-full border-b border-[#F4F1EA]/[0.08] bg-[#101114]/80 backdrop-blur-md">
      <div className="mx-auto flex h-16 max-w-6xl items-center justify-between gap-3 px-4 sm:px-6">
        <Link
          href={homeHref}
          className="rounded-lg py-1 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
        >
          <BrandLogo variant="compact" />
        </Link>

        <nav
          aria-label="Primary"
          className="hidden items-center gap-6 md:flex"
        >
          {navItems.map((item) => (
            <a
              key={item.href}
              href={item.href}
              className="text-sm font-medium text-[#A7A6A3] transition-colors hover:text-[#F4F1EA] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A] rounded-md px-1 py-0.5"
            >
              {item.label}
            </a>
          ))}
        </nav>

        <div className="flex items-center gap-2 sm:gap-3">
          <Link
            href={signedInEmail ? `/account?lang=${dict.locale}` : `/auth?lang=${dict.locale}`}
            className={
              signedInEmail
                ? "inline-flex h-9 items-center gap-1.5 rounded-xl border border-[#E7A15A]/45 bg-[#E7A15A]/12 px-3 text-xs font-semibold text-[#F0C88C] transition-colors hover:bg-[#E7A15A]/20 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
                : "inline-flex h-9 items-center gap-1.5 rounded-xl border border-[#F4F1EA]/12 bg-[#1A1B1F]/90 px-3 text-xs font-semibold text-[#F4F1EA] transition-colors hover:border-[#E7A15A]/45 hover:bg-[#202227] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
            }
          >
            <User className="h-3.5 w-3.5" aria-hidden="true" />
            <span>
              {signedInEmail
                ? isAr
                  ? "حسابي"
                  : "Account"
                : isAr
                  ? "دخول"
                  : "Sign in"}
            </span>
          </Link>

          <Link
            href={switchHrefOverride ?? dict.nav.switchLangHref}
            aria-label={`Switch language to ${dict.nav.switchLangLabel}`}
            className="inline-flex h-9 items-center justify-center rounded-xl border border-[#F4F1EA]/12 bg-[#1A1B1F]/90 px-3 text-xs font-semibold text-[#F4F1EA] transition-colors hover:border-[#E7A15A]/45 hover:bg-[#202227] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]"
          >
            {dict.nav.switchLangLabel}
          </Link>

          <CopperButton size="sm" onClick={onOpenCheckout}>
            {dict.nav.cta}
          </CopperButton>
        </div>
      </div>

      {/* Compact mobile section strip for thumb-friendly navigation from Reels/TikTok/X */}
      <nav
        aria-label="Mobile sections"
        className="flex items-center justify-between gap-2 overflow-x-auto border-t border-[#F4F1EA]/[0.05] px-4 py-2 text-xs text-[#A7A6A3] md:hidden no-scrollbar"
      >
        {navItems.map((item) => (
          <a
            key={item.href}
            href={item.href}
            className="shrink-0 rounded-md px-2 py-1 font-medium transition-colors hover:text-[#F4F1EA]"
          >
            {item.label}
          </a>
        ))}
      </nav>
    </header>
  );
}
