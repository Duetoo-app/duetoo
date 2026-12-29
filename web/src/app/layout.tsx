import type { Metadata, Viewport } from "next";
import { headers } from "next/headers";
import {
  Alexandria,
  IBM_Plex_Sans_Arabic,
  Manrope,
} from "next/font/google";
import { siteConfig } from "@/config/site";
import { enDictionary } from "@/content/en";
import { getDirection, type Locale } from "@/lib/utils";
import "./globals.css";

const manrope = Manrope({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-sans",
  display: "swap",
});

const manropeDisplay = Manrope({
  subsets: ["latin"],
  weight: ["700"],
  variable: "--font-display",
  display: "swap",
});

const ibmPlexArabic = IBM_Plex_Sans_Arabic({
  subsets: ["arabic", "latin"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-arabic",
  display: "swap",
});

const alexandria = Alexandria({
  subsets: ["arabic", "latin"],
  weight: ["600", "700"],
  variable: "--font-arabic-display",
  display: "swap",
});

export const viewport: Viewport = {
  themeColor: "#101114",
  colorScheme: "dark",
  width: "device-width",
  initialScale: 1,
};

export const metadata: Metadata = {
  metadataBase: new URL(siteConfig.siteUrl),
  title: {
    default: enDictionary.seo.title,
    template: "%s · duetoo",
  },
  description: enDictionary.seo.description,
  applicationName: "duetoo",
  icons: {
    icon: [
      { url: "/icons/favicon-32.png", sizes: "32x32", type: "image/png" },
      { url: "/brand/mark-only.svg", type: "image/svg+xml" },
    ],
    apple: [
      { url: "/icons/apple-touch-icon.png", sizes: "180x180", type: "image/png" },
    ],
  },
  manifest: "/manifest.webmanifest",
};

export default async function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  const hdrs = await headers();
  const locale: Locale = hdrs.get("x-duetoo-locale") === "ar" ? "ar" : "en";
  const dir = getDirection(locale);

  return (
    <html
      lang={locale}
      dir={dir}
      className={`dark ${manrope.variable} ${manropeDisplay.variable} ${ibmPlexArabic.variable} ${alexandria.variable}`}
      suppressHydrationWarning
    >
      <body
        className={`bg-bg text-cream antialiased ${
          locale === "ar" ? "font-arabic" : "font-sans"
        }`}
      >
        {children}
      </body>
    </html>
  );
}
