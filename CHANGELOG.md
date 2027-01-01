# Changelog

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
