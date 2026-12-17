#!/bin/sh
# Installs the repo's git hooks into .git/hooks.
set -eu
root=$(git rev-parse --show-toplevel)
ln -sf "$root/scripts/check-staged.sh" "$root/.git/hooks/pre-commit"
echo "installed pre-commit hook"
