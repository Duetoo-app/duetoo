# Duetoo identity source of truth

Immutable Claude-delivered identity pack. Do not edit these files.

All platform assets must be **derived** from these inputs via `brand/derive.py`
(cut, scale, convert only — no redrawing or recoloring).

Verify with `python3 brand/verify_assets.py`.

## Home intro playback

The delivered `animation.gif` is a **loop**: it holds on the connected lockup,
then returns to the separated start. On Android home we play frames `0..84`
only (through the connected hold) and settle on the static lockup.

Stop frame is derived by `brand/analyze_animation_stop.py` (see
`brand/derived/animation-playback.json`) — do not hand-pick it.
