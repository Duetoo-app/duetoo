import type { Metadata } from "next";
import { enDictionary } from "@/content/en";
import { LandingPageShell } from "@/components/sections/LandingPageShell";

export const metadata: Metadata = {
  title: {
    absolute: enDictionary.seo.title,
  },
  description: enDictionary.seo.description,
  alternates: {
    canonical: "/en",
    languages: {
      en: "/en",
      ar: "/ar",
    },
  },
  openGraph: {
    type: "website",
    locale: "en_US",
    alternateLocale: ["ar_SA"],
    url: "/en",
    siteName: "duetoo",
    title: enDictionary.seo.ogTitle,
    description: enDictionary.seo.ogDescription,
    images: ["/brand/static-lockup-on-background.png"],
  },
  twitter: {
    card: "summary_large_image",
    title: enDictionary.seo.ogTitle,
    description: enDictionary.seo.ogDescription,
    images: ["/brand/static-lockup-on-background.png"],
  },
};

export default function EnglishLandingPage() {
  return <LandingPageShell dict={enDictionary} />;
}
