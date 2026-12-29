import Image from "next/image";
import { siteConfig } from "@/config/site";
import type { FeatureIconId, SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { SectionHeader } from "@/components/ui/SectionHeader";

interface CoreFeaturesProps {
  dict: SiteDictionary;
}

const SHOT_CONFIG: Record<
  FeatureIconId,
  { src: string; width: number; height: number; fit: "cover" | "contain" }
> = {
  // TODO: replace with real device capture (rendered bedroom background shows Batman logo & "Alexandria" wall text)
  extend: {
    src: siteConfig.media.shotTabletExtended,
    width: 1228,
    height: 800,
    fit: "cover",
  },
  // TODO: replace with real device capture (rendered bedroom background shows Batman logo & "Alexandria" wall text)
  reverse: {
    src: siteConfig.media.shotReverseCast,
    width: 1455,
    height: 895,
    fit: "cover",
  },
  filedrop: {
    src: siteConfig.media.shotFileDrop,
    width: 1215,
    height: 798,
    fit: "contain",
  },
  license: {
    src: siteConfig.media.shotDevices,
    width: 1215,
    height: 798,
    fit: "contain",
  },
};

/**
 * Varied asymmetric layout:
 * - Item 0 (Extend): full-width horizontal split
 * - Items 1 & 2 (Reverse Cast & File Drop): 2-column side-by-side
 * - Item 3 (Offline license): compact horizontal highlight
 * - Plus explicit Beta status strip for Shared Keyboard & Mouse and Shared Clipboard
 */
export function CoreFeatures({ dict }: CoreFeaturesProps) {
  const [extendItem, reverseItem, fileDropItem, licenseItem] = dict.features.items;

  return (
    <section id="features" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.features.eyebrow}
          title={dict.features.title}
          subtitle={dict.features.subtitle}
        />

        <div className="mt-10 space-y-5 sm:space-y-6">
          {/* Row 1: Featured wide horizontal split (Extend / Mirror) */}
          <article className="grid grid-cols-1 overflow-hidden rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] lg:grid-cols-[1.25fr_1fr]">
            <div className="relative aspect-[16/10] w-full overflow-hidden bg-[#101114] lg:aspect-auto lg:min-h-[300px]">
              <Image
                src={SHOT_CONFIG[extendItem.id].src}
                alt={extendItem.alt}
                width={SHOT_CONFIG[extendItem.id].width}
                height={SHOT_CONFIG[extendItem.id].height}
                sizes="(max-width: 1024px) 100vw, 640px"
                className="h-full w-full object-cover"
              />
            </div>
            <div className="flex flex-col justify-center p-6 sm:p-8">
              <span className="text-xs font-semibold text-[#E7A15A]">
                {extendItem.tag}
              </span>
              <h3 className="mt-2 text-xl font-semibold text-[#F4F1EA] sm:text-2xl">
                {extendItem.title}
              </h3>
              <p className="mt-3 text-sm leading-relaxed text-[#A7A6A3] sm:text-base">
                {extendItem.description}
              </p>
            </div>
          </article>

          {/* Row 2: Two varied cards (Reverse Cast & File Drop) */}
          <div className="grid grid-cols-1 gap-5 md:grid-cols-2">
            {[reverseItem, fileDropItem].map((item) => {
              const cfg = SHOT_CONFIG[item.id];
              return (
                <article
                  key={item.id}
                  className="overflow-hidden rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]"
                >
                  <div className="relative aspect-[16/10] w-full overflow-hidden border-b border-[#F4F1EA]/[0.07] bg-[#101114]">
                    <Image
                      src={cfg.src}
                      alt={item.alt}
                      width={cfg.width}
                      height={cfg.height}
                      sizes="(max-width: 768px) 100vw, 540px"
                      className={cn(
                        "h-full w-full",
                        cfg.fit === "cover" ? "object-cover" : "object-contain p-2"
                      )}
                    />
                  </div>
                  <div className="p-6">
                    <span className="text-xs font-semibold text-[#E7A15A]">
                      {item.tag}
                    </span>
                    <h3 className="mt-1.5 text-lg font-semibold text-[#F4F1EA]">
                      {item.title}
                    </h3>
                    <p className="mt-2 text-sm leading-relaxed text-[#A7A6A3]">
                      {item.description}
                    </p>
                  </div>
                </article>
              );
            })}
          </div>

          {/* Row 3: Compact reverse split (Offline license) */}
          <article className="grid grid-cols-1 items-center gap-6 overflow-hidden rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] p-6 sm:p-8 lg:grid-cols-[1fr_1.1fr]">
            <div>
              <span className="text-xs font-semibold text-[#E7A15A]">
                {licenseItem.tag}
              </span>
              <h3 className="mt-1.5 text-xl font-semibold text-[#F4F1EA]">
                {licenseItem.title}
              </h3>
              <p className="mt-2.5 text-sm leading-relaxed text-[#A7A6A3]">
                {licenseItem.description}
              </p>
            </div>
            <div className="relative aspect-[1215/798] w-full overflow-hidden rounded-2xl border border-[#F4F1EA]/[0.07] bg-[#101114]">
              <Image
                src={SHOT_CONFIG[licenseItem.id].src}
                alt={licenseItem.alt}
                width={SHOT_CONFIG[licenseItem.id].width}
                height={SHOT_CONFIG[licenseItem.id].height}
                sizes="(max-width: 1024px) 100vw, 520px"
                className="h-full w-full object-contain"
              />
            </div>
          </article>

          {/* Beta features disclosure strip (Shared Keyboard & Mouse + Shared Clipboard) */}
          <div className="rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#15161A] p-5 sm:p-6">
            <p className="text-xs font-semibold uppercase tracking-wider text-[#9A9AA1]">
              {dict.features.betaStripTitle}
            </p>
            <div className="mt-4 grid grid-cols-1 gap-4 md:grid-cols-2">
              {dict.features.betaStripItems.map((betaItem) => (
                <div
                  key={betaItem.name}
                  className="rounded-2xl border border-[#F4F1EA]/[0.06] bg-[#1A1B1F]/70 p-4"
                >
                  <div className="flex items-center justify-between gap-2">
                    <h4 className="text-sm font-semibold text-[#F4F1EA]">
                      {betaItem.name}
                    </h4>
                    <span className="rounded-md border border-[#E7A15A]/35 bg-[#E7A15A]/10 px-2 py-0.5 text-[11px] font-semibold text-[#E7A15A]">
                      {betaItem.badge}
                    </span>
                  </div>
                  <p className="mt-1.5 text-xs leading-relaxed text-[#A7A6A3]">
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
