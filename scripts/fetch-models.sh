#!/bin/bash
# Fetches the speech models listed in Sources/Base/SpeechModels/Models/manifest.json and checks every SHA-256
# (docs/plan/03-listening.md). Model files are never committed.
#   bundle files  -> Sources/Base/SpeechModels/Models/            (built into the app)
#   support files -> ~/Library/Application Support/Sosia/Models/
# A file already there with the right hash is kept; one with the wrong hash is reported (delete it and run again). A missing file is copied from Spark's folder when it is there
# (the same files, checked by hash), otherwise downloaded over https from its pinned commit.
#   scripts/fetch-models.sh
#   scripts/fetch-models.sh --verify                     # check only; no copying or network
#   SOSIA_SPARK_MODELS=/path/to/.models/speech scripts/fetch-models.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest="$root/Sources/Base/SpeechModels/Models/manifest.json"
bundle_dir="$root/Sources/Base/SpeechModels/Models"
support_dir="${SOSIA_MODELS_DIR:-$HOME/Library/Application Support/Sosia/Models}"
spark="${SOSIA_SPARK_MODELS:-$HOME/Downloads/Spark/backend/.models/speech}"
verify_only=false
[ "${1:-}" = "--verify" ] && verify_only=true

field() { plutil -extract "files.$1.$2" raw "$manifest"; }
hash_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# New files are made in a private temporary folder, checked, then moved into place: a failed or interrupted copy
# never leaves a partial model where the build or git would pick it up.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failed=0
index=0
while path="$(field "$index" path 2>/dev/null)"; do
  place="$(field "$index" place)"
  expected="$(field "$index" sha256)"
  url="$(field "$index" url)"
  index=$((index + 1))
  if [ "$place" = "bundle" ]; then file="$bundle_dir/$path"; else file="$support_dir/$path"; fi

  if [ -f "$file" ]; then
    actual="$(hash_of "$file")"
    if [ "$actual" != "$expected" ]; then
      echo "fetch-models: $path has SHA-256 $actual, expected $expected" >&2
      failed=1
    fi
    continue
  fi
  if $verify_only; then
    echo "fetch-models: missing $path" >&2
    failed=1
    continue
  fi

  name="$(basename "$path")"
  staged="$work/$name"
  copied=false
  for candidate in "$spark/$name" "$spark/parakeet/$name"; do
    if [ -f "$candidate" ] && [ "$(hash_of "$candidate")" = "$expected" ]; then
      echo "fetch-models: $path (copied from Spark)" >&2
      cp "$candidate" "$staged"
      copied=true
      break
    fi
  done
  if ! $copied; then
    echo "fetch-models: $path (downloading)" >&2
    # --proto =https: no downgrade on redirect (Hugging Face redirects to its CDN).
    if ! curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "$staged" "$url"; then
      echo "fetch-models: $path could not be downloaded" >&2
      failed=1
      continue
    fi
  fi
  actual="$(hash_of "$staged")"
  if [ "$actual" != "$expected" ]; then
    echo "fetch-models: $path has SHA-256 $actual, expected $expected; not kept" >&2
    rm -f "$staged"
    failed=1
    continue
  fi
  mkdir -p "$(dirname "$file")"
  mv "$staged" "$file"
done

[ "$index" -gt 0 ] || { echo "fetch-models: no files in $manifest" >&2; exit 1; }
[ "$failed" -eq 0 ] || exit 1
echo "fetch-models: all $index files match the manifest" >&2
