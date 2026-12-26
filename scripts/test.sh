#!/bin/zsh
# Runs the tests, 16 at a time in each target. Started all at once, the app's 1,200 wait up to two seconds for the main
# thread, and those about timing fail now and then. Takes what `swift test` takes: scripts/test.sh --filter TalkTests
set -euo pipefail
cd "${0:A:h}/.."
export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH=16
exec swift test "$@"
