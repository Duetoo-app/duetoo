import { cn } from "@/lib/utils";

interface BrandLogoProps {
  variant?: "compact" | "lockup" | "mark";
  className?: string;
  imgClassName?: string;
}

/**
 * Renders the official Duetoo SVG identity (linked-screen emblem + interlocking `oo`).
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
        alt="Duetoo"
        width={156}
        height={34}
        className={cn(
          variant === "lockup" ? "h-8 sm:h-10 w-auto" : "h-6 sm:h-7 w-auto",
          imgClassName
        )}
      />
    </span>
  );
}
