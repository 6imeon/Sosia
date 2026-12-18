#!/bin/bash
# Renders the orb artwork with the island's own shader (plans 12 and 13):
#   Resources/app/AppIcon.icon/Assets/orb.png   the app icon's orb
#   docs/design/logo/orb.png                    the orb alone
#   docs/design/logo/sosia-light.png            the logo for light pages
#   docs/design/logo/sosia-dark.png             the logo for dark pages
# Run it after changing the orb shader or its colours, then rebuild the app.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
SOSIA_ORB_OUT="$root" swift test --filter OrbArtTests
