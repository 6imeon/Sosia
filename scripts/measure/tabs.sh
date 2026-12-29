#!/bin/bash
# Whether Sosia finds and closes the very tabs it opened (plan 109). Chrome runs with an empty profile of its own, behind your
# windows, and is closed after. Your own Chrome and your running Sosia aren't touched.
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
mkdir -p "$work/pages"
for page in one two three four; do echo "<title>Sosia test $page</title><h1>$page</h1>" > "$work/pages/$page.html"; done
# A long page that is scrolled, and says how much of it shows.
echo '<title>-</title><body style="margin:0;height:6000px;background:linear-gradient(#e0a,#06c)"><script>onload=()=>{scrollTo(0,900);setInterval(()=>document.title=innerWidth+"x"+innerHeight,200)}</script>' > "$work/pages/size.html"
[ "${1:-}" = "--no-build" ] || SOSIA_CONFIG=quick SOSIA_APP_FOLDER=probe scripts/build-app.sh >"$work/build.log" 2>&1 || { tail -20 "$work/build.log"; exit 1; }
profile="$work/profile"
# With a bookmarks bar, as people have.
mkdir -p "$profile/Default"
echo '{"bookmark_bar":{"show_on_all_tabs":true}}' > "$profile/Default/Preferences"
open -g -n -a "Google Chrome" --args --user-data-dir="$profile" --no-first-run --no-default-browser-check --disable-sync \
  "file://$work/pages/one.html" "file://$work/pages/two.html" "file://$work/pages/three.html"
sleep 4
pid="$(pgrep -f "Google Chrome --user-data-dir=$profile" | head -1)"
trap 'kill "$pid" 2>/dev/null; sleep 1; rm -rf "$work"' EXIT
open -g -n build/probe/Sosia.app --args --debug-tabs "$pid" --out "$work/out.txt" --profile "$profile" --pages "file://$work/pages"
for _ in $(seq 1 120); do [ -f "$work/out.txt" ] && break; sleep 0.5; done
cat "$work/out.txt"
[ -z "${SOSIA_PICTURE:-}" ] || cp "$work/out.txt.jpg" "$SOSIA_PICTURE"
