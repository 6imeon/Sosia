#!/bin/bash
# Makes the disk image people download (docs/plan/78-a-download-anyone-can-open.md). It uploads nothing.
#   scripts/release.sh           -> build/release/Sosia-<version>-beta.dmg and its .sha256
#   scripts/release.sh --try     the same from an unsaved tree, for trying out; never give that one out
# The app is signed with the owner's own certificate, not Apple's, so macOS blocks the first opening until the person
# presses Open Anyway. The image has a note that says how.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
trying=false
[ "${1:-}" = "--try" ] && trying=true
stop() { echo "release: $1" >&2; exit 1; }

if ! $trying && [ -n "$(git status --porcelain)" ]; then stop "there are changes that aren't committed"; fi
# Known weaknesses and secrets first (plan 116): a copy to try is only for the owner, so it isn't held up.
if ! $trying; then scripts/scan.sh || stop "the scan found something, or couldn't run"; fi

SOSIA_CONFIG=release SOSIA_STRIP=1 SOSIA_APP_FOLDER=release scripts/build-app.sh
out="$root/build/release"
app="$out/Sosia.app"

# Ad hoc signing, or another certificate, would lose everybody's permissions at each new version.
# (No `grep -q` after a pipe here: it stops reading at once, and `pipefail` then takes the match for a failure.)
[ -n "$(codesign -dvv "$app" 2>&1 | grep '^Authority=Sosia Development$')" ] || stop "not signed with Sosia Development"
codesign --verify --strict --deep "$app"
[ "$(lipo -archs "$app/Contents/MacOS/Sosia")" = arm64 ] || stop "not an Apple silicon build"
# Nothing of the Mac it was built on, in any file.
leaks="$(LC_ALL=C grep -rlaF "$HOME" "$app" || true)"
[ -z "$leaks" ] || stop "a path of this Mac is in: $leaks"
# Just the files it should have: folders are copied whole, and git doesn't show the ones it ignores.
listed="$(sed -e '/^#/d' scripts/release-files.txt)"
there="$(cd "$app" && find . -type f -o -type l | grep -v '/_CodeSignature/' | sed 's#^\./##' | LC_ALL=C sort)"
if [ "$listed" != "$there" ]; then
  diff <(echo "$listed") <(echo "$there") >&2 || true
  stop "the files in the app aren't the ones in scripts/release-files.txt (< missing, > extra)"
fi
for model in silero_vad.onnx smart-turn-v3.2-cpu.onnx voxceleb_resnet34_LM.onnx; do
  [ -s "$app/Contents/Resources/Sosia_SpeechModels.bundle/Contents/Resources/Models/$model" ] || stop "$model is empty"
done

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
name="Sosia-$version-beta"
$trying && name="$name-try"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/image"
ditto "$app" "$work/image/Sosia.app"
ln -s /Applications "$work/image/Applications"
cp Resources/app/OpenFirst.txt "$work/image/If macOS blocks Sosia.txt"
hdiutil create -quiet -volname "Sosia" -srcfolder "$work/image" -fs HFS+ -format ULFO -ov "$out/$name.dmg"
hdiutil verify -quiet "$out/$name.dmg"
(cd "$out" && shasum -a 256 "$name.dmg" >"$name.dmg.sha256")
echo "==> $out/$name.dmg ($(du -h "$out/$name.dmg" | cut -f1 | tr -d ' '))"
cat "$out/$name.dmg.sha256"
