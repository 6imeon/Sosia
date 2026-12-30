#!/bin/bash
# Whether Sosia finds the tabs of a presentation again and can load a page once more (plan 112). Chrome runs with an empty
# profile of its own, behind your windows, and is closed after. Your own Chrome and your running Sosia aren't touched.
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
[ "${1:-}" = "--no-build" ] || SOSIA_CONFIG=quick SOSIA_APP_FOLDER=probe scripts/build-app.sh >"$work/build.log" 2>&1 || { tail -20 "$work/build.log"; exit 1; }
for page in one two; do echo "<title>Sosia test $page</title><h1>$page</h1>" > "$work/$page.html"; done
echo '<title>-</title><h1>counts</h1><script>let n=+(sessionStorage.n||0)+1;sessionStorage.n=n;document.title="loaded "+n</script>' > "$work/count.html"
open -g -n -a "Google Chrome" --args --user-data-dir="$work/profile" --no-first-run --no-default-browser-check --disable-sync \
  "file://$work/one.html" "file://$work/two.html" "file://$work/count.html"
sleep 4
pid="$(pgrep -f "Google Chrome --user-data-dir=$work/profile" | head -1)"
trap 'kill "$pid" 2>/dev/null; sleep 1; rm -rf "$work"' EXIT
open -g -n build/probe/Sosia.app --args --debug-tabs "$pid" --places --out "$work/out.txt"
for _ in $(seq 1 60); do [ -f "$work/out.txt" ] && break; sleep 0.5; done
cat "$work/out.txt"
