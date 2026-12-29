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
        bg: "var(--duetoo-bg)",
        surface: {
          DEFAULT: "var(--duetoo-surface)",
          elevated: "var(--duetoo-elevated)",
          subtle: "var(--duetoo-surface-subtle)",
        },
        elevated: "var(--duetoo-elevated)",
        cream: "var(--duetoo-cream)",
        brand: {
          cream: "var(--duetoo-cream)",
          sand: "var(--duetoo-sand)",
          copper: "var(--duetoo-copper)",
          bronze: "var(--duetoo-bronze)",
        },
        cta: {
          DEFAULT: "var(--duetoo-cta)",
          text: "var(--duetoo-cta-text)",
        },
        info: "var(--duetoo-info)",
        success: "var(--duetoo-success)",
        muted: {
          DEFAULT: "var(--duetoo-secondary)",
          subtle: "var(--duetoo-muted)",
        },
        ink: {
          DEFAULT: "var(--duetoo-light-text)",
          secondary: "var(--duetoo-light-secondary)",
          copper: "var(--duetoo-copper-on-light)",
        },
        // Keep canvas alias used across the app
        canvas: "var(--duetoo-bg)",
      },
      fontFamily: {
        sans: ["var(--font-sans)", "system-ui", "sans-serif"],
        display: ["var(--font-display)", "var(--font-sans)", "system-ui", "sans-serif"],
        arabic: ["var(--font-arabic)", "var(--font-sans)", "system-ui", "sans-serif"],
        "arabic-display": [
          "var(--font-arabic-display)",
          "var(--font-arabic)",
          "system-ui",
          "sans-serif",
        ],
      },
      fontSize: {
        "body-min": ["0.84375rem", { lineHeight: "1.5" }], // 13.5px
      },
      backgroundImage: {
        "copper-gradient":
          "linear-gradient(135deg, var(--duetoo-cream) 0%, var(--duetoo-sand) 42%, var(--duetoo-copper) 100%)",
        "copper-cta": "var(--duetoo-copper)",
        "ambient-copper":
          "radial-gradient(60% 50% at 50% 0%, rgba(231, 161, 90, 0.12) 0%, rgba(16, 17, 20, 0) 100%)",
        "arc-line":
          "linear-gradient(90deg, var(--duetoo-cream) 0%, var(--duetoo-sand) 45%, var(--duetoo-copper) 100%)",
      },
      boxShadow: {
        hairline: "0 0 0 1px rgba(244, 241, 234, 0.08)",
        "copper-glow": "0 12px 36px -12px rgba(231, 161, 90, 0.28)",
        card: "0 20px 50px -24px rgba(0, 0, 0, 0.65)",
        "pro-glow": "inset 0 1px 0 0 rgba(231, 161, 90, 0.35), 0 20px 50px -24px rgba(0, 0, 0, 0.65)",
      },
    },
  },
  plugins: [],
};

export default config;
