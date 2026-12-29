"use client";

import { useState, type FormEvent } from "react";
import { ArrowUpRight, Check, CheckCircle2 } from "lucide-react";
import type { RoadmapPlatformId, SiteDictionary } from "@/content/types";
import { cn } from "@/lib/utils";
import { CopperButton } from "@/components/ui/CopperButton";
import { BilingualText } from "@/components/ui/PriceTag";

interface BetaAndRoadmapVoteProps {
  dict: SiteDictionary;
  mode?: "closing" | "vote" | "both";
}

const PLATFORM_OPTIONS: RoadmapPlatformId[] = ["windows_host", "ipados_guest"];

/**
 * Closing CTA (primary) and demoted roadmap vote.
 * Spec: single centered closing CTA, then vote below.
 */
export function BetaAndRoadmapVote({
  dict,
  mode = "both",
}: BetaAndRoadmapVoteProps) {
  const showClosing = mode === "closing" || mode === "both";
  const showVote = mode === "vote" || mode === "both";

  const [selectedPlatform, setSelectedPlatform] =
    useState<RoadmapPlatformId>("windows_host");
  const [email, setEmail] = useState("");
  const [voteState, setVoteState] = useState<"idle" | "submitting" | "submitted">(
    "idle"
  );

  async function handleVoteSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setVoteState("submitting");
    try {
      await fetch("/api/roadmap-vote", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          platform: selectedPlatform,
          email: email.trim() || undefined,
          locale: dict.locale,
        }),
      });
      setVoteState("submitted");
    } catch {
      setVoteState("submitted");
    }
  }

  return (
    <>
      {showClosing && (
        <section id="beta" className="py-14 sm:py-20 scroll-mt-20">
          <div className="mx-auto max-w-2xl px-4 text-center sm:px-6">
            <p className="text-body-min font-semibold uppercase tracking-wide text-cta">
              {dict.betaAndVote.closing.eyebrow}
            </p>
            <h2 className="font-display mt-3 text-balance text-2xl text-cream sm:text-3xl lg:text-[2.5rem]">
              {dict.betaAndVote.closing.title}
            </h2>
            <p className="body-copy mx-auto mt-3 max-w-xl text-sm leading-relaxed text-muted sm:text-base">
              {dict.betaAndVote.closing.description}
            </p>

            <ul className="mx-auto mt-6 flex max-w-md flex-col gap-2.5 text-start">
              {dict.betaAndVote.closing.perks.map((perk) => (
                <li
                  key={perk}
                  className="flex items-start gap-2.5 text-sm text-cream/90"
                >
                  <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" />
                  <span>
                    <BilingualText text={perk} />
                  </span>
                </li>
              ))}
            </ul>

            <div className="mt-8">
              <CopperButton href={`/beta?lang=${dict.locale}`} size="lg">
                <span>{dict.betaAndVote.closing.cta}</span>
                <ArrowUpRight className="h-4 w-4" />
              </CopperButton>
            </div>
          </div>
        </section>
      )}

      {showVote && (
        <section id="roadmap-vote" className="pb-14 sm:pb-20">
          <div className="mx-auto max-w-3xl px-4 sm:px-6">
            <div className="arc-divider mb-10" />
            <div className="rounded-3xl border border-cream/10 bg-surface p-6 sm:p-8">
              <p className="text-body-min font-semibold uppercase tracking-wide text-muted">
                {dict.betaAndVote.vote.eyebrow}
              </p>
              <h3 className="font-display mt-2 text-xl text-cream sm:text-2xl">
                {dict.betaAndVote.vote.title}
              </h3>
              <p className="body-copy mt-2.5 text-sm leading-relaxed text-muted">
                {dict.betaAndVote.vote.subtitle}
              </p>

              <form onSubmit={handleVoteSubmit} className="mt-5 space-y-3.5">
                <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2">
                  {PLATFORM_OPTIONS.map((optionId) => {
                    const isSelected = selectedPlatform === optionId;
                    const copy = dict.betaAndVote.vote.options[optionId];
                    return (
                      <button
                        key={optionId}
                        type="button"
                        onClick={() => {
                          setSelectedPlatform(optionId);
                          if (voteState === "submitted") setVoteState("idle");
                        }}
                        aria-pressed={isSelected}
                        className={cn(
                          "rounded-2xl border p-4 text-start transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cta",
                          isSelected
                            ? "border-cta/60 bg-bg"
                            : "border-cream/10 bg-bg/60 hover:border-cream/25"
                        )}
                      >
                        <div className="flex items-center justify-between gap-2">
                          <span className="text-sm font-semibold text-cream">
                            {copy.title}
                          </span>
                          <span
                            className={cn(
                              "h-3.5 w-3.5 shrink-0 rounded-full border",
                              isSelected
                                ? "border-cta bg-cta"
                                : "border-muted"
                            )}
                          />
                        </div>
                        <p className="mt-1.5 text-body-min leading-relaxed text-muted">
                          {copy.subtitle}
                        </p>
                      </button>
                    );
                  })}
                </div>

                {voteState === "submitted" ? (
                  <div className="flex items-center gap-2 rounded-2xl border border-success/30 bg-bg/80 px-4 py-3 text-body-min font-medium text-cream sm:text-sm">
                    <CheckCircle2 className="h-4 w-4 shrink-0 text-success" />
                    <span>{dict.betaAndVote.vote.successMessage}</span>
                  </div>
                ) : (
                  <div className="flex flex-col gap-2.5 sm:flex-row">
                    <input
                      type="email"
                      dir="ltr"
                      value={email}
                      onChange={(e) => setEmail(e.target.value)}
                      placeholder={dict.betaAndVote.vote.emailPlaceholder}
                      aria-label={dict.betaAndVote.vote.emailPlaceholder}
                      className="flex-1 rounded-full border border-cream/15 bg-bg px-4 py-2.5 text-sm text-cream placeholder:text-muted focus:border-cta focus:outline-none focus:ring-1 focus:ring-cta"
                    />
                    <CopperButton
                      type="submit"
                      variant="ghost"
                      disabled={voteState === "submitting"}
                      className="shrink-0"
                    >
                      <span>
                        {voteState === "submitting"
                          ? dict.betaAndVote.vote.submittingButton
                          : dict.betaAndVote.vote.submitButton}
                      </span>
                    </CopperButton>
                  </div>
                )}
              </form>
            </div>
          </div>
        </section>
      )}
    </>
  );
}
