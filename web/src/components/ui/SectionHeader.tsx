import { cn } from "@/lib/utils";

interface SectionHeaderProps {
  eyebrow: string;
  title: string;
  subtitle?: string;
  align?: "center" | "start";
  className?: string;
}

export function SectionHeader({
  eyebrow,
  title,
  subtitle,
  align = "center",
  className,
}: SectionHeaderProps) {
  return (
    <div
      className={cn(
        "max-w-2xl",
        align === "center" ? "mx-auto text-center" : "text-start",
        className
      )}
    >
      <p className="mb-2.5 text-xs font-semibold uppercase tracking-[0.14em] text-[#E7A15A]">
        {eyebrow}
      </p>
      <h2 className="text-balance text-2xl font-semibold tracking-tight text-[#F4F1EA] sm:text-3xl lg:text-4xl">
        {title}
      </h2>
      {subtitle && (
        <p className="mt-3 text-pretty text-sm leading-relaxed text-[#A7A6A3] sm:text-base">
          {subtitle}
        </p>
      )}
    </div>
  );
}
