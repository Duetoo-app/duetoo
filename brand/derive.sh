#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 brand/derive.py
python3 brand/analyze_animation_stop.py
python3 brand/verify_assets.py
