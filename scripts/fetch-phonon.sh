#!/bin/bash
# Fetches Phonon 31m as a Core ML bundle for the in-process voice (docs/plan/04-speaking-and-audio.md), from the
# xn-ptts v0.8.4 release (2026-12-09), and checks its SHA-256. Model files are never committed.
# Sosia's own voices aren't in it: the app puts them in voices/ itself (plan 45).
#   -> ~/Library/Application Support/Sosia/Models/phonon-31m-en-coreml/
# Core ML compiles the models beside themselves on first load, so the folder must stay writable.
#   scripts/fetch-phonon.sh
#   scripts/fetch-phonon.sh --verify       # check only; no network
set -euo pipefail

version="v0.8.4"
url="https://github.com/gradium-ai/xn-ptts/releases/download/$version/phonon-31m-en-coreml.zip"
expected="843f9b39bed2068861777b121f12b9a233c2595d0175317ed2f12c55ea78217f"
support_dir="${SOSIA_MODELS_DIR:-$HOME/Library/Application Support/Sosia/Models}"
target="$support_dir/phonon-31m-en-coreml"
stamp="$target/.sosia-sha256"

if [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$expected" ] && [ -f "$target/bundle.json" ]; then
  echo "fetch-phonon: Phonon 31m ($version) is in place." >&2
  exit 0
fi
if [ "${1:-}" = "--verify" ]; then
  echo "fetch-phonon: missing or out of date: $target" >&2
  exit 1
fi

# Downloaded and checked in a private temporary folder, then moved into place whole: a failed download never leaves
# a partial model behind.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
echo "fetch-phonon: downloading Phonon 31m ($version, about 94 MB)" >&2
curl --fail --location --silent --show-error --proto '=https' --output "$work/model.zip" "$url"
actual="$(shasum -a 256 "$work/model.zip" | cut -d' ' -f1)"
if [ "$actual" != "$expected" ]; then
  echo "fetch-phonon: SHA-256 $actual, expected $expected" >&2
  exit 1
fi
unzip -q "$work/model.zip" -d "$work/unzipped"
folder="$(find "$work/unzipped" -name bundle.json -maxdepth 3 -print -quit | xargs -0 dirname 2>/dev/null || true)"
if [ -z "$folder" ] || [ ! -f "$folder/bundle.json" ]; then
  echo "fetch-phonon: no bundle.json in the download" >&2
  exit 1
fi
echo "$expected" >"$folder/.sosia-sha256"
mkdir -p "$support_dir"
rm -rf "$target"
mv "$folder" "$target"
echo "fetch-phonon: Phonon 31m ($version) is in $target" >&2
