import { cn } from "@/lib/utils";
import { LinkArc } from "@/components/ui/LinkArc";

interface IllustrationProps {
  className?: string;
  rtl?: boolean;
}

/** Clean Mac ↔ tablet linked-display graphic (replaces off-brand bedroom stills). */
export function ExtendDisplayIllustration({
  className,
  rtl,
}: IllustrationProps) {
  return (
    <div
      className={cn(
        "relative flex h-full min-h-[220px] w-full items-center justify-center overflow-hidden bg-bg p-6 sm:p-8",
        className
      )}
    >
      <div aria-hidden className="pointer-events-none absolute inset-0 bg-ambient-copper" />
      <div
        className={cn(
          "relative flex w-full max-w-md items-center justify-center gap-2 sm:gap-4",
          rtl && "flex-row-reverse"
        )}
      >
        <div className="w-[55%]">
          <div className="rounded-lg border border-cream/15 bg-elevated p-1 shadow-card">
            <div className="aspect-[16/10] rounded-md bg-surface p-2">
              <div className="grid h-full grid-cols-2 gap-1.5">
                <div className="rounded bg-elevated border border-cream/5" />
                <div className="rounded border border-dashed border-cta/40 bg-cta/10" />
              </div>
            </div>
          </div>
        </div>
        <LinkArc rtl={rtl} className="shrink-0 scale-75 sm:scale-90" />
        <div className="w-[28%]">
          <div className="rounded-xl border border-cream/15 bg-elevated p-1 shadow-card">
            <div className="aspect-[3/4] rounded-lg border border-cta/30 bg-gradient-to-b from-cta/20 to-surface" />
          </div>
        </div>
      </div>
    </div>
  );
}

/** Floating tablet window on a Mac desk — reverse cast metaphor. */
export function ReverseCastIllustration({ className }: IllustrationProps) {
  return (
    <div
      className={cn(
        "relative flex h-full min-h-[200px] w-full items-center justify-center overflow-hidden bg-bg p-6",
        className
      )}
    >
      <div className="relative w-full max-w-sm">
        <div className="rounded-xl border border-cream/12 bg-elevated p-2 shadow-card">
          <div className="aspect-[16/10] rounded-lg bg-surface p-3">
            <div className="mb-2 h-2 w-16 rounded bg-cream/10" />
            <div className="h-[55%] rounded-md bg-elevated border border-cream/5" />
          </div>
        </div>
        <div className="absolute -top-2 end-4 w-[38%] rotate-3">
          <div className="rounded-xl border border-cta/40 bg-bg p-1 shadow-copper-glow">
            <div className="aspect-[3/4] rounded-lg bg-gradient-to-b from-info/25 to-elevated" />
          </div>
        </div>
      </div>
    </div>
  );
}

/** Stylized local file icons for File Drop (no tiny unreadable UI). */
export function FileDropIllustration({ className }: IllustrationProps) {
  const files = [
    { label: "PDF", color: "text-cta border-cta/40 bg-cta/10" },
    { label: "JPG", color: "text-info border-info/40 bg-info/10" },
    { label: "DOCX", color: "text-success border-success/40 bg-success/10" },
  ];

  return (
    <div
      className={cn(
        "relative flex h-full min-h-[200px] w-full items-center justify-center overflow-hidden bg-bg p-6",
        className
      )}
    >
      <div className="flex items-end gap-3 sm:gap-4">
        {files.map((f, i) => (
          <div
            key={f.label}
            className={cn(
              "flex h-24 w-16 flex-col items-center justify-between rounded-xl border p-2 shadow-card sm:h-28 sm:w-20",
              f.color,
              i === 1 && "-translate-y-3"
            )}
          >
            <span className="mt-2 h-8 w-8 rounded-md bg-current/10" />
            <span className="text-body-min font-bold tracking-wide">{f.label}</span>
          </div>
        ))}
      </div>
      <div className="absolute bottom-5 left-1/2 h-px w-2/3 -translate-x-1/2 bg-arc-line opacity-60" />
    </div>
  );
}

/** Six-digit local PIN boxes for offline activation. */
export function OfflinePinIllustration({ className }: IllustrationProps) {
  const digits = ["4", "8", "2", "9", "1", "6"];
  return (
    <div
      className={cn(
        "relative flex h-full min-h-[180px] w-full flex-col items-center justify-center gap-4 overflow-hidden bg-bg p-6",
        className
      )}
    >
      <div className="flex gap-2" dir="ltr" aria-hidden>
        {digits.map((d, i) => (
          <span
            key={`${d}-${i}`}
            className="flex h-11 w-9 items-center justify-center rounded-lg border border-cream/15 bg-elevated text-lg font-semibold text-cream tabular-nums sm:h-12 sm:w-10"
          >
            {d}
          </span>
        ))}
      </div>
      <div className="h-px w-40 bg-arc-line opacity-50" />
    </div>
  );
}
