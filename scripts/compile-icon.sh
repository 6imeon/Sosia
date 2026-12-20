#!/bin/bash
# Compiles the app icon from its Icon Composer source (plan 12) and keeps the result in the repo, so a Mac without
# Xcode still builds Sosia with its icon. actool, which does the compiling, comes only with Xcode.
#   scripts/compile-icon.sh           compile into Resources/app/AppIcon-built/ (commit the result)
#   scripts/compile-icon.sh --check   exit 0 if the committed icon matches its source, 1 if not
# Run it, and commit Resources/app/AppIcon-built/, after any change to Resources/app/AppIcon.icon.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
source_dir="Resources/app/AppIcon.icon"
built="Resources/app/AppIcon-built"

# One hash for every file of the source, by relative path, so it is the same on every Mac.
source_hash() {
  find "$source_dir" -type f ! -name .DS_Store -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 |
    shasum -a 256 | cut -d' ' -f1
}

if [ "${1:-}" = "--check" ]; then
  [ -f "$built/Assets.car" ] && [ -f "$built/AppIcon.icns" ] &&
    [ "$(cat "$built/source.sha256" 2>/dev/null)" = "$(source_hash)" ]
  exit
fi

if ! xcrun --find actool >/dev/null 2>&1; then
  echo "compile-icon: actool not found; it comes with Xcode" >&2
  exit 1
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
if ! xcrun actool "$source_dir" --compile "$work" --platform macosx --minimum-deployment-target 26.0 \
  --app-icon AppIcon --output-partial-info-plist "$work/partial.plist" >"$work/actool.log" 2>&1 \
  || [ ! -f "$work/Assets.car" ] || [ ! -f "$work/AppIcon.icns" ]; then
  cat "$work/actool.log" >&2
  echo "compile-icon: actool could not compile the icon" >&2
  exit 1
fi
mkdir -p "$built"
cp "$work/Assets.car" "$work/AppIcon.icns" "$built/"
source_hash >"$built/source.sha256"
echo "compile-icon: compiled into $built; commit it"
