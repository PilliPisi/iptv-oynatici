#!/usr/bin/env bash
# Kullanım: bash tools/prepare.sh android|windows|macos
# Flutter'ın standart platform klasörlerini üretir ve gerekli ayarları yapar.
set -euo pipefail

PLATFORM="$1"

flutter create --org com.beyazit --project-name iptv_oynatici --platforms="$PLATFORM" _scaffold
rm -rf "$PLATFORM"
mv "_scaffold/$PLATFORM" "$PLATFORM"
rm -rf _scaffold

case "$PLATFORM" in
  android) python3 tools/patch_android.py ;;
  macos)   python3 tools/patch_macos.py ;;
esac
