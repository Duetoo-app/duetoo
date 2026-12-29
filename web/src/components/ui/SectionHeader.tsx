import { cn } from "@/lib/utils";

interface SectionHeaderProps {
  eyebrow: string;
  title: string;
  subtitle?: string;
  align?: "center" | "start";
  className?: string;
  light?: boolean;
}

export function SectionHeader({
  eyebrow,
  title,
  subtitle,
  align = "center",
  className,
  light = false,
}: SectionHeaderProps) {
  return (
    <div
      className={cn(
        "max-w-2xl",
        align === "center" ? "mx-auto text-center" : "text-start",
        className
      )}
    >
      <p
        className={cn(
          "mb-2.5 text-body-min font-semibold uppercase tracking-[0.08em] [html[lang=ar]_&]:tracking-normal",
          light ? "text-ink-copper" : "text-cta"
        )}
      >
        {eyebrow}
      </p>
      <h2
        className={cn(
          "font-display text-balance text-2xl sm:text-[2.375rem] lg:text-[2.625rem] tracking-tight",
          light ? "text-ink" : "text-cream"
        )}
      >
        {title}
      </h2>
      {subtitle && (
        <p
          className={cn(
            "mt-3 text-pretty text-sm leading-relaxed sm:text-base body-copy",
            light ? "text-ink-secondary" : "text-muted"
          )}
        >
          {subtitle}
        </p>
      )}
    </div>
  );
}
