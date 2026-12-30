import type { Metadata } from "next";
import { arDictionary } from "@/content/ar";
import { LandingPageShell } from "@/components/sections/LandingPageShell";

export const metadata: Metadata = {
  title: {
    absolute: arDictionary.seo.title,
  },
  description: arDictionary.seo.description,
  alternates: {
    canonical: "/ar",
    languages: {
      en: "/en",
      ar: "/ar",
    },
  },
  openGraph: {
    type: "website",
    locale: "ar_SA",
    alternateLocale: ["en_US"],
    url: "/ar",
    siteName: "duetoo",
    title: arDictionary.seo.ogTitle,
    description: arDictionary.seo.ogDescription,
    images: ["/brand/static-lockup-on-background.png"],
  },
  twitter: {
    card: "summary_large_image",
    title: arDictionary.seo.ogTitle,
    description: arDictionary.seo.ogDescription,
    images: ["/brand/static-lockup-on-background.png"],
  },
};

export default function ArabicLandingPage() {
  return <LandingPageShell dict={arDictionary} />;
}
