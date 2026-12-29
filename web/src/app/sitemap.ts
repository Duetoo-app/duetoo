import type { MetadataRoute } from "next";
import { siteConfig } from "@/config/site";

export default function sitemap(): MetadataRoute.Sitemap {
  const baseUrl = siteConfig.siteUrl.replace(/\/$/, "");
  const now = new Date();

  const entries: MetadataRoute.Sitemap = [
    {
      url: `${baseUrl}/en`,
      lastModified: now,
      changeFrequency: "weekly",
      priority: 1,
      alternates: {
        languages: {
          en: `${baseUrl}/en`,
          ar: `${baseUrl}/ar`,
          "x-default": `${baseUrl}/en`,
        },
      },
    },
    {
      url: `${baseUrl}/ar`,
      lastModified: now,
      changeFrequency: "weekly",
      priority: 1,
      alternates: {
        languages: {
          en: `${baseUrl}/en`,
          ar: `${baseUrl}/ar`,
          "x-default": `${baseUrl}/en`,
        },
      },
    },
    ...["/beta", "/guides", "/privacy", "/terms"].flatMap((path) => [
      {
        url: `${baseUrl}${path}?lang=en`,
        lastModified: now,
        changeFrequency: "monthly" as const,
        priority: path === "/beta" ? 0.8 : 0.5,
        alternates: {
          languages: {
            en: `${baseUrl}${path}?lang=en`,
            ar: `${baseUrl}${path}?lang=ar`,
            "x-default": `${baseUrl}${path}?lang=en`,
          },
        },
      },
      {
        url: `${baseUrl}${path}?lang=ar`,
        lastModified: now,
        changeFrequency: "monthly" as const,
        priority: path === "/beta" ? 0.8 : 0.5,
        alternates: {
          languages: {
            en: `${baseUrl}${path}?lang=en`,
            ar: `${baseUrl}${path}?lang=ar`,
            "x-default": `${baseUrl}${path}?lang=en`,
          },
        },
      },
    ]),
  ];

  return entries;
}
