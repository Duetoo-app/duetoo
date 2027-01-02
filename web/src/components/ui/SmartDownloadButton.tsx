"use client";

import Link from "next/link";
import { Clock, Download, Smartphone } from "lucide-react";
import { siteConfig } from "@/config/site";
import { useVisitorOS } from "@/lib/useVisitorOS";
import { CopperButton } from "@/components/ui/CopperButton";

interface SmartDownloadButtonProps {
  locale: "en" | "ar";
  size?: "md" | "lg";
  className?: string;
  showSecondaryHint?: boolean;
}

export function SmartDownloadButton({
  locale,
  size = "lg",
  className,
  showSecondaryHint = true,
}: SmartDownloadButtonProps) {
  const os = useVisitorOS();
  const isAr = locale === "ar";

  if (os === "windows") {
    return (
      <div className="flex flex-col items-center">
        <CopperButton href="#beta" size={size} className={className}>
          <Clock className="h-4 w-4" />
          <span>
            {isAr
              ? "قريبًا على Windows — احجز مكانك في البيتا"
              : "Coming Soon for Windows — Join Beta Waitlist"}
          </span>
        </CopperButton>
        {showSecondaryHint && (
          // eslint-disable-next-line @next/next/no-html-link-for-pages
          <a
            href="/api/download/mac"
            className="mt-2 text-xs text-[#A7A6A3] underline decoration-[#E7A15A]/45 underline-offset-4 transition-colors hover:text-[#E7A15A]"
          >
            {isAr
              ? "معاك MacBook كمان؟ حمّل نسخة macOS (DMG) مجانًا"
              : "Have a MacBook too? Download macOS DMG free"}
          </a>
        )}
      </div>
    );
  }

  if (os === "android") {
    const hasDirectApk = Boolean(siteConfig.links.androidApkUrl);
    const androidHref = hasDirectApk
      ? "/api/download/android"
      : `/beta?lang=${locale}`;

    return (
      <div className="flex flex-col items-center">
        <CopperButton href={androidHref} size={size} className={className}>
          <Smartphone className="h-4 w-4" />
          <span>
            {isAr
              ? "حمّل تطبيق الأندرويد المجاني (APK)"
              : "Download Free Android App (APK)"}
          </span>
        </CopperButton>
        {showSecondaryHint && (
          <Link
            href={`/beta?lang=${locale}`}
            className="mt-2 text-xs text-[#A7A6A3] underline decoration-[#E7A15A]/45 underline-offset-4 transition-colors hover:text-[#E7A15A]"
          >
            {isAr
              ? "ستحتاج أيضًا لتثبيت تطبيق الماك (macOS 14+)"
              : "You’ll also install the companion app on your Mac"}
          </Link>
        )}
      </div>
    );
  }

  return (
    <CopperButton href="/api/download/mac" size={size} className={className}>
      <Download className="h-4 w-4" />
      <span>
        {isAr
          ? "حمّل للماك (DMG) — 60 يوم مجانًا"
          : "Download for Mac (DMG) — 60 Days Free"}
      </span>
    </CopperButton>
  );
}
