import type { Metadata } from "next";
import { siteConfig } from "@/config/site";
import type { Locale } from "@/lib/utils";

interface LocalizedMetadataInput {
  locale: Locale;
  path: "/en" | "/ar" | "/beta" | "/guides" | "/privacy" | "/terms";
  title: string;
  description: string;
}

/**
 * Generates consistent canonical, hreflang (`en`, `ar`, `x-default`),
 * OpenGraph, and Twitter metadata using the single `siteConfig.siteUrl`.
 */
export function buildPageMetadata({
  locale,
  path,
  title,
  description,
}: LocalizedMetadataInput): Metadata {
  const baseUrl = siteConfig.siteUrl;
  const isRootHome = path === "/en" || path === "/ar";
  const enUrl = isRootHome ? `${baseUrl}/en` : `${baseUrl}${path}?lang=en`;
  const arUrl = isRootHome ? `${baseUrl}/ar` : `${baseUrl}${path}?lang=ar`;
  const canonicalUrl = locale === "ar" ? arUrl : enUrl;
  const ogImage = locale === "ar" ? `${baseUrl}${siteConfig.media.ogAr}` : `${baseUrl}${siteConfig.media.ogEn}`;

  return {
    title: {
      absolute: title,
    },
    description,
    alternates: {
      canonical: canonicalUrl,
      languages: {
        en: enUrl,
        ar: arUrl,
        "x-default": enUrl,
      },
    },
    openGraph: {
      type: "website",
      locale: locale === "ar" ? "ar_EG" : "en_US",
      alternateLocale: [locale === "ar" ? "en_US" : "ar_EG"],
      url: canonicalUrl,
      siteName: "Duetoo",
      title,
      description,
      images: [
        {
          url: ogImage,
          width: 1200,
          height: 630,
          alt:
            locale === "ar"
              ? "Duetoo — واجهة التحكم على الماك وتوصيل تابلت الأندرويد"
              : "Duetoo — macOS Control Center connected to an Android tablet",
        },
      ],
    },
    twitter: {
      card: "summary_large_image",
      title,
      description,
      images: [ogImage],
    },
  };
}
