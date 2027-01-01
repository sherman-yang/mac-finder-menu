# Build a FinderSync extension without an Apple Developer account

You can build and install a FinderSync extension on your own Mac without an Apple
Developer account, without a signing certificate and without full Xcode. An
ad-hoc signature (`codesign --sign -`, which Xcode calls "Sign to Run Locally") is
enough, if the extension carries the App Sandbox entitlement. Measured with
[mac-finder-menu](https://github.com/sherman-yang/mac-finder-menu) on macOS 26.6
and 27.2.1, Apple Silicon.

This is for the Mac you build on. To give a finished app to other people, you need
a Developer ID certificate and notarization, or they build it themselves.

## What makes it work

| Requirement | What happens without it |
|---|---|
| `com.apple.security.app-sandbox` in the signature of the extension | `pluginkit` exits 0 and registers nothing |
| The app is in `/Applications` | an extension in `~/Applications` is not picked up |
| LaunchServices knows the app (`lsregister -f`) before `pluginkit -a` | `pluginkit` prints nothing and registers nothing, also after a pause |
| `NSPrincipalClass`, `LSUIElement`, `CFBundleSupportedPlatforms` and `CFBundlePackageType` in the extension's `Info.plist` | the extension is found and then dropped |
| Linked with `-e _NSExtensionMain` | the extension does not start: it enters there, not at `main()` |
| The extension is signed first, then the app around it | the signature of the app is not valid |

## A complete example

This adds "Copy Path" to the top level of the Finder right-click menu. It needs
only the Command Line Tools (`xcode-select --install`). Save it as `build.sh` in
an empty folder and run `bash build.sh`.

```bash
#!/usr/bin/env bash
set -euo pipefail
APP="Hello Finder.app"
EXT="$APP/Contents/PlugIns/HelloExtension.appex"
ID="local.example.HelloFinder"
TARGET="$(uname -m)-apple-macos26.0"
mkdir -p "$APP/Contents/MacOS" "$EXT/Contents/MacOS"

cat > host.swift <<'SWIFT'
import AppKit
@main enum Host { static func main() {} }
SWIFT

cat > extension.swift <<'SWIFT'
import AppKit
import FinderSync

@objc(HelloExtension)
final class HelloExtension: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        menu.addItem(withTitle: "Copy Path", action: #selector(copyPath(_:)), keyEquivalent: "")
        return menu
    }

    @objc func copyPath(_ sender: AnyObject?) {
        let urls = FIFinderSyncController.default().selectedItemURLs() ?? []
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
    }
}
SWIFT

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Hello</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>Hello Finder</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST

cat > "$EXT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>HelloExtension</string>
<key>CFBundleIdentifier</key><string>$ID.Extension</string>
<key>CFBundleName</key><string>HelloExtension</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSUIElement</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.FinderSync</string>
<key>NSExtensionPrincipalClass</key><string>HelloExtension</string>
</dict></dict></plist>
PLIST

cat > sandbox.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
</dict></plist>
PLIST

xcrun swiftc -target "$TARGET" -parse-as-library -o "$APP/Contents/MacOS/Hello" host.swift
xcrun swiftc -target "$TARGET" -parse-as-library -Xlinker -e -Xlinker _NSExtensionMain \
  -o "$EXT/Contents/MacOS/HelloExtension" extension.swift

codesign --force --sign - --entitlements sandbox.entitlements "$EXT"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP" && echo "built: $APP"
```

Then install it, turn it on and restart Finder:

```bash
ditto "Hello Finder.app" "/Applications/Hello Finder.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/Hello Finder.app"
pluginkit -a "/Applications/Hello Finder.app/Contents/PlugIns/HelloExtension.appex"
pluginkit -e use -i local.example.HelloFinder.Extension
killall Finder
```

To remove it again:

```bash
pluginkit -r "/Applications/Hello Finder.app/Contents/PlugIns/HelloExtension.appex"
rm -r "/Applications/Hello Finder.app"
killall Finder
```

## The extension does not show up

- `pluginkit -m -v -i local.example.HelloFinder.Extension` prints a line that
  starts with `+` when the extension is registered and turned on.
- The reason for a refusal is only in the log. With an administrator account, run
  `log stream --style compact --predicate 'process == "pkd"'` and register again.
- Look on a normal local folder. Finder hides these items on the Desktop and in
  Documents when iCloud manages them.

## Running scripts and other programs

Everything a FinderSync extension starts inherits its sandbox, and tools such as
VS Code's `code` then fail without a message. mac-finder-menu passes each click to
an app outside the sandbox, which runs the script. How that works, and what was
measured, is in [FINDINGS.md](FINDINGS.md). To add your own scripts without writing
Swift from scratch, start with the [README](../README.md).
