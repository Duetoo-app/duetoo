import { Check, Minus, X } from "lucide-react";
import type { ComparisonStatus, SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { BilingualText } from "@/components/ui/PriceTag";
import { SectionHeader } from "@/components/ui/SectionHeader";

interface ComparisonTableProps {
  dict: SiteDictionary;
}

function StatusBadge({
  status,
  highlight = false,
  onLight = false,
}: {
  status: ComparisonStatus;
  highlight?: boolean;
  onLight?: boolean;
}) {
  if (status === "yes") {
    return (
      <span
        aria-label="Supported"
        className={cn(
          "inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full",
          highlight
            ? onLight
              ? "bg-ink-copper/20 text-ink-copper"
              : "bg-cta/25 text-cta"
            : onLight
              ? "bg-ink/10 text-ink"
              : "bg-cream/15 text-cream"
        )}
      >
        <Check className="h-3.5 w-3.5" />
      </span>
    );
  }
  if (status === "partial") {
    return (
      <span
        aria-label="Limited or partial"
        className={cn(
          "inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full",
          onLight ? "bg-ink/8 text-ink-secondary" : "bg-cream/10 text-muted"
        )}
      >
        <Minus className="h-3.5 w-3.5" />
      </span>
    );
  }
  return (
    <span
      aria-label="Not supported"
      className={cn(
        "inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full",
        onLight ? "bg-ink/5 text-ink-secondary" : "bg-cream/5 text-muted"
      )}
    >
      <X className="h-3.5 w-3.5" />
    </span>
  );
}

/**
 * Light-band comparison section for visual rhythm.
 * Mobile: condensed cards with duetoo first.
 * Desktop: table with duetoo column next to labels.
 */
export function ComparisonTable({ dict }: ComparisonTableProps) {
  const { columns, rows, candidNote } = dict.comparison;

  return (
    <section id="compare" className="py-14 sm:py-20 scroll-mt-20 bg-[var(--duetoo-light-band)] text-ink">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.comparison.eyebrow}
          title={dict.comparison.title}
          subtitle={dict.comparison.subtitle}
          light
        />

        {/* Mobile: condensed — duetoo first */}
        <div className="mt-8 space-y-3 md:hidden">
          {rows.map((row) => (
            <article
              key={row.feature}
              className="rounded-2xl border border-ink/10 bg-white/60 p-4 backdrop-blur-sm"
            >
              <h3 className="text-sm font-semibold text-ink">{row.feature}</h3>

              <div className="mt-3 flex items-center gap-2 rounded-xl border border-ink-copper/25 bg-ink-copper/8 px-3 py-2 text-body-min font-medium text-ink sm:text-sm">
                <StatusBadge status={row.duetoo.status} highlight onLight />
                <span className="font-semibold text-ink-copper" dir="ltr">
                  {columns.duetoo}:
                </span>
                <span>
                  <BilingualText text={row.duetoo.text} />
                </span>
              </div>

              <div className="mt-3 space-y-2 text-body-min text-ink-secondary">
                {(
                  [
                    ["sidecar", row.sidecar] as const,
                    ["phoneLink", row.phoneLink] as const,
                    ["ecosystems", row.ecosystems] as const,
                  ] as const
                ).map(([key, cell]) => (
                  <div key={key} className="flex items-start gap-2">
                    <StatusBadge status={cell.status} onLight />
                    <span>
                      <strong className="text-ink/80">{columns[key]}:</strong>{" "}
                      {cell.text}
                    </span>
                  </div>
                ))}
              </div>
            </article>
          ))}
        </div>

        {/* Desktop: duetoo column next to feature labels */}
        <div className="mt-10 hidden overflow-hidden rounded-3xl border border-ink/10 bg-white/70 shadow-sm md:block">
          <div className="overflow-x-auto">
            <table className="w-full min-w-[740px] border-collapse text-start text-sm">
              <thead>
                <tr className="border-b border-ink/10 bg-ink/[0.03]">
                  <th className="py-4 px-5 text-start text-body-min font-semibold uppercase tracking-wide text-ink-secondary">
                    {columns.feature}
                  </th>
                  <th className="py-4 px-5 text-start text-sm font-semibold text-ink-copper bg-ink-copper/10 border-s border-ink-copper/20">
                    <span dir="ltr">{columns.duetoo}</span>
                  </th>
                  <th className="py-4 px-4 text-start text-body-min font-semibold text-ink-secondary">
                    {columns.sidecar}
                  </th>
                  <th className="py-4 px-4 text-start text-body-min font-semibold text-ink-secondary">
                    {columns.phoneLink}
                  </th>
                  <th className="py-4 px-4 text-start text-body-min font-semibold text-ink-secondary">
                    {columns.ecosystems}
                  </th>
                </tr>
              </thead>
              <tbody className="divide-y divide-ink/8">
                {rows.map((row) => (
                  <tr key={row.feature} className="transition-colors hover:bg-ink/[0.03]">
                    <td className="py-4 px-5 font-medium text-ink">{row.feature}</td>
                    <td className="py-4 px-5 text-body-min font-medium text-ink bg-ink-copper/[0.06] border-s border-ink-copper/20 sm:text-sm">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.duetoo.status} highlight onLight />
                        <span>
                          <BilingualText text={row.duetoo.text} />
                        </span>
                      </div>
                    </td>
                    <td className="py-4 px-4 text-body-min text-ink-secondary sm:text-sm">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.sidecar.status} onLight />
                        <span>{row.sidecar.text}</span>
                      </div>
                    </td>
                    <td className="py-4 px-4 text-body-min text-ink-secondary sm:text-sm">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.phoneLink.status} onLight />
                        <span>{row.phoneLink.text}</span>
                      </div>
                    </td>
                    <td className="py-4 px-4 text-body-min text-ink-secondary sm:text-sm">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.ecosystems.status} onLight />
                        <span>{row.ecosystems.text}</span>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>

        <p className="mx-auto mt-5 max-w-3xl rounded-2xl border border-ink/10 bg-white/50 px-5 py-3.5 text-center text-body-min leading-relaxed text-ink-secondary sm:text-sm">
          {candidNote}
        </p>
      </div>
    </section>
  );
}
