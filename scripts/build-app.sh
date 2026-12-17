#!/bin/bash
# Builds, assembles and signs build/Sosia.app. See docs/plan/01-foundation.md.
#   scripts/build-app.sh            release build
#   SOSIA_CONFIG=debug scripts/build-app.sh
#   SOSIA_SIGN_IDENTITY="name" scripts/build-app.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
config="${SOSIA_CONFIG:-release}"

echo "==> swift build -c $config"
swift build -c "$config" --product Sosia
bin="$(swift build -c "$config" --show-bin-path)"

app="$root/build/Sosia.app"
echo "==> assembling $app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin/Sosia" "$app/Contents/MacOS/Sosia"
cp Resources/app/Info.plist "$app/Contents/Info.plist"

# Bundle.module only finds resource bundles in Contents/Resources.
shopt -s nullglob
for bundle in "$bin"/*.bundle; do
  cp -R "$bundle" "$app/Contents/Resources/"
done
# Dynamic libraries (ONNX Runtime, from plan 03).
for lib in "$bin"/*.dylib; do
  cp "$lib" "$app/Contents/Frameworks/"
done
for fw in "$bin"/PackageFrameworks/*.framework "$bin"/*.framework; do
  cp -R "$fw" "$app/Contents/Frameworks/"
done
shopt -u nullglob

build_number="$(git rev-parse --short HEAD 2>/dev/null || echo dev)"
if [ -n "$(git status --porcelain 2>/dev/null || true)" ]; then build_number="$build_number-dirty"; fi
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build_number" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" >/dev/null

# Pick the signing identity. A stable identity keeps the permissions across rebuilds; ad hoc loses them.
identity=""
identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
if [ -n "${SOSIA_SIGN_IDENTITY:-}" ]; then
  # An identity asked for by name must exist; never fall back from it.
  if ! grep -qF "\"$SOSIA_SIGN_IDENTITY\"" <<<"$identities"; then
    echo "error: signing identity \"$SOSIA_SIGN_IDENTITY\" not found" >&2
    exit 1
  fi
  identity="$SOSIA_SIGN_IDENTITY"
else
  for candidate in "Sosia Development" "Sosia Local Signing"; do
    if grep -qF "\"$candidate\"" <<<"$identities"; then
      identity="$candidate"
      break
    fi
  done
fi
if [ -z "$identity" ]; then
  echo "!!! No signing identity found: signing ad hoc. macOS will forget Sosia's permissions on every rebuild." >&2
  echo "!!! Create a \"Sosia Development\" code-signing certificate (docs/research/app-shell.md §2)." >&2
  identity="-"
fi

echo "==> signing with: $identity"
sign() { codesign --force --timestamp=none --options runtime --sign "$identity" "$@"; }
# Inside out: libraries and frameworks first, then the app with its entitlements.
find "$app/Contents/Frameworks" -depth 1 \( -name '*.dylib' -o -name '*.framework' \) -print0 |
  while IFS= read -r -d '' item; do sign "$item"; done
sign --entitlements Resources/app/Sosia.entitlements "$app"

codesign --verify --strict --deep "$app"
echo "==> designated requirement:"
codesign -d -r- "$app" 2>&1 | sed -n 's/^#* *designated => /  /p'
echo "==> built $app ($build_number)"
