import { siteConfig } from "@/config/site";
import type { FeatureIconId, SiteDictionary } from "@/content/types";
import { isRtl } from "@/lib/utils";
import { SectionHeader } from "@/components/ui/SectionHeader";
import { Pill } from "@/components/ui/Pill";
import {
  ExtendDisplayIllustration,
  FileDropIllustration,
  OfflinePinIllustration,
  ReverseCastIllustration,
} from "@/components/ui/FeatureIllustrations";

interface CoreFeaturesProps {
  dict: SiteDictionary;
}

function FeatureVisual({
  id,
  rtl,
}: {
  id: FeatureIconId;
  alt: string;
  rtl: boolean;
}) {
  switch (id) {
    case "extend":
      return <ExtendDisplayIllustration rtl={rtl} />;
    case "reverse":
      return <ReverseCastIllustration />;
    case "filedrop":
      return <FileDropIllustration />;
    case "license":
      return <OfflinePinIllustration />;
  }
}

export function CoreFeatures({ dict }: CoreFeaturesProps) {
  const [extendItem, reverseItem, fileDropItem, licenseItem] = dict.features.items;
  const rtl = isRtl(dict.locale);
  const secondaryItems = [reverseItem, fileDropItem, licenseItem];

  return (
    <section id="features" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.features.eyebrow}
          title={dict.features.title}
          subtitle={dict.features.subtitle}
        />

        <div className="mt-6 flex flex-wrap items-center justify-center gap-2">
          <span className="me-1 text-body-min text-muted">
            {dict.features.tabletChipsTitle}
          </span>
          {siteConfig.tabletMatrix.map((item) => (
            <Pill key={item.id} tone="default">
              {dict.locale === "ar" ? item.brandAr : item.brandEn}
            </Pill>
          ))}
        </div>

        <div className="mt-10 space-y-5 sm:space-y-6">
          {/* Lead feature */}
          <article className="grid grid-cols-1 overflow-hidden rounded-3xl border border-cream/10 bg-elevated lg:grid-cols-[1.25fr_1fr]">
            <div
              className="relative min-h-[240px] w-full overflow-hidden bg-bg lg:min-h-[300px]"
              role="img"
              aria-label={extendItem.alt}
            >
              <FeatureVisual id={extendItem.id} alt={extendItem.alt} rtl={rtl} />
            </div>
            <div className="flex flex-col justify-center p-6 sm:p-8">
              <span className="text-body-min font-semibold text-cta">
                {extendItem.tag}
              </span>
              <h3 className="font-display mt-2 text-xl text-cream sm:text-2xl">
                {extendItem.title}
              </h3>
              <p className="body-copy mt-3 text-sm leading-relaxed text-muted sm:text-base">
                {extendItem.description}
              </p>
            </div>
          </article>

          {/* Secondary features — hide images on mobile for condensed view */}
          <div className="grid grid-cols-1 gap-5 md:grid-cols-3">
            {secondaryItems.map((item) => (
              <article
                key={item.id}
                className="overflow-hidden rounded-3xl border border-cream/10 bg-elevated"
              >
                <div className="relative hidden aspect-[16/10] w-full overflow-hidden border-b border-cream/10 bg-bg md:block">
                  <FeatureVisual id={item.id} alt={item.alt} rtl={rtl} />
                </div>
                <div className="p-5 sm:p-6">
                  <span className="text-body-min font-semibold text-cta">
                    {item.tag}
                  </span>
                  <h3 className="font-display mt-1.5 text-lg text-cream">
                    {item.title}
                  </h3>
                  <p className="body-copy mt-2 text-sm leading-relaxed text-muted">
                    {item.description}
                  </p>
                </div>
              </article>
            ))}
          </div>

          {/* In-testing strip */}
          <div className="rounded-3xl border border-cream/10 bg-surface p-5 sm:p-6">
            <p className="text-body-min font-semibold uppercase tracking-wide text-muted">
              {dict.features.betaStripTitle}
            </p>
            <div className="mt-4 grid grid-cols-1 gap-4 md:grid-cols-2">
              {dict.features.betaStripItems.map((betaItem) => (
                <div
                  key={betaItem.name}
                  className="rounded-2xl border border-cream/10 bg-elevated/70 p-4"
                >
                  <div className="flex items-center justify-between gap-2">
                    <h4 className="text-sm font-semibold text-cream">
                      {betaItem.name}
                    </h4>
                    <span className="rounded-full border border-info/35 bg-info/10 px-2.5 py-0.5 text-body-min font-semibold text-info">
                      {betaItem.badge}
                    </span>
                  </div>
                  <p className="body-copy mt-1.5 text-body-min leading-relaxed text-muted sm:text-sm">
                    {betaItem.description}
                  </p>
                </div>
              ))}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
