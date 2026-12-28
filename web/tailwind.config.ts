import type { Config } from "tailwindcss";

const config: Config = {
  darkMode: "class",
  content: [
    "./src/pages/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/components/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/app/**/*.{js,ts,jsx,tsx,mdx}",
  ],
  theme: {
    extend: {
      colors: {
        canvas: "#101114",
        surface: {
          DEFAULT: "#1A1B1F",
          elevated: "#202227",
          subtle: "#15161A",
        },
        brand: {
          cream: "#F4F1EA",
          sand: "#F0C88C",
          copper: "#E7A15A",
          bronze: "#D4843E",
        },
        muted: {
          DEFAULT: "#A7A6A3",
          subtle: "#6E6E73",
        },
      },
      fontFamily: {
        sans: ["var(--font-sans)", "system-ui", "sans-serif"],
        arabic: ["var(--font-arabic)", "var(--font-sans)", "system-ui", "sans-serif"],
      },
      backgroundImage: {
        "copper-gradient": "linear-gradient(135deg, #F4F1EA 0%, #F0C88C 42%, #E7A15A 100%)",
        "copper-cta": "linear-gradient(135deg, #F4F1EA 0%, #E7A15A 100%)",
        "ambient-copper":
          "radial-gradient(60% 50% at 50% 0%, rgba(231, 161, 90, 0.12) 0%, rgba(16, 17, 20, 0) 100%)",
      },
      boxShadow: {
        hairline: "0 0 0 1px rgba(244, 241, 234, 0.08)",
        "copper-glow": "0 12px 36px -12px rgba(231, 161, 90, 0.28)",
        card: "0 20px 50px -24px rgba(0, 0, 0, 0.65)",
      },
    },
  },
  plugins: [],
};

export default config;
