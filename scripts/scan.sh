#!/bin/bash
# Looks for known weaknesses in what a project depends on, and for secrets in its files, with Trivy (plan 116).
#   scripts/scan.sh              this project
#   scripts/scan.sh <folder>     another git project, such as the website, before it is pushed
# It stops with an error for a secret, or for a weakness marked high or critical. scripts/release.sh runs it first.
# Nothing is sent: Trivy fetches its list of weaknesses, at most once a day, and looks here. Only files git has or would
# take are looked at, so a key kept out of git is never read.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
project="$(cd "${1:-$root}" && pwd)"
"$root/scripts/fetch-trivy.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# A deleted file is still on git's list until that is saved.
git -C "$project" ls-files -z --cached --others --exclude-standard \
  | (cd "$project" && while IFS= read -r -d '' file; do [ -f "$file" ] && printf '%s\0' "$file"; done || true) \
  | tar -C "$project" --null -T - -cf - | tar -C "$work" -xf -

# An empty environment: none of the owner's keys are in it. No usage data, no news.
trivy() {
  env -i PATH=/usr/bin:/bin HOME="$root/Vendor/trivy/home" "$root/Vendor/trivy/trivy" fs --quiet --no-progress \
    --disable-telemetry --skip-version-check --secret-config "$root/scripts/trivy-secret.yaml" --cache-dir "$root/Vendor/trivy/cache" --include-dev-deps "$@"
}
mkdir -p "$root/Vendor/trivy/home"

echo "scan: $(basename "$project")"
cd "$work"
# All of it is shown; only the serious ones stop.
trivy --scanners vuln,secret .
status=0
trivy --scanners vuln --severity HIGH,CRITICAL --exit-code 3 --skip-db-update . >/dev/null || status=$?
[ "$status" = 0 ] || [ "$status" = 3 ] || { echo "scan: Trivy couldn't look" >&2; exit "$status"; }
secrets=0
trivy --scanners secret --exit-code 3 . >/dev/null || secrets=$?
[ "$secrets" = 0 ] || [ "$secrets" = 3 ] || { echo "scan: Trivy couldn't look" >&2; exit "$secrets"; }
if [ "$status" = 3 ] || [ "$secrets" = 3 ]; then
  echo "scan: stopped, see above" >&2
  exit 1
fi
echo "scan: nothing serious"
