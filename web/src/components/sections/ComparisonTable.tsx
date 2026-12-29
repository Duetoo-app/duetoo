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
}: {
  status: ComparisonStatus;
  highlight?: boolean;
}) {
  if (status === "yes") {
    return (
      <span
        aria-label="Supported"
        className={cn(
          "inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full",
          highlight ? "bg-[#E7A15A]/25 text-[#E7A15A]" : "bg-[#F4F1EA]/12 text-[#F4F1EA]"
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
        className="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-[#F4F1EA]/[0.08] text-[#A7A6A3]"
      >
        <Minus className="h-3.5 w-3.5" />
      </span>
    );
  }
  return (
    <span
      aria-label="Not supported"
      className="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-[#F4F1EA]/[0.05] text-[#9A9AA1]"
    >
      <X className="h-3.5 w-3.5" />
    </span>
  );
}

/**
 * Responsive comparison:
 * - Under 768px: stacked cards (Duetoo is always visible at the top of every card!)
 * - 768px+: full side-by-side table with Duetoo pinned as the highlighted column
 */
export function ComparisonTable({ dict }: ComparisonTableProps) {
  const { columns, rows, candidNote } = dict.comparison;

  return (
    <section id="compare" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.comparison.eyebrow}
          title={dict.comparison.title}
          subtitle={dict.comparison.subtitle}
        />

        {/* Mobile (< 768px): Stacked cards so Duetoo is never hidden off-screen */}
        <div className="mt-8 space-y-3 md:hidden">
          {rows.map((row) => (
            <article
              key={row.feature}
              className="rounded-2xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-4"
            >
              <h3 className="text-sm font-semibold text-[#F4F1EA]">
                {row.feature}
              </h3>

              {/* Highlighted Duetoo row always visible */}
              <div className="mt-3 flex items-center gap-2 rounded-xl border border-[#E7A15A]/30 bg-[#E7A15A]/[0.08] px-3 py-2 text-xs font-medium text-[#F4F1EA]">
                <StatusBadge status={row.duetoo.status} highlight />
                <span className="font-semibold text-[#E7A15A]" dir="ltr">
                  {columns.duetoo}:
                </span>
                <span>
                  <BilingualText text={row.duetoo.text} />
                </span>
              </div>

              <div className="mt-3 space-y-2 text-xs text-[#A7A6A3]">
                <div className="flex items-start gap-2">
                  <StatusBadge status={row.sidecar.status} />
                  <span>
                    <strong className="text-[#F4F1EA]/90">{columns.sidecar}:</strong>{" "}
                    {row.sidecar.text}
                  </span>
                </div>
                <div className="flex items-start gap-2">
                  <StatusBadge status={row.phoneLink.status} />
                  <span>
                    <strong className="text-[#F4F1EA]/90">{columns.phoneLink}:</strong>{" "}
                    {row.phoneLink.text}
                  </span>
                </div>
                <div className="flex items-start gap-2">
                  <StatusBadge status={row.ecosystems.status} />
                  <span>
                    <strong className="text-[#F4F1EA]/90">{columns.ecosystems}:</strong>{" "}
                    {row.ecosystems.text}
                  </span>
                </div>
              </div>
            </article>
          ))}
        </div>

        {/* Desktop (>= 768px): Full side-by-side table */}
        <div className="mt-10 hidden overflow-hidden rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] md:block">
          <div className="overflow-x-auto">
            <table className="w-full min-w-[740px] border-collapse text-start text-sm">
              <thead>
                <tr className="border-b border-[#F4F1EA]/[0.08] bg-[#15161A]">
                  <th className="py-4 px-5 text-start text-xs font-semibold uppercase tracking-wider text-[#A7A6A3]">
                    {columns.feature}
                  </th>
                  <th className="py-4 px-4 text-start text-xs font-semibold text-[#A7A6A3]">
                    {columns.sidecar}
                  </th>
                  <th className="py-4 px-4 text-start text-xs font-semibold text-[#A7A6A3]">
                    {columns.phoneLink}
                  </th>
                  <th className="py-4 px-4 text-start text-xs font-semibold text-[#A7A6A3]">
                    {columns.ecosystems}
                  </th>
                  <th className="py-4 px-5 text-start text-sm font-semibold text-[#E7A15A] bg-[#E7A15A]/[0.07] border-s border-[#E7A15A]/25">
                    <span dir="ltr">{columns.duetoo}</span>
                  </th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#F4F1EA]/[0.06]">
                {rows.map((row) => (
                  <tr
                    key={row.feature}
                    className="transition-colors hover:bg-[#202227]/40"
                  >
                    <td className="py-4 px-5 font-medium text-[#F4F1EA]">
                      {row.feature}
                    </td>
                    <td className="py-4 px-4 text-xs text-[#A7A6A3]">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.sidecar.status} />
                        <span>{row.sidecar.text}</span>
                      </div>
                    </td>
                    <td className="py-4 px-4 text-xs text-[#A7A6A3]">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.phoneLink.status} />
                        <span>{row.phoneLink.text}</span>
                      </div>
                    </td>
                    <td className="py-4 px-4 text-xs text-[#A7A6A3]">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.ecosystems.status} />
                        <span>{row.ecosystems.text}</span>
                      </div>
                    </td>
                    <td className="py-4 px-5 text-xs font-medium text-[#F4F1EA] bg-[#E7A15A]/[0.04] border-s border-[#E7A15A]/25">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.duetoo.status} highlight />
                        <span>
                          <BilingualText text={row.duetoo.text} />
                        </span>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>

        <p className="mx-auto mt-5 max-w-3xl rounded-2xl border border-[#F4F1EA]/[0.07] bg-[#1A1B1F]/60 px-5 py-3.5 text-center text-xs leading-relaxed text-[#A7A6A3] sm:text-sm">
          {candidNote}
        </p>
      </div>
    </section>
  );
}
