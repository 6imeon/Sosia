#!/bin/zsh
# Makes the demo chat app and opens it, to see what Sosia does when a chat changes while it waits for you (plan 80).
#   scripts/chat-demo.sh           into build/chat-demo/Chat Demo.app, and opens it
#   scripts/chat-demo.sh make      only makes it
#   scripts/chat-demo.sh test      makes it, then has Sosia's own tools send messages into it while its chat changes.
#                                  It uses the keyboard for about half a minute: leave the Mac alone until it is done
#   scripts/chat-demo.sh behind    tries what plan 81 needs: notifications, the Dock's badge, and an app behind yours
set -euo pipefail
root="${0:A:h:h}"
cd "$root"
app="$root/build/chat-demo/Chat Demo.app"
swift build --product ChatDemo
bin="$(swift build --show-bin-path)"
mkdir -p "$app/Contents/MacOS"
cp "$bin/ChatDemo" "$app/Contents/MacOS/ChatDemo"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.sosia.chatdemo</string>
<key>CFBundleName</key><string>Chat Demo</string>
<key>CFBundleExecutable</key><string>ChatDemo</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign -s - --force "$app"
case "${1:-}" in
  make) ;;
  test | behind)
    if pgrep -xq Sosia; then
      echo "Sosia is running. Quit it first (its menu bar orb, then Quit), so two don't act at once." >&2
      exit 1
    fi
    # A debug build signed like Sosia, opened through `open`, so it has Sosia's permissions (plan 66).
    SOSIA_CONFIG=debug SOSIA_APP_FOLDER=chat-demo scripts/build-app.sh | tail -1
    out="$root/build/chat-demo/result.txt"
    echo "NOT RUN: it ended early" > "$out"
    flag=--debug-chat
    [[ "$1" == behind ]] && flag=--debug-notices
    open -n -W "$root/build/chat-demo/Sosia.app" --args "$flag" "$out" --chat-demo "$app"
    cat "$out"
    ;;
  *) open "$app" ;;
esac
