#!/bin/sh
# Refuses a commit that stages secrets, model files or large binaries.
# Installed as .git/hooks/pre-commit by scripts/install-hooks.sh.
set -eu
fail=0
staged=$(git diff --cached --name-only --diff-filter=ACM)
[ -z "$staged" ] && exit 0

# Files that must never be committed. The voices made for Sosia are the one exception (plan 45).
echo "$staged" | grep -v -E '^Sources/Core/Speaker/Voices/[A-Za-z]+\.safetensors$' | grep -E '(^|/)\.env|\.(p12|pem|key|cer|mobileprovision|onnx|gguf|safetensors)$' && {
  echo "check-staged: refusing secret, signing or model file(s) above"; fail=1; }

# Large files (over 2 MB). The compiled app icon is the one allowed (scripts/compile-icon.sh).
for f in $staged; do
  [ -f "$f" ] || continue
  [ "$f" = Resources/app/AppIcon-built/Assets.car ] && continue
  size=$(wc -c < "$f")
  [ "$size" -gt 2097152 ] && { echo "check-staged: $f is $size bytes (over 2 MB)"; fail=1; }
done

# Secret-looking strings in added lines.
if git diff --cached -U0 -- . ':(exclude)scripts/check-staged.sh' | grep -E '^\+' | grep -v '^+++' | grep -E -i \
  'sk-ant-[a-z0-9_-]{10,}|sk-[a-z0-9]{32,}|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{30,}|github_pat_|xox[abpr]-|-----BEGIN [A-Z ]*PRIVATE KEY|(api[_-]?key|secret|token|password)[\"'"'"' ]*[:=][\"'"'"' ]*[A-Za-z0-9_\-]{16,}'; then
  echo "check-staged: the added lines above look like secrets"; fail=1
fi

exit $fail
