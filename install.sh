#!/usr/bin/env bash
# Install or update mac-finder-menu. Works from a clone (./install.sh) and as
#   curl -fsSL https://raw.githubusercontent.com/sherman-yang/mac-finder-menu/main/install.sh | bash
# which first downloads the project to ~/mac-finder-menu, or updates it there.
#
# Dependencies that are already there are left alone, missing ones are installed:
# Apple's Command Line Tools and applesauce (for the compress item).
#
# Then it builds and installs both front-ends:
#   1. FinderSync extension    -> menu items at the TOP LEVEL of the context menu
#   2. Automator Quick Actions -> the same items in the Services submenu
#      (fallback for iCloud-managed Desktop/Documents, where Finder suppresses
#      FinderSync extension items)
#
# macOS-only by design. Xcode is not required.
set -euo pipefail

REPO="https://github.com/sherman-yang/mac-finder-menu.git"
CLONE="$HOME/mac-finder-menu"
APP_NAME="AFSC Finder Menu"
EXT_ID="local.afsc.FinderMenu.Extension"
APP_DEST="/Applications/$APP_NAME.app"
SERVICES="$HOME/Library/Services"
# Not inside AFSCFinderMenu: the sandboxed extension may write there, and the
# compress item runs this program outside the sandbox.
TOOLS="$HOME/Library/Application Support/mac-finder-menu/bin"   # removed by uninstall.sh
OLD_TOOLS="$HOME/Library/Application Support/AFSCFinderMenu/bin"
OWNER_KEY="MacFinderMenuOwned"     # must match build_quickactions.py
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# To raise the version, take the checksums of the archives from sha256.sum of that
# release, and those of the programs from the unpacked archives.
APPLESAUCE_VERSION="0.5.30"
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]; then
	APPLESAUCE_NAME="applesauce-cli-aarch64-apple-darwin"
	APPLESAUCE_ARCHIVE_SHA="a9056a441e266360718dff3803f26bf9ae3e693bba11eb38030b9b4772a0f80d"
	APPLESAUCE_SHA="930a613509fa1db336f3810a59c7c1747d2241630ebac8629bef651896ff0a8b"
else
	APPLESAUCE_NAME="applesauce-cli-x86_64-apple-darwin"
	APPLESAUCE_ARCHIVE_SHA="80b0ee7e6aba7cdc5b2f323f3e7c296b406bd9da5193000059601486d0527222"
	APPLESAUCE_SHA="264f25c52d77c5d105ed07dae4c5e267f1064b5d7cd6082b2ceb0982a0bdc8ab"
fi

die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

# --- dependencies ---------------------------------------------------------
check_macos() {
	local version
	version=$(sw_vers -productVersion)
	[ "${version%%.*}" -ge 26 ] || die "macOS 26 or later is needed, this is $version. Nothing was changed."
}

compiler_works() {
	xcode-select -p >/dev/null 2>&1 && printf 'print(1)\n' | xcrun swiftc -typecheck - >/dev/null 2>&1
}

install_command_line_tools() {
	compiler_works && return 0
	# Tools that are there but broken are not something a second install fixes.
	if xcode-select -p >/dev/null 2>&1; then
		xcrun swiftc --version >&2 || true
		die "the Swift compiler in $(xcode-select -p) does not work, see the message above."
	fi
	echo "==> installing Apple's Command Line Tools"
	xcode-select --install >/dev/null 2>&1 || true
	echo "    Click Install in the window that Apple opens. This continues by itself."
	local waited=0
	until compiler_works; do
		[ "$waited" -lt 3600 ] || die "the Command Line Tools are still missing after an hour. Install them, then run this again."
		sleep 5
		waited=$((waited + 5))
	done
	echo "    installed"
}

sha256_is() {
	printf '%s  %s\n' "$2" "$1" | shasum -a 256 -c - >/dev/null 2>&1
}

# The same places, in the same order, as in scripts/compress.zsh.
find_applesauce() {
	local candidate
	for candidate in /opt/homebrew/bin/applesauce /usr/local/bin/applesauce; do
		if [ -x "$candidate" ]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	# Our own copy counts only if it is exactly the program of the release above.
	[ -x "$TOOLS/applesauce" ] && sha256_is "$TOOLS/applesauce" "$APPLESAUCE_SHA" || return 1
	printf '%s\n' "$TOOLS/applesauce"
}

download_applesauce() {
	local tmp status=1
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/mac-finder-menu.XXXXXX") || return 1
	if curl -fsSL --retry 2 --connect-timeout 20 -o "$tmp/a.tar.xz" \
		"https://github.com/Dr-Emann/applesauce/releases/download/applesauce-cli-v$APPLESAUCE_VERSION/$APPLESAUCE_NAME.tar.xz" &&
		sha256_is "$tmp/a.tar.xz" "$APPLESAUCE_ARCHIVE_SHA" &&
		tar -xJf "$tmp/a.tar.xz" -C "$tmp" &&
		mkdir -p "$TOOLS" &&
		cp "$tmp/$APPLESAUCE_NAME/applesauce" "$TOOLS/applesauce.new" &&
		chmod 755 "$TOOLS/applesauce.new" &&
		mv -f "$TOOLS/applesauce.new" "$TOOLS/applesauce"; then
		status=0
	fi
	rm -rf "$tmp"
	return "$status"
}

COMPRESS_READY=1
install_applesauce() {
	rm -rf "$OLD_TOOLS"
	find_applesauce >/dev/null && return 0
	echo "==> installing applesauce $APPLESAUCE_VERSION"
	if download_applesauce && find_applesauce >/dev/null; then
		echo "    $TOOLS/applesauce"
	else
		COMPRESS_READY=0
		echo "    WARNING: that did not work; everything except the compress item is installed" >&2
	fi
}

# --- the project itself, when this runs without a clone -------------------
fetch_project() {
	local changed
	if [ ! -e "$CLONE" ]; then
		echo "==> downloading to $CLONE"
		git clone --quiet "$REPO" "$CLONE" || die "the download failed."
		return 0
	fi
	# Without this, git would answer for a repository that contains the folder.
	[ -e "$CLONE/.git" ] || die "$CLONE exists and is not a copy of this project. Nothing was changed."
	case "$(git -C "$CLONE" config --local --get remote.origin.url 2>/dev/null || true)" in
	*[/:]sherman-yang/mac-finder-menu | *[/:]sherman-yang/mac-finder-menu.git) ;;
	*) die "$CLONE exists and is not a copy of this project. Nothing was changed." ;;
	esac
	[ "$(git -C "$CLONE" symbolic-ref --quiet --short HEAD || true)" = main ] ||
		die "$CLONE is not on the branch main. Nothing was changed."
	changed=$(git -C "$CLONE" diff --name-only HEAD)
	[ -z "$changed" ] || die "you changed files of the project in $CLONE:
$changed
Nothing was changed. To update and keep your changes, run:
    cd \"$CLONE\" && git stash && git pull && git stash pop && ./install.sh"
	echo "==> updating $CLONE"
	git -C "$CLONE" pull --quiet --ff-only origin main || die "the update failed, see the message above."
}

# --- build and install ----------------------------------------------------
install_menu() {
	# 1. FinderSync extension
	local bundle name
	echo "==> building FinderSync extension"
	bash "$HERE/finder-extension/build.sh"

	echo "==> installing to $APP_DEST"
	# pkd does not pick up extensions from ~/Applications; /Applications is required.
	rm -rf "$APP_DEST"
	/usr/bin/ditto "$HERE/finder-extension/build/$APP_NAME.app" "$APP_DEST"

	"$LSREGISTER" -f "$APP_DEST"
	pluginkit -a "$APP_DEST/Contents/PlugIns/AFSCFinderExtension.appex"
	pluginkit -e use -i "$EXT_ID"

	# 2. Automator Quick Actions
	echo "==> building Quick Actions"
	/usr/bin/python3 "$HERE/quick-actions/build_quickactions.py"

	echo "==> installing to $SERVICES"
	mkdir -p "$SERVICES"

	# Drop Quick Actions this project installed before but no longer builds — a
	# renamed menu item would otherwise linger in the Services menu forever. Only
	# bundles carrying our marker key are considered; the user's own are untouched.
	for bundle in "$SERVICES"/*.workflow; do
		[ -d "$bundle" ] || continue
		/usr/bin/plutil -extract "$OWNER_KEY" raw -o - "$bundle/Contents/Info.plist" \
			>/dev/null 2>&1 || continue
		name=$(basename "$bundle")
		[ -d "$HERE/quick-actions/build/$name" ] && continue
		rm -rf "$bundle"
		echo "    removed stale: $name"
	done

	for bundle in "$HERE/quick-actions/build/"*.workflow; do
		name=$(basename "$bundle")
		# Same name but without our marker: it may be the user's own, so keep it.
		if [ -e "$SERVICES/$name" ] && ! /usr/bin/plutil -extract "$OWNER_KEY" raw -o - \
			"$SERVICES/$name/Contents/Info.plist" >/dev/null 2>&1; then
			echo "    WARNING: kept your own \"$name\"; rename or delete it, then run install.sh again" >&2
			continue
		fi
		rm -rf "${SERVICES:?}/$name"
		/usr/bin/ditto "$bundle" "$SERVICES/$name"
		echo "    $name"
	done
	/System/Library/CoreServices/pbs -flush 2>/dev/null || true

	# Restart Finder so both front-ends load.
	# The old extension process may outlive a Finder restart and keep serving
	# stale code — kill it so the next menu click loads the fresh binary.
	pkill -f AFSCFinderExtension.appex 2>/dev/null || true
	killall Finder 2>/dev/null || true
	sleep 3

	echo
	echo "==> installed"
	pluginkit -m -p com.apple.FinderSync -v 2>/dev/null | grep -i afsc || \
		echo "    WARNING: extension is not registered — see docs/FINDINGS.md"
	echo
	echo "Right-click any file or folder outside iCloud Desktop/Documents."
	[ "$COMPRESS_READY" = 1 ] || echo "The compress item does not work yet: applesauce is missing. Run this again to retry."
}

main() {
	local here
	check_macos
	install_command_line_tools
	# Read from a pipe, $0 is the shell and not a file inside the project.
	here=$(cd -- "$(dirname -- "$0")" 2>/dev/null && pwd -P) || here=""
	if [ ! -f "$0" ] || [ ! -f "$here/finder-extension/build.sh" ]; then
		fetch_project
		exec bash "$CLONE/install.sh" </dev/null
	fi
	HERE=$here
	install_applesauce
	install_menu
}

# On the last line, so that a download that breaks off runs nothing.
main
