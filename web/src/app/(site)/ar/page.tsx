import type { Metadata } from "next";
import { arDictionary } from "@/content/ar";
import { buildPageMetadata } from "@/lib/seo";
import { LandingPageShell } from "@/components/sections/LandingPageShell";

export const metadata: Metadata = buildPageMetadata({
  locale: "ar",
  path: "/ar",
  title: arDictionary.seo.title,
  description: arDictionary.seo.description,
});

export default function ArabicLandingPage() {
  return <LandingPageShell dict={arDictionary} />;
}
