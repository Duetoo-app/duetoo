import type { Metadata, Viewport } from "next";
import { IBM_Plex_Sans_Arabic, Plus_Jakarta_Sans } from "next/font/google";
import { siteConfig } from "@/config/site";
import { enDictionary } from "@/content/en";
import "./globals.css";

const plusJakarta = Plus_Jakarta_Sans({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-sans",
  display: "swap",
});

const ibmPlexArabic = IBM_Plex_Sans_Arabic({
  subsets: ["arabic", "latin"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-arabic",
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
    icon: "/brand/mark-only.svg",
    apple: "/brand/app-icon-1024.png",
  },
  alternates: {
    languages: {
      en: "/en",
      ar: "/ar",
    },
  },
  openGraph: {
    type: "website",
    siteName: "duetoo",
    title: enDictionary.seo.ogTitle,
    description: enDictionary.seo.ogDescription,
    images: [
      {
        url: "/brand/static-lockup-on-background.png",
        width: 1160,
        height: 400,
        alt: "duetoo — macOS and Android tablet display link",
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    title: enDictionary.seo.ogTitle,
    description: enDictionary.seo.ogDescription,
    images: ["/brand/static-lockup-on-background.png"],
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="en"
      className={`dark ${plusJakarta.variable} ${ibmPlexArabic.variable}`}
      suppressHydrationWarning
    >
      <body className="bg-[#101114] text-[#F4F1EA] font-sans antialiased">
        {children}
      </body>
    </html>
  );
}
