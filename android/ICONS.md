# Android App Icons

All launcher and home brand art is **derived** from `brand/source/` (Claude identity pack). Do not redraw.

```bash
python3 brand/derive.py
python3 brand/verify_assets.py
```

## Generated outputs

| Asset | Location | Notes |
|---|---|---|
| Home lockup (PNG densities) | `app/src/main/res/drawable-{mdpi…xxxhdpi}/ic_lockup.png` | Full horizontal lockup from `static-lockup-transparent.svg` |
| Home animation | `app/src/main/res/raw/brand_lockup_anim.gif` | Exact copy of `brand/source/animation.gif`; plays once on home open |
| Launcher foreground | `app/src/main/res/drawable/ic_launcher_foreground.png` | Mark-only, adaptive safe zone |
| Adaptive / round | `mipmap-anydpi-v26/ic_launcher.xml`, `ic_launcher_round.xml` | Background `@color/ink` (`#101114`) |

Mark-only intermediate SVG: `brand/derived/mark-only.svg` (wordmark group cut; gradients unchanged).

## Rules

- No recoloring gradient stops.
- No hand-edited VectorDrawable replacements for the lockup.
- After changing `brand/source/`, re-run derive + verify before committing platform assets.
