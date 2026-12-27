#!/bin/bash
# Builds, assembles and signs build/Sosia.app. See docs/plan/01-foundation.md.
#   scripts/build-app.sh            release build
#   SOSIA_CONFIG=debug scripts/build-app.sh
#   SOSIA_CONFIG=quick scripts/build-app.sh       optimised, but file by file: 7 s after an edit, not 60 (plan 100)
#   SOSIA_SIGN_IDENTITY="name" scripts/build-app.sh
#   SOSIA_APP_FOLDER=name scripts/build-app.sh    into build/name/Sosia.app
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
config="${SOSIA_CONFIG:-release}"

echo "==> swift build ($config)"
flags=(-c "$config")
# Its own folder: the same one with other flags would be built again from nothing each time.
if [ "$config" = quick ]; then flags=(-c debug --scratch-path .build/quick -Xswiftc -O); fi
swift build "${flags[@]}" --product Sosia
bin="$(swift build "${flags[@]}" --show-bin-path)"

# The scorecard's copy goes beside the real one (plan 66).
app="$root/build/${SOSIA_APP_FOLDER:+$SOSIA_APP_FOLDER/}Sosia.app"
echo "==> assembling $app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin/Sosia" "$app/Contents/MacOS/Sosia"
cp Resources/app/Info.plist "$app/Contents/Info.plist"

# The app icon (plan 12): Assets.car for macOS 26 and later, AppIcon.icns beside it. They are compiled from the Icon
# Composer source by scripts/compile-icon.sh, which needs Xcode, and committed, so no build needs Xcode for them.
# A stale copy still goes in, with a warning; the build never stops for the icon.
icon_built=Resources/app/AppIcon-built
if [ -f "$icon_built/Assets.car" ] && [ -f "$icon_built/AppIcon.icns" ]; then
  cp "$icon_built/Assets.car" "$icon_built/AppIcon.icns" "$app/Contents/Resources/"
  if ! scripts/compile-icon.sh --check; then
    echo "warning: Resources/app/AppIcon.icon changed since the icon was compiled; the app has the old icon." >&2
    echo "warning: run scripts/compile-icon.sh on a Mac with Xcode and commit $icon_built." >&2
  fi
else
  echo "warning: no compiled icon in $icon_built (scripts/compile-icon.sh); the app keeps the plain icon" >&2
fi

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
# SwiftPM links ONNX Runtime as @rpath/libonnxruntime.dylib with only @loader_path to look in; the app keeps it in
# Contents/Frameworks. Before signing: changing the binary afterwards would break its signature.
# @loader_path goes: with library validation off, a dylib dropped next to the binary must not load first.
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/Sosia"
if otool -l "$app/Contents/MacOS/Sosia" | grep -q "path @loader_path "; then
  install_name_tool -delete_rpath @loader_path "$app/Contents/MacOS/Sosia"
fi

# The table for debuggers names every source file by its path on this Mac: not for a copy that is given out (plan 78).
# The names of private symbols go too: 26 MB between the two (plan 100). A copy with them all stays beside, for crash
# reports.
if [ -n "${SOSIA_STRIP:-}" ]; then
  cp "$app/Contents/MacOS/Sosia" "$(dirname "$app")/Sosia-with-symbols"
  strip -Sx "$app/Contents/MacOS/Sosia"
  for lib in "$app"/Contents/Frameworks/*.dylib; do strip -x "$lib"; done
fi

# Licences and credits for what the app carries (plan 03).
mkdir -p "$app/Contents/Resources/Licences"
cp Resources/app/ThirdPartyNotices.md "$app/Contents/Resources/Licences/"
cp LICENSE "$app/Contents/Resources/Licences/Sosia.txt"
cp Resources/app/Licences/*.txt "$app/Contents/Resources/Licences/"
if [ -d Vendor/onnxruntime-licences ]; then
  cp Vendor/onnxruntime-licences/* "$app/Contents/Resources/Licences/"
fi

build_number="$(git rev-parse --short HEAD 2>/dev/null || echo dev)"
if [ -n "$(git status --porcelain 2>/dev/null || true)" ]; then build_number="$build_number-dirty"; fi
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build_number" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" >/dev/null

# Pick the signing identity. A stable identity keeps the permissions across rebuilds; ad hoc loses them.
identity=""
# Not `-v`: a self-signed certificate reads CSSMERR_TP_NOT_TRUSTED even when set to Always Trust. Permissions
# key on the certificate's hash, not its trust, so it still keeps them. Expired or revoked ones are skipped.
identities="$(security find-identity -p codesigning 2>/dev/null | grep -vE 'EXPIRED|REVOKED' || true)"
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
