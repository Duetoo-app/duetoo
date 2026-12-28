import { Check, Minus, X } from "lucide-react";
import type { ComparisonStatus, SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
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
        className={cn(
          "inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full",
          highlight
            ? "bg-[#E7A15A]/25 text-[#E7A15A]"
            : "bg-[#F4F1EA]/10 text-[#F4F1EA]"
        )}
      >
        <Check className="h-3.5 w-3.5" />
      </span>
    );
  }
  if (status === "partial") {
    return (
      <span className="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-[#F4F1EA]/[0.07] text-[#A7A6A3]">
        <Minus className="h-3.5 w-3.5" />
      </span>
    );
  }
  return (
    <span className="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-[#F4F1EA]/[0.04] text-[#6E6E73]">
      <X className="h-3.5 w-3.5" />
    </span>
  );
}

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

        <div className="mt-10 overflow-hidden rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]">
          <div className="overflow-x-auto">
            <table className="w-full min-w-[720px] border-collapse text-start text-sm">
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
                  <th className="py-4 px-5 text-start text-sm font-semibold text-[#E7A15A] bg-[#E7A15A]/[0.06] border-s border-[#E7A15A]/20">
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
                    <td className="py-4 px-5 text-xs font-medium text-[#F4F1EA] bg-[#E7A15A]/[0.04] border-s border-[#E7A15A]/20">
                      <div className="flex items-center gap-2">
                        <StatusBadge status={row.duetoo.status} highlight />
                        <span>{row.duetoo.text}</span>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>

        {/* Candid 1-line trust note */}
        <p className="mx-auto mt-5 max-w-3xl rounded-2xl border border-[#F4F1EA]/[0.07] bg-[#1A1B1F]/60 px-5 py-3.5 text-center text-xs leading-relaxed text-[#A7A6A3] sm:text-sm">
          {candidNote}
        </p>
      </div>
    </section>
  );
}
