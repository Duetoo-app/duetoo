"use client";

import Image from "next/image";
import { useRef, useState } from "react";
import { Film, MonitorSmartphone, Play, Volume2, VolumeX } from "lucide-react";
import { siteConfig, type PlanId } from "@/config/site";
import type { SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { BilingualText } from "@/components/ui/PriceTag";

interface HeroProps {
  dict: SiteDictionary;
  onOpenCheckout: (planId: PlanId) => void;
}

export function Hero({ dict, onOpenCheckout }: HeroProps) {
  // Prioritize actual macOS Control Center capture above the fold (no Batman/Alexandria render on initial load)
  const [view, setView] = useState<"product_shot" | "overview_video">("product_shot");
  const [isMuted, setIsMuted] = useState(true);
  const [videoPlaying, setVideoPlaying] = useState(false);
  const videoRef = useRef<HTMLVideoElement | null>(null);

  function startVideoWithSound() {
    setView("overview_video");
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
    <section className="relative overflow-hidden pt-10 pb-12 sm:pt-16 sm:pb-16">
      <div className="relative mx-auto max-w-5xl px-4 text-center sm:px-6">
        <h1 className="mx-auto max-w-3xl text-balance text-3xl font-semibold tracking-tight text-[#F4F1EA] sm:text-5xl lg:text-[3.4rem] lg:leading-[1.12]">
          {dict.hero.headline}
        </h1>

        <p className="mx-auto mt-4 max-w-2xl text-pretty text-sm leading-relaxed text-[#A7A6A3] sm:text-lg">
          {dict.hero.subheadline}
        </p>

        <div className="mt-7 flex flex-col items-center justify-center gap-3 sm:flex-row sm:gap-4">
          <CopperButton
            size="lg"
            onClick={() => onOpenCheckout("pro")}
            className="w-full sm:w-auto"
          >
            <BilingualText text={dict.hero.primaryCta} />
          </CopperButton>

          <CopperButton
            href={`/beta?lang=${dict.locale}`}
            variant="ghost"
            size="lg"
            className="w-full sm:w-auto"
          >
            {dict.hero.secondaryCta}
          </CopperButton>
        </div>

        <p className="mt-4 text-xs text-[#9A9AA1] sm:text-sm">
          {dict.hero.trustLine}
        </p>

        {/* Above-the-fold product visual: actual macOS capture first, lazy <1MB MP4+WebM video on demand */}
        <div
          id="hero-media"
          className="mx-auto mt-9 max-w-4xl overflow-hidden rounded-3xl border border-[#F4F1EA]/12 bg-[#1A1B1F] p-2 sm:p-3 shadow-card"
        >
          <div className="relative overflow-hidden rounded-2xl bg-[#101114] aspect-[16/10]">
            {view === "product_shot" ? (
              <Image
                src={siteConfig.media.shotDevices}
                alt={`Duetoo macOS Control Center Devices tab showing ${siteConfig.demoDeviceName} connected over Wi-Fi`}
                width={1215}
                height={798}
                priority
                sizes="(max-width: 768px) 100vw, 896px"
                className="h-full w-full object-contain bg-[#101114]"
              />
            ) : (
              /* TODO: replace with real device capture (current film contains rendered bedroom scene with Batman logo & "Alexandria" wall text) */
              <div className="relative h-full w-full bg-[#101114]">
                <video
                  ref={videoRef}
                  poster={siteConfig.media.heroPosterUrl}
                  preload="none"
                  playsInline
                  controls={videoPlaying}
                  muted={isMuted}
                  onPlay={() => setVideoPlaying(true)}
                  className="h-full w-full object-contain bg-[#101114]"
                >
                  <source src={siteConfig.media.heroVideoWebm} type="video/webm" />
                  <source src={siteConfig.media.heroVideoMp4} type="video/mp4" />
                </video>

                {!videoPlaying && (
                  <button
                    type="button"
                    onClick={startVideoWithSound}
                    aria-label={dict.hero.videoToggleFilm}
                    className="absolute inset-0 flex items-center justify-center bg-black/35 transition-colors hover:bg-black/25"
                  >
                    <span className="inline-flex h-14 w-14 items-center justify-center rounded-full bg-[#E7A15A] text-[#101114] shadow-lg">
                      <Play className="h-6 w-6 translate-x-0.5" />
                    </span>
                  </button>
                )}

                {videoPlaying && (
                  <button
                    type="button"
                    onClick={toggleMute}
                    aria-label={isMuted ? dict.hero.soundOff : dict.hero.soundOn}
                    className="absolute top-3 end-3 z-10 inline-flex items-center gap-1.5 rounded-full border border-[#F4F1EA]/20 bg-[#101114]/85 px-3 py-1.5 text-xs font-medium text-[#F4F1EA] backdrop-blur-md hover:border-[#E7A15A]/60"
                  >
                    {isMuted ? (
                      <>
                        <VolumeX className="h-3.5 w-3.5 text-[#E7A15A]" />
                        <span>{dict.hero.soundOff}</span>
                      </>
                    ) : (
                      <>
                        <Volume2 className="h-3.5 w-3.5 text-[#34D399]" />
                        <span>{dict.hero.soundOn}</span>
                      </>
                    )}
                  </button>
                )}
              </div>
            )}
          </div>

          <div className="mt-2.5 flex flex-wrap items-center justify-between gap-2 px-2 py-1">
            <div className="flex flex-wrap items-center gap-2">
              <button
                type="button"
                onClick={() => setView("product_shot")}
                aria-pressed={view === "product_shot"}
                className={cn(
                  "inline-flex items-center gap-1.5 rounded-xl px-3 py-1.5 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
                  view === "product_shot"
                    ? "bg-[#E7A15A]/20 text-[#F4F1EA] border border-[#E7A15A]/45"
                    : "bg-[#101114]/70 text-[#A7A6A3] border border-[#F4F1EA]/[0.08] hover:text-[#F4F1EA]"
                )}
              >
                <MonitorSmartphone className="h-3.5 w-3.5 text-[#E7A15A]" />
                <span>{dict.hero.videoToggleTour}</span>
              </button>

              <button
                type="button"
                onClick={startVideoWithSound}
                aria-pressed={view === "overview_video"}
                className={cn(
                  "inline-flex items-center gap-1.5 rounded-xl px-3 py-1.5 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#E7A15A]",
                  view === "overview_video"
                    ? "bg-[#E7A15A]/20 text-[#F4F1EA] border border-[#E7A15A]/45"
                    : "bg-[#101114]/70 text-[#A7A6A3] border border-[#F4F1EA]/[0.08] hover:text-[#F4F1EA]"
                )}
              >
                <Film className="h-3.5 w-3.5 text-[#E7A15A]" />
                <span>{dict.hero.videoToggleFilm}</span>
              </button>
            </div>

            {view === "overview_video" && (
              <span className="text-[11px] text-[#9A9AA1]">
                {dict.hero.videoTodoNote}
              </span>
            )}
          </div>
        </div>

        {/* 3-step horizontal summary */}
        <div className="mx-auto mt-6 grid max-w-4xl grid-cols-1 gap-3 text-start sm:grid-cols-3">
          {dict.hero.quickSteps.map((s) => (
            <div
              key={s.step}
              className="rounded-2xl border border-[#F4F1EA]/[0.08] bg-[#1A1B1F]/70 p-4"
            >
              <div className="flex items-center gap-2">
                <span
                  dir="ltr"
                  className="font-mono text-xs font-bold text-[#E7A15A]"
                >
                  {s.step}
                </span>
                <p className="text-sm font-semibold text-[#F4F1EA]">{s.title}</p>
              </div>
              <p className="mt-1.5 text-xs leading-relaxed text-[#A7A6A3]">
                {s.detail}
              </p>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}
