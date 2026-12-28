# duetoo Web (`web/`) — Architecture, Operations & Launch Spec

Self-contained bilingual (**Arabic RTL** `/ar` + **English LTR** `/en`) Next.js App Router site for **duetoo**, completely isolated from `macos/` (SwiftPM) and `android/` (Gradle).

## Directory Overview

- `src/config/site.ts` — Single source of truth for pricing (`Standard $29` / `$15`/yr optional renewal, `Pro $59` / `$25`/yr optional renewal, `Pro Founder $19` for first 100), native OS targets (`macOS 14.0+`, `Android 8.0+ / minSdk 26`), studio media clips, tested tablet matrix, signing status, checkout mode, and multi-country personal payment links. Structured as CMS-ready data objects so a future admin dashboard can feed them directly without changing UI components.
- `src/config/theme.ts` — Design tokens (`#101114` ink canvas, `#1A1B1F` / `#17191E` card surfaces, `#F4F1EA` → `#E7A15A` cream-to-copper gradient).
- `src/content/{types,en,ar}.ts` — Type-synced bilingual dictionaries (TypeScript fails the build if `ar.ts` and `en.ts` ever drift out of sync).
- `public/brand/` — Official derived & source brand SVGs/PNGs from `../brand/` (`static-lockup-transparent.svg`, `lockup-tight.svg` with the interlocking `oo`, `mark-only.svg`, `mark-only-mono.svg`) plus optimized studio clips in `public/brand/media/`.

---

## 1. Personal Founder Payment Flow (`waitlist` → `manual` → `mor`, Zero Company Papers Needed)

Designed for an individual founder validating demand across **Egypt, Saudi Arabia / Gulf, and Worldwide** without needing an LLC or commercial registration:

- **Stage A — `waitlist` (Default pre-checkout):**
  - `NEXT_PUBLIC_CHECKOUT_MODE=waitlist`
  - Captures buyer email + Android tablet family via `POST /api/waitlist`.
- **Stage B — `manual` (Multi-Country Personal & P2P Checkout):**
  - `NEXT_PUBLIC_CHECKOUT_MODE=manual`
  - Configure any combination of personal payment channels (unset variables hide automatically):
    - **Egypt (`InstaPay`):** `NEXT_PUBLIC_INSTAPAY_ADDRESS=yourname@instapay` (renders 1-click Copy IPA button; optional `NEXT_PUBLIC_FOUNDER_PRICE_EGP=600 EGP` and `NEXT_PUBLIC_INSTAPAY_URL`).
    - **Gulf / KSA / Global Cards & Apple Pay (`STC Pay Card` / Visa / Mastercard):** `NEXT_PUBLIC_CHECKOUT_URL=https://...` (hosted link on a Personal **Lemon Squeezy** or **Gumroad** account — buyers in Saudi Arabia can pay directly with Apple Pay or their STC Pay digital Visa/mada card, and payouts go to your personal Egyptian bank IBAN / Payoneer).
    - **PayPal Personal:** `NEXT_PUBLIC_PAYPAL_URL=https://paypal.me/...`
    - **WhatsApp Receipt & Local Transfer Delivery:** `NEXT_PUBLIC_WHATSAPP_NUMBER=201XXXXXXXXX` (pre-filled order message to send receipt and receive a personal Mac License Key in `<1 hour`).
- **Stage C — `mor` (Automated Personal Merchant of Record):**
  - `NEXT_PUBLIC_CHECKOUT_MODE=mor` + `NEXT_PUBLIC_CHECKOUT_URL=https://...`

---

## 2. License Protection & `$0/month` Production Monitoring Roadmap

To prevent `.dmg` / `.apk` sharing while keeping `duetoo` 100% offline-capable and compatible with non-GMS Huawei MatePad tablets:

1. **Free Android Receiver APK + Hardware-Bound macOS Host License:**
   - The Android APK remains free on Google Play and as a direct APK (eliminating APK piracy and supporting unlimited personal tablets).
   - `Duetoo.app` on macOS activates once against a lightweight license endpoint (Lemon Squeezy License API or a `$0/month` **Cloudflare Worker + D1 SQLite** table) using `(license_key, IOPlatformUUID)` capped at **2 active Macs per key** (with an in-app *Deactivate this Mac* action).
   - Activation returns an **`Ed25519`-signed offline certificate** stored in `macOS Keychain` and verified locally via the public key in `DuetooCore` — zero internet needed after activation.
2. **Production Crash & Session Diagnostics (`Sentry Free Developer Tier` — `$0/month`):**
   - Use **`sentry-cocoa`** (native SwiftPM package in `macos/Package.swift`) and **`sentry-android`** (100% Google-Play-Services-free, working identically on Huawei MatePad HarmonyOS).
   - Free tier includes **5,000 error/crash events/month** + **Release/Session Health** (`transport: usb|wifi`, `tablet_model`, `codec`, `macos_version`, `android_api`).
   - Attach an in-memory **100-event ring buffer of protocol breadcrumbs** (redacted of IPs, filenames, and screen pixels) plus a 1-click **"Send Diagnostics"** menu item on macOS for non-crash latency/router troubleshooting.

---

## 3. Regenerating Studio Videos from Real `Duetoo` Product Screenshots

AI text-to-video models hallucinate screen UI (`"Dustoo"` / gibberish menus) when generating from text prompts alone. To produce studio videos showing the **exact real `Duetoo` UI**:

1. **Capture 3 real screenshots from your running build:**
   - **Mac Control Center (`Displays` & `Devices`):** `Cmd + Shift + 4` then `Space` on `Duetoo Control Center`.
   - **Mac Reverse Cast Floating Window:** `Cmd + Shift + 4` on `Duetoo — MatePad 11` (`CastViewerWindowController`) over a clean dark macOS wallpaper.
   - **Android Tablet (`MatePad 11`):** `adb exec-out screencap -p > Design&Branding/real-tablet.png`.
2. **Composite real screenshots onto studio start/end keyframes (`first_frame.png` & `last_frame.png`):**
   - Place the real screenshots onto the MacBook and Tablet screen perspectives in `Design&Branding/` so every label, font, and the interlocking-`oo` logo is 100% authentic.
3. **Generate motion without UI hallucination:**
   - **Option A (Veo / Gemini First-and-Last-Frame Video):** Upload `first_frame.png` as Start Frame and `last_frame.png` as End Frame in Google Veo / Gemini Flow (or via `gemini-api`), prompting *only* subtle camera dolly / hand trackpad motion while keeping screen contents locked to the reference frames.
   - **Option B (Direct 60fps Screen Studio / Remotion Composite):** Record a real 8-second screen capture on macOS + Android (`adb shell screenrecord`) and composite both 60fps feeds onto the studio desk frame with `ffmpeg` — zero AI distortion on UI text.
4. **Drop final `.mp4` into `web/public/brand/media/`** (or set `NEXT_PUBLIC_DEMO_VIDEO_URL`).

---

## 4. Flipping `signingStatus`, Sold Counter & Deploying on Vercel

- **Apple Notarization badge:** Flip `NEXT_PUBLIC_SIGNING_STATUS` from `unsigned_beta` → `notarized` once Developer ID notarization is active.
- **Founder sold counter (`0..100`):** Set `NEXT_PUBLIC_FOUNDER_SOLD_COUNT` (`0` displays *"Limited to the first 100 founder licenses"*).
- **SEO Guides (`src/app/(site)/guides/`):** Add articles under `src/app/(site)/guides/<slug>/page.tsx`.
- **Vercel Deployment:** Import `Duetoo-app/duetoo`, set **Root Directory = `web`**, add env vars from `web/.env.example`, and deploy.
