import { cn } from "@/lib/utils";
import type { ReactNode } from "react";

interface PillProps {
  children: ReactNode;
  className?: string;
  tone?: "default" | "info" | "success" | "cta";
}

export function Pill({ children, className, tone = "default" }: PillProps) {
  return (
    <span
      className={cn(
        "inline-flex items-center gap-2 rounded-full border px-3.5 py-1.5 text-body-min font-medium tracking-tight shadow-hairline",
        tone === "default" && "border-cream/10 bg-surface/90 text-cream/90",
        tone === "info" && "border-info/30 bg-info/10 text-info",
        tone === "success" && "border-success/30 bg-success/10 text-success",
        tone === "cta" && "border-cta/35 bg-cta/10 text-cta",
        className
      )}
    >
      {children}
    </span>
  );
}
