"use client";

import { cn, isRtl } from "@/lib/utils";
import type { Locale } from "@/lib/utils";
import { LinkArc } from "@/components/ui/LinkArc";

interface DualDeviceIllustrationProps {
  locale: Locale;
  nearbyLabel: string;
  startLabel: string;
  className?: string;
}

/**
 * Brand-built Mac + Android tablet illustration with the cream→copper link arc.
 * Used when no suitable dual-device photo exists in the repo.
 */
export function DualDeviceIllustration({
  locale,
  nearbyLabel,
  startLabel,
  className,
}: DualDeviceIllustrationProps) {
  const rtl = isRtl(locale);

  return (
    <div
      className={cn(
        "relative overflow-hidden rounded-3xl bg-elevated p-5 sm:p-8 shadow-card",
        className
      )}
    >
      <div
        aria-hidden
        className="pointer-events-none absolute inset-0 bg-ambient-copper opacity-80"
      />

      <div className="relative flex flex-col items-center gap-4 sm:gap-6">
        <div
          className={cn(
            "flex w-full items-end justify-center gap-3 sm:gap-5",
            rtl && "flex-row-reverse"
          )}
        >
          {/* Mac host */}
          <div className="relative w-[58%] max-w-[280px]">
            <div className="rounded-xl border border-cream/15 bg-bg p-1.5 shadow-card">
              <div className="aspect-[16/10] overflow-hidden rounded-lg bg-surface">
                <div className="flex h-full flex-col p-2.5 sm:p-3">
                  <div className="mb-2 flex items-center gap-1.5">
                    <span className="h-1.5 w-1.5 rounded-full bg-cream/30" />
                    <span className="h-1.5 w-1.5 rounded-full bg-cream/30" />
                    <span className="h-1.5 w-1.5 rounded-full bg-cream/30" />
                    <span className="ms-auto h-1.5 w-10 rounded-full bg-cream/10" />
                  </div>
                  <div className="grid flex-1 grid-cols-[1fr_0.85fr] gap-1.5">
                    <div className="rounded-md bg-elevated/80 border border-cream/5" />
                    <div className="rounded-md border border-cta/40 bg-cta/10" />
                  </div>
                </div>
              </div>
            </div>
            <div className="mx-auto mt-1 h-1.5 w-[42%] rounded-b-md bg-cream/20" />
            <div className="mx-auto h-1 w-[55%] rounded-b-sm bg-cream/10" />
          </div>

          {/* Tablet guest */}
          <div className="relative w-[34%] max-w-[150px] -translate-y-1">
            <div className="rounded-2xl border border-cream/15 bg-bg p-1 shadow-card">
              <div className="aspect-[3/4] overflow-hidden rounded-xl bg-surface">
                <div className="flex h-full flex-col p-2">
                  <div className="mb-2 h-1 w-6 self-center rounded-full bg-cream/15" />
                  <div className="flex-1 rounded-lg border border-cta/35 bg-gradient-to-b from-cta/15 to-elevated" />
                  <div className="mt-2 flex justify-center gap-1">
                    <span className="h-1 w-1 rounded-full bg-success" />
                    <span className="h-1 w-4 rounded-full bg-cream/15" />
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>

        <LinkArc rtl={rtl} className="scale-90 sm:scale-100" />

        <div className="flex w-full flex-wrap items-center justify-center gap-2">
          <span className="inline-flex items-center gap-2 rounded-full border border-cream/15 bg-bg/80 px-3 py-1.5 text-body-min font-medium text-cream backdrop-blur-sm">
            <span className="relative flex h-2 w-2">
              <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-success opacity-60" />
              <span className="relative inline-flex h-2 w-2 rounded-full bg-success" />
            </span>
            {nearbyLabel}
          </span>
          <span className="inline-flex items-center rounded-full bg-cta px-3.5 py-1.5 text-body-min font-semibold text-cta-text">
            {startLabel}
          </span>
        </div>
      </div>
    </div>
  );
}
