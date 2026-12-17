#!/bin/bash
# Fetches ONNX Runtime and wraps it for SwiftPM (docs/plan/03-listening.md, docs/research/listening.md §3).
# The official macOS arm64 release, checked against its pinned SHA-256, becomes Vendor/onnxruntime.xcframework
# (git-ignored), which Package.swift uses as a binary target. Run it once after cloning.
#   scripts/fetch-onnxruntime.sh
#   SOSIA_ORT_TARBALL=/path/to/onnxruntime-osx-arm64-1.32.0.tgz scripts/fetch-onnxruntime.sh   # no download
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="1.32.0"  # Published 2026-11-13 (GitHub release v1.32.0).
sha256="8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043"
name="onnxruntime-osx-arm64-$version"
url="https://github.com/microsoft/onnxruntime/releases/download/v$version/$name.tgz"
out="$root/Vendor/onnxruntime.xcframework"
stamp="$root/Vendor/onnxruntime.version"
# Bumped when the wrapper's layout changes, so an older wrapper is rebuilt.
layout="2"

if [ -d "$out" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$version layout $layout" ]; then
  echo "fetch-onnxruntime: $version already in Vendor/"
  exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [ -n "${SOSIA_ORT_TARBALL:-}" ]; then
  cp "$SOSIA_ORT_TARBALL" "$work/ort.tgz"
else
  echo "fetch-onnxruntime: downloading $version"
  curl --fail --silent --show-error --location --proto '=https' --retry 3 --output "$work/ort.tgz" "$url"
fi
actual="$(shasum -a 256 "$work/ort.tgz" | cut -d' ' -f1)"
if [ "$actual" != "$sha256" ]; then
  echo "fetch-onnxruntime: SHA-256 $actual, expected $sha256" >&2
  exit 1
fi

tar -xzf "$work/ort.tgz" -C "$work"
release="$work/$name"
# The headers sit in Headers/onnxruntime/, not loose in Headers/: SwiftPM copies every binary target's headers
# into one include folder, and another package's loose module.modulemap (PhononCore's) would collide with ours.
# Clang still finds the module map in a folder named after the module.
mkdir -p "$work/lib" "$work/Headers/onnxruntime"
cp "$release/lib/libonnxruntime.$version.dylib" "$work/lib/libonnxruntime.dylib"
install_name_tool -id @rpath/libonnxruntime.dylib "$work/lib/libonnxruntime.dylib" 2>/dev/null
# install_name_tool breaks the linker's ad hoc signature; an arm64 library must be signed to load.
codesign --force --sign - "$work/lib/libonnxruntime.dylib" 2>/dev/null
# Every header: onnxruntime_c_api.h includes its neighbours.
cp "$release"/include/onnxruntime_*.h "$release"/include/*.inc "$release/include/coreml_provider_factory.h" \
  "$work/Headers/onnxruntime/"
cat >"$work/Headers/onnxruntime/module.modulemap" <<'EOF'
module onnxruntime {
  header "onnxruntime_c_api.h"
  export *
}
EOF

rm -rf "$out"
mkdir -p "$root/Vendor"
xcodebuild -create-xcframework -library "$work/lib/libonnxruntime.dylib" -headers "$work/Headers" -output "$out" \
  >/dev/null
# The licence and notices travel with the library (MIT).
mkdir -p "$root/Vendor/onnxruntime-licences"
cp "$release/LICENSE" "$release/ThirdPartyNotices.txt" "$root/Vendor/onnxruntime-licences/"
echo "$version layout $layout" >"$stamp"
echo "fetch-onnxruntime: $version ready in Vendor/onnxruntime.xcframework"
