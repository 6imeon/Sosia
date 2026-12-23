#!/bin/sh
# Checks formatting of all Swift sources. Use `swift format -i -r Sources Tests` to fix.
set -eu
cd "$(git rev-parse --show-toplevel)"
swift format lint --strict -r Sources Tests Package.swift

# SwiftUI and Foundation macros whose plugins (SwiftUIMacros, PreviewsMacros, FoundationMacros) ship only with
# Xcode: with just the Command Line Tools the build stops with "plugin for module 'SwiftUIMacros' not found".
# Spell `@State` out as `State(initialValue:)` with a computed property; see `TranscriptView.quiet`. Comment
# lines are skipped.
macros='(@(State|Entry|Animatable|AnimatableIgnored|Previewable)\b|#(Preview|Predicate|Expression|bundle)\b)'
if grep -rnE --include='*.swift' "^[^/]*$macros" Sources Tests; then
  echo "lint: the lines above use a macro that needs Xcode to build; spell it out instead." >&2
  exit 1
fi
