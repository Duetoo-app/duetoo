import type { Metadata } from "next";
import { enDictionary } from "@/content/en";
import { buildPageMetadata } from "@/lib/seo";
import { LandingPageShell } from "@/components/sections/LandingPageShell";

export const metadata: Metadata = buildPageMetadata({
  locale: "en",
  path: "/en",
  title: enDictionary.seo.title,
  description: enDictionary.seo.description,
});

export default function EnglishLandingPage() {
  return <LandingPageShell dict={enDictionary} />;
}
