"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { cn } from "@/lib/utils";

interface LanguageSwitchProps {
  baseHref: string;
  label: string;
  className?: string;
}

/**
 * Language switcher that preserves the current URL `#hash` (e.g.
 * `/en#features` <-> `/ar#features`, `/beta?lang=en#join-beta` <-> `/beta?lang=ar#join-beta`).
 */
export function LanguageSwitch({ baseHref, label, className }: LanguageSwitchProps) {
  const [hash, setHash] = useState("");

  useEffect(() => {
    const syncHash = () => setHash(window.location.hash || "");
    syncHash();
    window.addEventListener("hashchange", syncHash);
    return () => window.removeEventListener("hashchange", syncHash);
  }, []);

  const href = `${baseHref}${hash}`;

  return (
    <Link
      href={href}
      aria-label={`Switch language to ${label}`}
      onClick={() => {
        if (typeof window !== "undefined") {
          setHash(window.location.hash || "");
        }
      }}
      className={cn(
        "inline-flex h-8 sm:h-9 shrink-0 items-center justify-center whitespace-nowrap rounded-xl border border-[#F4F1EA]/12 bg-[#1A1B1F] px-2.5 sm:px-3 text-xs font-semibold text-[#F4F1EA] transition-colors hover:border-[#E7A15A]/45 hover:bg-[#202227] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
        className
      )}
    >
      {label}
    </Link>
  );
}
