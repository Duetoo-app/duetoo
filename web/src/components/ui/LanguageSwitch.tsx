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
        "inline-flex h-8 sm:h-9 shrink-0 items-center justify-center whitespace-nowrap rounded-full border border-cream/15 bg-surface px-2.5 sm:px-3 text-body-min font-semibold text-cream transition-colors hover:border-cta/45 hover:bg-elevated focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cta",
        className
      )}
    >
      {label}
    </Link>
  );
}
