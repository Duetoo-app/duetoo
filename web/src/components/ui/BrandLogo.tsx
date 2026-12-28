import { cn } from "@/lib/utils";

interface BrandLogoProps {
  variant?: "compact" | "lockup" | "mark";
  className?: string;
  imgClassName?: string;
}

/**
 * Renders the exact official Duetoo SVG identity from `brand/source/static-lockup-transparent.svg`
 * (linked-screen emblem + wordmark with interlocking `oo`) — zero HTML font approximation,
 * 100% unified with the macOS Control Center (`BrandLockup`) and Android home (`ic_lockup`).
 */
export function BrandLogo({
  variant = "compact",
  className,
  imgClassName,
}: BrandLogoProps) {
  if (variant === "mark") {
    return (
      <span dir="ltr" className={cn("inline-flex items-center select-none", className)}>
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img
          src="/brand/mark-only.svg"
          alt="Duetoo"
          width={39}
          height={26}
          className={cn("h-6 w-auto shrink-0", imgClassName)}
        />
      </span>
    );
  }

  return (
    <span dir="ltr" className={cn("inline-flex items-center select-none", className)}>
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img
        src="/brand/lockup-tight.svg"
        alt="duetoo"
        width={156}
        height={34}
        className={cn(
          variant === "lockup" ? "h-9 sm:h-10 w-auto" : "h-7 sm:h-8 w-auto",
          imgClassName
        )}
      />
    </span>
  );
}
