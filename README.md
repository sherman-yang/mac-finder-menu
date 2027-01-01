# mac-finder-menu

Run your own shell scripts from the macOS Finder right-click menu. Each menu
item is a plain `zsh` script that receives the selected files and folders as
arguments, and it appears at the **top level** of the context menu, not inside
the Services submenu.

mac-finder-menu is open source (MIT). It builds a Finder Sync extension on your
Mac with the Xcode Command Line Tools. Full Xcode and an Apple Developer account are not needed.
Four items are included: two for VS Code, APFS transparent compression, and the
real size on disk.

**Good for you if** you write small scripts and want them one right-click away.
**Not for you if** you want a ready-made app with a settings window: menu items
are declared in source, and you build and install from Terminal.

![Drawing of a Finder right-click menu with your own script next to the four included items](docs/social-preview.png)

## Install

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/sherman-yang/mac-finder-menu/main/install.sh | bash
```

Then right-click any file or folder outside iCloud Desktop/Documents.

The command downloads the project to `~/mac-finder-menu`, installs what is missing
(Apple's Command Line Tools and `applesauce`), builds the menu on your Mac and
restarts Finder. Run the same command again to update. It needs macOS 26 or later,
but no full Xcode, no Apple Developer account and no Homebrew.

To read the code first, clone it and run the same script:

```sh
git clone https://github.com/sherman-yang/mac-finder-menu.git ~/mac-finder-menu
~/mac-finder-menu/install.sh
```

If the items do not appear, turn the extension on under **System Settings → General
→ Login Items & Extensions → Extensions → Finder**.

## Menu items included

Four ship with the project today.

| Menu item | What it does | Also in Services submenu |
|---|---|---|
| **Open in VS Code (New Window)** | Opens the selection as a fresh workspace window | no |
| **Add to VS Code Workspace** | Sends the selection to the last active window instead | no |
| **Compress (APFS Transparent)** | Applies AFSC transparent compression to the selection | yes |
| **Show Actual Size on Disk** | Real on-disk usage vs logical size, plus compression coverage | yes |

The Services-submenu copies exist for iCloud-managed Desktop/Documents, where
Finder suppresses top-level extension items. The VS Code items skip them — a
submenu duplicate of something already at the top level is noise — at the cost
of not being offered in those iCloud locations.

### Compress (APFS Transparent)

Recursively applies AFSC compression to the selection via
[`applesauce`](https://github.com/Dr-Emann/applesauce), then reports before /
after / savings. Files keep their names and open normally in every app — the
kernel decompresses on read. Only the disk footprint shrinks.

Runs with `--verify`, so every file is read back and compared before the
compressed version replaces the original. Measured cost on mixed data: +32 %
wall clock.

Refuses to touch:

| Guard | How it is detected |
|---|---|
| SIP-protected system paths | `SF_RESTRICTED` (`0x80000`) on the target — no hardcoded path list |
| Volume roots | the target is itself a mount point |
| Home folder root | target equals `${HOME:A}` |
| Folders that contain your home folder or a mounted volume | `/Users`, `/Volumes` and the like, from the same mount table |
| Non-APFS/HFS+ volumes | filesystem type from `mount`, matched to the longest containing mount point |
| Files open for writing | `lsof` snapshot refreshed between batches (≤5 s stale), matched by device and inode; without a snapshot nothing is compressed; compression swaps the inode, so a writer on the old one would lose data. Only w/u modes are excluded — replacing under a reader is safe |

Skipped items are listed with their reason in the result dialog, together with
folders that could not be read and the number of files left uncompressed; the
rest of the selection is still processed.

### Open in VS Code (New Window) / Add to VS Code Workspace

Two separate actions, both accepting files and folders.

*New Window* runs `code --new-window` on the whole selection, so it always lands
in a fresh workspace window.

*Add to Workspace* sends the selection to the last active window instead. The
two kinds of item mean different things there, so they take different flags:
folders go through `--add` to become workspace roots (VS Code documents `--add`
as taking a `<folder>`), files through `--reuse-window` to open as editors in
that same window. A mixed selection gets both. With no VS Code running there is
no window to add to, so the selection is simply opened.

The `code` CLI is only ever used against an already-running VS Code, where it
does nothing but IPC. When VS Code is not running, the selection goes through
`open -a` instead, so LaunchServices launches it — never the sandboxed Finder
extension, whose sandbox a child VS Code would inherit. Whether it is running
is read via `NSRunningApplication` (through `osascript`), not `pgrep`: the
sandbox blocks reading other processes' command lines, which makes `pgrep -f`
return nothing there (docs/FINDINGS.md).

### Show Actual Size on Disk

Reports real on-disk usage vs logical size, plus compression coverage: how many
files are compressed, how many are not, and how much those still occupy. Finder
itself shows only the logical size, so this is the way to see whether a folder
is actually compressed and how much is left on the table.

## Add your own menu item

Work in the folder of the project, `~/mac-finder-menu` after the one-line install.

1. Write `scripts/<name>.zsh`. It receives the selected paths as `"$@"`. For
   example, `scripts/terminal.zsh` opens Terminal in the selected folder, or in
   the folder that holds the selected file:

   ```zsh
   emulate -L zsh
   for p in "$@"; do
   	[[ -d $p ]] || p=${p:h}
   	/usr/bin/open -a Terminal "$p"
   done
   ```

2. Register it in `finder-extension/src/FinderSyncExt.swift`. In `menu(for:)`,
   before `return menu` at the end:

   ```swift
   let terminal = NSMenuItem(
       title: "Open in Terminal",
       action: #selector(runTerminal(_:)),
       keyEquivalent: "")
   terminal.target = self
   menu.addItem(terminal)
   ```

   and next to the other actions:

   ```swift
   @objc func runTerminal(_ sender: AnyObject?) {
       run(script: "terminal")
   }
   ```

3. Only if the item should also work on iCloud Desktop/Documents, add an entry
   to `ACTIONS` in `quick-actions/build_quickactions.py`. It then appears in the
   Services submenu too.
4. Run `./install.sh` again. It also removes previously installed Quick Actions
   that are no longer built, keyed on the `MacFinderMenuOwned` marker.

Step 2 changes a file of the project, so the one-line update stops instead of
overwriting it. It prints the command that updates and keeps your changes.

The build copies every `scripts/*.zsh` into the host app, so there is nothing to
edit in `build.sh`. Top-level items run with `zsh -f`, a UTF-8 locale and a `PATH`
of system folders only, so write the full path of other tools, such as
`/opt/homebrew/bin/applesauce`. To show a result, use `osascript`: `vscode.zsh` is a short
example, `showsize.zsh` the most complete.

## Requirements

- macOS 26.0 or later (verified on 26.6 and 27.2.1, Apple Silicon)
- Xcode **Command Line Tools** (`swiftc`, `codesign`) — full Xcode is not needed.
  `install.sh` starts their installation if they are missing.
- **No Apple Developer account.** The extension is ad-hoc signed. It must be
  sandboxed, which is a hard requirement of `pkd`, but a signing identity is not.

Per-menu-item requirements, each reported in a dialog if missing:

- **Compress (APFS Transparent)** needs `applesauce`. It uses the one from Homebrew
  (`/opt/homebrew/bin` or `/usr/local/bin`). If there is none, `install.sh` downloads
  the official release, checks its SHA-256 checksum and puts it into
  `~/Library/Application Support/mac-finder-menu/bin`.
- **Open in VS Code (New Window)** and **Add to VS Code Workspace** need Visual
  Studio Code in `/Applications` or `~/Applications` (Spotlight is used as a
  fallback). Adding to an existing workspace additionally needs the bundled
  `code` CLI, since LaunchServices cannot express it.

## How menu items get into Finder

macOS offers exactly two placements, and this project installs both because
neither covers every case.

| Front-end | Placement | Mechanism |
|---|---|---|
| `finder-extension/` | **Top level** of the context menu | FinderSync app extension (`FIFinderSync`) — the same route Dropbox and BetterZip use |
| `quick-actions/` | Services / Quick Actions submenu | Automator `.workflow` bundles |

Services and Quick Actions can never be promoted out of their submenu — a
FinderSync extension is the only supported way to reach the top level. The
Quick Actions exist as a fallback because Finder suppresses FinderSync items in
iCloud-managed locations (see Limitations).

The extension itself never runs the scripts: pkd forces it into the App
Sandbox, which everything it spawns would inherit — that silently broke any
action whose tooling spawns further processes (the VS Code CLI, for one). On a
menu click it writes the request to a spool directory and launches the **host
app** bare through LaunchServices; the host — unsandboxed, parented to
launchd — drains the spool and runs the script with normal user rights. (A
spool file rather than argv because LaunchServices strips
`OpenConfiguration.arguments` from sandboxed callers.) Details in
[docs/FINDINGS.md](docs/FINDINGS.md).

Both front-ends embed the same scripts from `scripts/` at build time, so a menu
item's logic has one home. Within the top-level block, items appear in the
order they are added in `menu(for:)` — the two VS Code items first. The
Services submenu is sorted alphabetically by macOS; item order there is not
controllable.

## Questions

### How can I add "Open in VS Code" to the Finder right-click menu?

mac-finder-menu is an open source Finder extension that adds "Open in VS Code (New
Window)" and "Add to VS Code Workspace" to the top level of the right-click menu,
for files and folders. One script installs it. Full Xcode and a signing
certificate are not needed.

### How can I compress a folder with APFS transparent compression from Finder?

Right-click the folder and choose "Compress (APFS Transparent)". mac-finder-menu
runs `applesauce`, checks every file, skips files that are open for writing, and
shows the space saved. The files open as before.
[The guide](docs/apfs-compression-from-finder.md) also shows how to do it with an
Automator Quick Action.

### Can I build a Finder Sync extension without an Apple Developer account?

A FinderSync extension that you build on your own Mac needs no Apple Developer
account: an ad-hoc signature (`codesign -s -`) is enough, measured on macOS 26.6
and 27.2.1. The extension must carry the `com.apple.security.app-sandbox`
entitlement: without it, `pluginkit` exits 0 and registers nothing.
[The guide](docs/findersync-without-developer-account.md) has a complete example.

### Why does my FinderSync extension not show up in Finder?

mac-finder-menu ran into four causes on macOS 26.6: the sandbox entitlement is
missing, the app is in `~/Applications` instead of `/Applications`, a key is
missing in the extension's `Info.plist` (`NSPrincipalClass`, `LSUIElement`,
`CFBundleSupportedPlatforms`, `CFBundlePackageType`), or the folder is managed by
iCloud. LaunchServices also has to know the app before `pluginkit -a`, which
`install.sh` takes care of. The reason is only in the log, which needs an
administrator account:
`log stream --style compact --predicate 'process == "pkd"'`.

### Why are the menu items missing on my Desktop and in Documents?

With "Desktop & Documents Folders" turned on in iCloud, Finder hides the items of
FinderSync extensions there. Use the Services submenu instead: "Compress (APFS
Transparent)" and "Show Actual Size on Disk" are installed there as well. The two
VS Code items are not.

### Why does a script work in Terminal but fail from a Finder extension?

A Finder Sync extension has to run in the App Sandbox, and every program it
starts inherits that sandbox. Command line tools such as VS Code's `code` then
fail without a message. mac-finder-menu passes each click to a host app outside
the sandbox, so your scripts run with your normal user rights.

### Why is a file no longer compressed after I edited it?

APFS transparent compression belongs to the stored file, and macOS writes an
edited file back uncompressed. New files in a compressed folder are not
compressed either. It suits archives more than folders you work in. Run the menu
item again after changes.

### "Apple could not verify … is free of malware" after compressing a folder

Builds from before 2026-08-05 marked the files they compressed with
`com.apple.quarantine`, and macOS then blocks native extensions (`.so`,
`.dylib`), for example in a Python virtualenv. Update, then check and repair the
folder. The tool removes only marks set by this project:

```sh
tools/repair-quarantine.sh <dir>            # report only
tools/repair-quarantine.sh --apply <dir>    # remove the marks
```

## Limitations

- **iCloud Desktop & Documents.** With "Desktop & Documents Folders" sync on,
  Finder's own CloudDocs menu provider suppresses FinderSync extension items.
  The Services submenu still works there — that is why both front-ends are
  installed.
- **The extension must live in `/Applications`.** `pkd` does not discover
  extensions in `~/Applications`.
- Specific to the bundled compress action: files made with Finder's Duplicate
  share their space, and compressing them can use more space, not less.
- Specific to the bundled compress action: editing a file drops its
  compression, and incompressible files are re-read on every run because they
  carry no "already tried" marker. Details and measurements in
  [docs/FINDINGS.md](docs/FINDINGS.md).

## Uninstall

```sh
~/mac-finder-menu/uninstall.sh
```

Removes the app, the Quick Actions that carry this project's marker, and the
two folders in `~/Library/Application Support`: `AFSCFinderMenu`, which passes menu
clicks to the host app, and `mac-finder-menu`, which holds the downloaded
`applesauce`. The project folder stays.

Files compressed by the bundled action are untouched and stay readable —
compression is a filesystem feature, not something this tool has to be present
for. To undo the compression itself, run `applesauce decompress <path>`. With the
downloaded copy, do that before uninstalling:
`~/Library/Application\ Support/mac-finder-menu/bin/applesauce decompress <path>`.

## Layout

```
scripts/              the menu item scripts — single source of truth
finder-extension/     Swift FinderSync app extension (top-level menu items)
  src/                FinderSyncExt.swift, host.swift
  ext.entitlements    app-sandbox only (pkd requires it; actions run in the host)
  host.entitlements   hardened runtime: lets scripts ask to control other apps
  build.sh
quick-actions/        Automator .workflow builder (Services submenu)
tools/                repair-quarantine.sh, for folders compressed by old builds
install.sh
uninstall.sh
docs/                 two guides, and FINDINGS.md: measured macOS behaviour
                      behind every design decision
```

## Help and contributing

Ask a question or share your own menu item in the
[Discussions](https://github.com/sherman-yang/mac-finder-menu/discussions), and
[open an issue](https://github.com/sherman-yang/mac-finder-menu/issues) for a
problem or an idea. [CONTRIBUTING.md](CONTRIBUTING.md) shows how to change and
check the code, [SECURITY.md](SECURITY.md) how to report a security problem, and
[CHANGELOG.md](CHANGELOG.md) what changed.

If a menu item of yours works, a star helps others with the same need find the
project.

## License

[MIT](LICENSE)
