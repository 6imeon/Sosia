#!/bin/zsh
# Makes a tiny app that brings itself to the front at every link and press, and once more 800 ms later, as browsers and
# others do. `--debug-behind` uses it to see how long such an app stays over the owner's (plan 76).
#   scripts/measure/pushy.sh make    into build/pushy/Pushy.app
#   scripts/measure/pushy.sh remove
set -euo pipefail
root="${0:A:h:h:h}"
app="$root/build/pushy/Pushy.app"
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [[ "${1:-}" == remove ]]; then
  "$register" -u "$app" || true
  rm -rf "$root/build/pushy"
  exit 0
fi
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.sosia.pushy</string>
<key>CFBundleName</key><string>Pushy</string>
<key>CFBundleExecutable</key><string>Pushy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>web</string>
<key>CFBundleURLSchemes</key><array><string>https</string></array></dict></array>
</dict></plist>
P
cat > "$root/build/pushy/main.swift" <<'S'
import AppKit
@MainActor final class Pushy: NSObject, NSApplicationDelegate {
  let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 260, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
  let count = NSTextField(labelWithString: "0")
  func applicationDidFinishLaunching(_ note: Notification) {
    window.title = "Pushy"
    let button = NSButton(title: "Push", target: self, action: #selector(push))
    window.contentView = NSStackView(views: [count, button])
    window.orderBack(nil)
  }
  func application(_ app: NSApplication, open urls: [URL]) { push() }
  @objc func push() {
    count.stringValue = String((Int(count.stringValue) ?? 0) + 1)
    forward()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.forward() }
  }
  func forward() {
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }
}
MainActor.assumeIsolated {
  let pushy = Pushy()
  NSApplication.shared.setActivationPolicy(.regular)
  NSApplication.shared.delegate = pushy
  NSApplication.shared.run()
}
S
swiftc -O -o "$app/Contents/MacOS/Pushy" "$root/build/pushy/main.swift"
codesign -s - --force "$app"
"$register" -f "$app"
