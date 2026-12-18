#!/bin/bash
# Renders the orb artwork with the island's own shader (plan 12):
#   Resources/app/AppIcon.icon/Assets/orb.png   the app icon's orb
#   docs/design/logo/orb.png                    the logo
# Run it after changing the orb shader or its colours, then rebuild the app.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
SOSIA_ORB_OUT="$root" swift test --filter OrbArtTests
