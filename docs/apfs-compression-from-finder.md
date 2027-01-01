# Compress a folder with APFS transparent compression from Finder

Right-click the folder and choose **Compress (APFS Transparent)**. That menu item
comes with [mac-finder-menu](https://github.com/sherman-yang/mac-finder-menu), an
open source Finder extension that runs
[applesauce](https://github.com/Dr-Emann/applesauce). The files keep their names
and open as before; they only take less space on disk. Finder's own "Compress"
does something else: it makes a ZIP archive.

## With mac-finder-menu

```sh
curl -fsSL https://raw.githubusercontent.com/sherman-yang/mac-finder-menu/main/install.sh | bash
```

This also installs `applesauce` if you don't have it.

The menu item checks every file after compressing it (`--verify`), skips files
that are open for writing, refuses system folders, your home folder and whole
volumes, and shows the space before and after. On the Desktop and in Documents
with iCloud turned on, it is in the Quick Actions or Services submenu.

## With your own Automator Quick Action

1. Install `applesauce`: `brew install Dr-Emann/homebrew-tap/applesauce`.
2. In Automator, make a new **Quick Action** that receives **files or folders** in
   **Finder**.
3. Add **Run Shell Script**, with the shell `/bin/zsh` and **Pass input: as
   arguments**.
4. Enter `/opt/homebrew/bin/applesauce compress --verify "$@"` and save.

This needs nothing else, but it is in the Quick Actions submenu, shows no result,
and does not skip files that another program is writing to.

## How much space it saves

Measured on macOS 26.6 with `applesauce` 0.5.28:

| Input | Result |
|---|---|
| 20 MB of repetitive text | 19,532 KB to 136 KB on disk |
| 20 MB of random data | not compressed, left as it was |
| JPEG picture, 8.9 MB | not compressed, left as it was |

Text, source code and logs gain the most. Pictures, videos and archives are
compressed already.

## Check and undo

- `ls -lO file` shows `compressed` for a compressed file.
- **Show Actual Size on Disk**, also in mac-finder-menu, shows the real size of a
  folder and how many files are compressed. Finder shows only the logical size.
- `applesauce decompress <path>` undoes it.

## Limits

- Files made with Finder's **Duplicate** share their space on APFS. Compressing them
  gives each one its own data, so it can use more space, not less
  ([applesauce issue 184](https://github.com/Dr-Emann/applesauce/issues/184)).
- An edited file is stored uncompressed again, and new files in the folder are not
  compressed. It suits archives more than folders you work in.
- `cp` and `rsync -a` write uncompressed copies. Copying in Finder, `ditto` and
  `cp -c` keep the compression.
- Keep a backup of files you cannot afford to lose.
