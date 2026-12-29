"use client";

import { useRef, useState } from "react";
import { Check, Play, Volume2, VolumeX } from "lucide-react";
import { siteConfig } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { DualDeviceIllustration } from "@/components/ui/DualDeviceIllustration";
import { BilingualText } from "@/components/ui/PriceTag";

interface HeroProps {
  dict: SiteDictionary;
}

function AccentHeadline({
  headline,
  accents,
}: {
  headline: string;
  accents?: [string, string] | [string];
}) {
  if (!accents?.length) {
    return <>{headline}</>;
  }

  const parts: Array<string | { accent: string }> = [];
  let remaining = headline;
  for (const accent of accents) {
    const idx = remaining.indexOf(accent);
    if (idx === -1) continue;
    if (idx > 0) parts.push(remaining.slice(0, idx));
    parts.push({ accent });
    remaining = remaining.slice(idx + accent.length);
  }
  if (remaining) parts.push(remaining);

  if (parts.length === 0) return <>{headline}</>;

  return (
    <>
      {parts.map((part, i) =>
        typeof part === "string" ? (
          <span key={i}>{part}</span>
        ) : (
          <span key={i} className="text-cta">
            {part.accent}
          </span>
        )
      )}
    </>
  );
}

export function Hero({ dict }: HeroProps) {
  const [showVideo, setShowVideo] = useState(false);
  const [isMuted, setIsMuted] = useState(true);
  const [videoPlaying, setVideoPlaying] = useState(false);
  const videoRef = useRef<HTMLVideoElement | null>(null);

  function startVideoWithSound() {
    setShowVideo(true);
    setVideoPlaying(true);
    window.setTimeout(() => {
      const el = videoRef.current;
      if (!el) return;
      el.muted = isMuted;
      void el.play().catch(() => {});
    }, 60);
  }

  function toggleMute() {
    const el = videoRef.current;
    if (!el) return;
    const nextMuted = !isMuted;
    el.muted = nextMuted;
    if (!nextMuted && el.paused) void el.play().catch(() => {});
    setIsMuted(nextMuted);
  }

  return (
    <section className="relative overflow-hidden pt-10 pb-12 sm:pt-14 sm:pb-16">
      <div
        aria-hidden
        className="pointer-events-none absolute inset-x-0 top-0 h-[420px] bg-ambient-copper"
      />

      <div className="relative mx-auto max-w-6xl px-4 sm:px-6">
        <div className="grid grid-cols-1 items-center gap-10 lg:grid-cols-[1.05fr_0.95fr] lg:gap-12">
          {/* Copy column — appears first in DOM for RTL/LTR reading order */}
          <div className="order-2 text-start lg:order-1">
            <span className="inline-flex items-center gap-2 rounded-full border border-success/25 bg-success/10 px-3.5 py-1.5 text-body-min font-medium text-success">
              <span className="h-1.5 w-1.5 rounded-full bg-success" />
              {dict.hero.badge}
            </span>

            <h1
              className={cn(
                "font-display mt-5 text-balance text-[2rem] leading-[1.25] text-cream sm:text-5xl",
                dict.locale === "ar"
                  ? "lg:text-[2.875rem] lg:leading-[1.4]"
                  : "lg:text-[3.75rem] lg:leading-[1.12]"
              )}
            >
              <AccentHeadline
                headline={dict.hero.headline}
                accents={dict.hero.headlineAccentParts}
              />
            </h1>

            <p className="body-copy mt-4 max-w-xl text-pretty text-sm text-muted sm:text-lg">
              {dict.hero.subheadline}
            </p>

            <div className="mt-7 flex flex-col gap-3 sm:flex-row sm:flex-wrap">
              <CopperButton
                href={`/beta?lang=${dict.locale}`}
                size="lg"
                className="w-full sm:w-auto"
              >
                {dict.hero.primaryCta}
              </CopperButton>

              <CopperButton
                variant="ghost"
                size="lg"
                onClick={startVideoWithSound}
                className="w-full sm:w-auto"
              >
                <Play className="h-4 w-4 text-cta" />
                <BilingualText text={dict.hero.secondaryCta} />
              </CopperButton>
            </div>

            <ul className="mt-5 flex flex-col gap-2 sm:flex-row sm:flex-wrap sm:items-center sm:gap-x-5 sm:gap-y-2">
              {dict.hero.trustChecks.map((check) => (
                <li
                  key={check}
                  className="inline-flex items-center gap-2 text-body-min text-muted sm:text-sm"
                >
                  <Check className="h-3.5 w-3.5 shrink-0 text-success" />
                  <BilingualText text={check} />
                </li>
              ))}
            </ul>
          </div>

          {/* Visual column */}
          <div id="hero-media" className="order-1 lg:order-2">
            {showVideo ? (
              <div className="overflow-hidden rounded-3xl border border-cream/10 bg-surface p-2 shadow-card sm:p-3">
                <div className="relative aspect-[16/10] overflow-hidden rounded-2xl bg-bg">
                  <video
                    ref={videoRef}
                    poster={siteConfig.media.heroPosterUrl}
                    preload="metadata"
                    playsInline
                    controls={videoPlaying}
                    muted={isMuted}
                    onPlay={() => setVideoPlaying(true)}
                    className="h-full w-full object-contain bg-bg"
                  >
                    <source
                      src={siteConfig.media.heroVideoWebm}
                      type="video/webm"
                    />
                    <source
                      src={siteConfig.media.heroVideoMp4}
                      type="video/mp4"
                    />
                  </video>

                  {videoPlaying && (
                    <button
                      type="button"
                      onClick={toggleMute}
                      aria-label={isMuted ? dict.hero.soundOff : dict.hero.soundOn}
                      className="absolute top-3 end-3 z-10 inline-flex items-center gap-1.5 rounded-full border border-cream/20 bg-bg/85 px-3 py-1.5 text-body-min font-medium text-cream backdrop-blur-md hover:border-cta/60"
                    >
                      {isMuted ? (
                        <>
                          <VolumeX className="h-3.5 w-3.5 text-cta" />
                          <span>{dict.hero.soundOff}</span>
                        </>
                      ) : (
                        <>
                          <Volume2 className="h-3.5 w-3.5 text-success" />
                          <span>{dict.hero.soundOn}</span>
                        </>
                      )}
                    </button>
                  )}
                </div>
              </div>
            ) : (
              <DualDeviceIllustration
                locale={dict.locale}
                nearbyLabel={dict.hero.nearbyPill}
                startLabel={dict.hero.startLabel}
              />
            )}
          </div>
        </div>

        {/* How-it-works steps — typographic, no harsh bordered boxes */}
        <div className="mt-12 sm:mt-14">
          <div className="arc-divider mb-8" />
          <div className="grid grid-cols-1 gap-6 text-start sm:grid-cols-3 sm:gap-8">
            {dict.hero.quickSteps.map((s) => (
              <div key={s.step}>
                <p
                  dir="ltr"
                  className="font-mono text-2xl font-bold tabular-nums text-cta sm:text-3xl"
                >
                  {s.step}
                </p>
                <p className="mt-2 text-sm font-semibold text-cream sm:text-base">
                  {s.title}
                </p>
                <p className="body-copy mt-1.5 hidden text-body-min leading-relaxed text-muted sm:block sm:text-sm">
                  {s.detail}
                </p>
              </div>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
