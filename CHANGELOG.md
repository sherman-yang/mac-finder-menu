# Changelog

## 1.1.1

- Security: the downloaded `applesauce` is now in a folder that the sandboxed
  Finder extension can't write to. The copy from 1.1.0 is removed.
- `install.sh` checks an existing copy by its SHA-256 checksum.

## 1.1.0

- One command installs and updates everything. `install.sh` downloads the project
  when it runs without a clone, and installs what is missing: Apple's Command Line
  Tools and `applesauce`. Homebrew is no longer needed.
- Compress also finds `applesauce` in `/usr/local/bin`.

## 1.0.1

- Security: another program on the same Mac could start the host app with a
  prepared `ZDOTDIR` variable and run its own code inside the app. Menu item
  scripts now run with `zsh -f` and a small, fixed environment.
- Top-level scripts no longer read `~/.zshenv`, and their `PATH` holds only system
  folders. Use full paths for other tools.

## 1.0

First release.

- Top-level items in the Finder right-click menu through a Finder Sync extension,
  built without full Xcode and without an Apple Developer account.
- Four items: Open in VS Code (New Window), Add to VS Code Workspace, Compress
  (APFS Transparent), Show Actual Size on Disk.
- Quick Actions in the Services submenu for iCloud Desktop and Documents.
- Compression skips files that are open for writing, and refuses folders that
  contain your home folder or a mounted volume.
- The host app is signed with the hardened runtime.
- `tools/repair-quarantine.sh` repairs folders compressed by builds from before
  2026-08-05.
