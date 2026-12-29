import type { SiteDictionary } from "@/content/types";

interface MakerAndProofProps {
  dict: SiteDictionary;
}

/**
 * Honest placeholders for founder bio/photo and real beta tester quotes.
 * Strictly NO fabricated testimonials, names, or metrics.
 */
export function MakerAndProof({ dict }: MakerAndProofProps) {
  const { makerAndProof } = dict;

  return (
    <section className="py-12 sm:py-16">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <div className="grid grid-cols-1 gap-5 md:grid-cols-[1.1fr_1fr]">
          {/* TODO: Replace with real maker name, photo, and short authentic story */}
          <div className="rounded-3xl border border-dashed border-cream/15 bg-surface-subtle p-6 sm:p-8">
            <p className="text-xs font-semibold uppercase tracking-[0.14em] text-cta">
              {makerAndProof.makerEyebrow}
            </p>
            <h3 className="mt-2 text-xl font-semibold text-cream">
              {makerAndProof.makerTitle}
            </h3>
            <p className="mt-3 text-sm leading-relaxed text-muted">
              {makerAndProof.makerBody}
            </p>
            <div className="mt-5 flex items-center gap-3">
              <div
                aria-hidden="true"
                className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-dashed border-cream/20 bg-surface text-body-min font-mono text-muted"
              >
                IMG
              </div>
              <div>
                <p className="text-sm font-semibold text-cream">
                  {makerAndProof.makerNamePlaceholder}
                </p>
                <p className="text-xs text-muted">
                  {makerAndProof.makerRolePlaceholder}
                </p>
              </div>
            </div>
          </div>

          {/* TODO: Populate strictly with real beta tester quotes after the 14-day beta */}
          <div className="rounded-3xl border border-dashed border-cream/15 bg-surface-subtle p-6 sm:p-8">
            <p className="text-xs font-semibold uppercase tracking-[0.14em] text-cta">
              {makerAndProof.proofEyebrow}
            </p>
            <h3 className="mt-2 text-xl font-semibold text-cream">
              {makerAndProof.proofTitle}
            </h3>
            <p className="mt-3 text-sm leading-relaxed text-muted">
              {makerAndProof.proofPlaceholder}
            </p>
          </div>
        </div>
      </div>
    </section>
  );
}
