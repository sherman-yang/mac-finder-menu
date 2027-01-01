# Contributing

Problems, ideas and menu items are welcome, in any language.

## Without code

Tell us in an issue which macOS version you use and whether the items appear.

## Your first change

1. Fork and clone the repository.
2. Change a script in `scripts/`, or add one as described in the
   [README](README.md#add-your-own-menu-item).
3. Check the syntax:

   ```sh
   for f in scripts/*.zsh; do zsh -n "$f"; done
   for f in install.sh uninstall.sh finder-extension/build.sh tools/*.sh; do bash -n "$f"; done
   ```

4. Run `./install.sh` and click the item in Finder. A test in Terminal is not
   enough: the extension is sandboxed, and Terminal is not.
5. Open a pull request that says what you clicked and on which macOS version.

## What makes a change easy to accept

- One topic in each pull request.
- Scripts handle several selected items, and names with spaces.
- Surprising macOS behavior is written down in `docs/FINDINGS.md`, with the macOS
  version it was measured on.
