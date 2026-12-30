import {
  AppWindowMac,
  FolderSync,
  MonitorSmartphone,
  ShieldCheck,
} from "lucide-react";
import { siteConfig } from "@/config/site";
import type { FeatureIconId, SiteDictionary } from "@/content/types";
import { SectionHeader } from "@/components/ui/SectionHeader";

interface CoreFeaturesProps {
  dict: SiteDictionary;
}

const ICON_MAP: Record<FeatureIconId, typeof MonitorSmartphone> = {
  extend: MonitorSmartphone,
  reverse: AppWindowMac,
  filedrop: FolderSync,
  license: ShieldCheck,
};

/**
 * 100% genuine product screenshots captured directly from the running Duetoo macOS
 * and Android tablet builds — zero fake renders or hallucinated AI app UI.
 */
const REAL_SCREENSHOT_MAP: Record<
  FeatureIconId,
  { src: string; alt: string; fit: "contain" | "cover" }
> = {
  extend: {
    src: siteConfig.media.shotTabletExtended,
    alt: "Real Huawei MatePad running Duetoo as an extended macOS desktop",
    fit: "cover",
  },
  reverse: {
    src: siteConfig.media.shotReverseCast,
    alt: "Real Reverse Cast floating Android tablet screen over Duetoo Control Center on macOS",
    fit: "cover",
  },
  filedrop: {
    src: siteConfig.media.shotFileDrop,
    alt: "Real Duetoo File Drop tab transferring phone_cast.jpeg to TXZ-W09",
    fit: "contain",
  },
  license: {
    src: siteConfig.media.shotDevices,
    alt: "Real Duetoo Control Center showing TXZ-W09 connected via Wi-Fi at 76ms",
    fit: "contain",
  },
};

export function CoreFeatures({ dict }: CoreFeaturesProps) {
  return (
    <section id="features" className="py-14 sm:py-20 scroll-mt-20">
      <div className="mx-auto max-w-6xl px-4 sm:px-6">
        <SectionHeader
          eyebrow={dict.features.eyebrow}
          title={dict.features.title}
          subtitle={dict.features.subtitle}
        />

        <div className="mt-10 grid grid-cols-1 gap-5 sm:gap-6 md:grid-cols-2">
          {dict.features.items.map((item) => {
            const Icon = ICON_MAP[item.id];
            const shot = REAL_SCREENSHOT_MAP[item.id];

            return (
              <article
                key={item.id}
                className="group overflow-hidden rounded-3xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F] transition-colors hover:border-[#E7A15A]/30"
              >
                <div className="relative aspect-[16/10] w-full overflow-hidden border-b border-[#F4F1EA]/[0.07] bg-[#101114] p-2">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img
                    src={shot.src}
                    alt={shot.alt}
                    loading="lazy"
                    className={
                      shot.fit === "cover"
                        ? "h-full w-full rounded-xl object-cover transition-transform duration-500 group-hover:scale-[1.02]"
                        : "h-full w-full rounded-xl object-contain transition-transform duration-500 group-hover:scale-[1.02]"
                    }
                  />

                  <span className="absolute top-3.5 end-3.5 rounded-full border border-[#F4F1EA]/15 bg-[#101114]/85 px-3 py-1 text-[11px] font-medium text-[#F4F1EA] backdrop-blur-md">
                    {item.tag}
                  </span>
                </div>

                <div className="p-6">
                  <div className="flex items-center gap-3">
                    <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl border border-[#F4F1EA]/10 bg-gradient-to-br from-[#F4F1EA]/10 to-[#E7A15A]/20 text-[#E7A15A]">
                      <Icon className="h-4 w-4" />
                    </div>
                    <h3 className="text-base font-semibold text-[#F4F1EA] sm:text-lg">
                      {item.title}
                    </h3>
                  </div>

                  <p className="mt-3 text-sm leading-relaxed text-[#A7A6A3]">
                    {item.description}
                  </p>
                </div>
              </article>
            );
          })}
        </div>
      </div>
    </section>
  );
}
