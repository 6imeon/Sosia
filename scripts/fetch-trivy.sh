#!/bin/bash
# Fetches Trivy, which looks for known weaknesses and secrets (docs/plan/116-a-scan-before-release.md), into
# Vendor/trivy (git-ignored). Nothing of it goes into the app.
#   scripts/fetch-trivy.sh
# Its makers were broken into in March 2026 and a bad 0.69.4 went out, so the checksum is pinned here, not fetched beside
# the program. For a newer one: at least 7 days old, no advisory against it, and its signature checked (plan 116).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="0.77.0"  # Published 2026-12-01 (GitHub release v0.77.0, immutable).
sha256="83a0ed9b360e31c07b9bdfed3dadea01136f83fbe3b7f6f57112b2aa033783c5"
name="trivy_${version}_macOS-ARM64.tar.gz"
url="https://github.com/aquasecurity/trivy/releases/download/v$version/$name"
out="$root/Vendor/trivy"

if [ -x "$out/trivy" ] && [ "$(cat "$out/version" 2>/dev/null)" = "$version $sha256" ]; then exit 0; fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
echo "fetch-trivy: downloading $version"
curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "$work/$name" "$url"
actual="$(shasum -a 256 "$work/$name" | cut -d' ' -f1)"
if [ "$actual" != "$sha256" ]; then
  echo "fetch-trivy: SHA-256 $actual, expected $sha256" >&2
  exit 1
fi
mkdir -p "$out"
tar -xzf "$work/$name" -C "$work" trivy LICENSE
mv "$work/trivy" "$work/LICENSE" "$out/"
echo "$version $sha256" >"$out/version"
echo "fetch-trivy: $version ready in Vendor/trivy"
