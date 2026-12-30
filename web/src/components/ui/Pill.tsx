import type { ReactNode } from "react";
import { cn } from "@/lib/utils";

interface PillProps {
  children: ReactNode;
  className?: string;
  dot?: boolean;
}

export function Pill({ children, className, dot = true }: PillProps) {
  return (
    <span
      className={cn(
        "inline-flex items-center gap-2 rounded-full border border-[#F4F1EA]/10 bg-[#1A1B1F]/90 px-3.5 py-1.5 text-xs font-medium tracking-tight text-[#F4F1EA]/90 shadow-hairline",
        className
      )}
    >
      {dot && (
        <span
          aria-hidden="true"
          className="h-1.5 w-1.5 shrink-0 rounded-full bg-gradient-to-r from-[#F4F1EA] to-[#E7A15A]"
        />
      )}
      <span>{children}</span>
    </span>
  );
}
