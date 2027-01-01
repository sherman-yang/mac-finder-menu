# Finder Quick Action — "Compress (APFS Transparent)"
# macOS-only by design: BSD stat/du, /sbin/mount, zsh idioms and osascript are intentional.
emulate -L zsh
zmodload -F zsh/stat b:zstat

# The first one found is used; install.sh puts its own copy in the last place.
APPLESAUCE=""
for candidate in /opt/homebrew/bin/applesauce /usr/local/bin/applesauce \
	"$HOME/Library/Application Support/mac-finder-menu/bin/applesauce"; do
	[[ -x $candidate ]] && { APPLESAUCE=$candidate; break }
done
SF_RESTRICTED=0x80000     # SIP flag on /System, /usr, /bin, /sbin

alert() {
	/usr/bin/osascript - "$1" "$2" <<'OSA'
on run argv
	display alert (item 1 of argv) message (item 2 of argv) buttons {"OK"} default button "OK"
end run
OSA
}

human() {  # KiB -> human readable
	/usr/bin/awk -v k="$1" 'BEGIN {
		b = k * 1024; split("B KB MB GB TB PB", u, " "); i = 1
		while (b >= 1024 && i < 6) { b /= 1024; i++ }
		printf "%.1f %s", b, u[i]
	}'
}

disk_kb() {  # summed on-disk KiB for every argument
	local total=0 v p
	for p in "$@"; do
		v=$(/usr/bin/du -sk "$p" 2>/dev/null | /usr/bin/tail -1 | /usr/bin/cut -f1)
		total=$(( total + ${v:-0} ))
	done
	print -r -- $total
}

# --- mount table, read once ------------------------------------------------
# `mount` prints e.g.  /dev/disk3s1s1 on / (apfs, sealed, local, read-only)
typeset -a MP_POINTS MP_TYPES
load_mounts() {
	local line rest m t
	while IFS= read -r line; do
		rest=${line#* on }
		m=${rest%% \(*}
		t=${rest#*\(}
		t=${t%%,*}
		t=${t%%\)*}
		MP_POINTS+=("$m")
		MP_TYPES+=("$t")
	done < <(/sbin/mount)
}

mount_of() {  # -> "mountpoint<TAB>fstype" for the longest mount point containing $1
	# NB: do not name the local `path` — in zsh that is the special array tied to
	# $PATH, and ${path[...]} would subscript the array instead of the string.
	local tgt=$1 best="" bestt="" m i
	for (( i = 1; i <= $#MP_POINTS; i++ )); do
		m=$MP_POINTS[i]
		# "$m" is quoted so metacharacters in mount point names stay literal
		if [[ $m == "/" || $tgt == "$m" || $tgt == "$m"/* ]]; then
			if (( $#m >= $#best )); then
				best=$m
				bestt=$MP_TYPES[i]
			fi
		fi
	done
	print -r -- "$best	$bestt"
}

mount_inside() {  # -> first mount point below $1, empty if there is none
	local m
	for m in $MP_POINTS; do
		[[ $m == "$1"/* ]] && { print -r -- "$m"; return }
	done
}

is_restricted() {  # SIP-protected?
	local f
	f=$(/usr/bin/stat -f %f "$1" 2>/dev/null) || return 1
	[[ -n $f ]] || return 1
	(( f & SF_RESTRICTED ))
}

# --- files currently open for writing --------------------------------------
# Compression replaces a file by writing a temp copy and renaming over it, which
# swaps the inode. A process holding the file open for WRITING goes on writing to
# the detached old inode: those writes vanish when it closes, and for a SQLite
# set (db + -wal + -shm) that is corruption. Readers are safe — an existing fd
# keeps reading consistent old data — so only w/u modes are excluded.
#
# There is no cheap "who has THIS file open" query on macOS — lsof answers it by
# walking every process's fd table, the same cost as listing everything. So the
# check cannot literally run per file. Instead the snapshot is refreshed between
# batches once it is older than SNAP_TTL seconds, which keeps each file's check
# at most a few seconds stale (batch time + TTL) instead of as stale as the whole
# run.
#
# -n -P -l are load bearing: without them lsof does reverse DNS and port/user
# lookups unrelated to files, costing ~13 s instead of ~0.4 s (measured).
#
# Files are matched by device and inode, never by path: lsof prints the resolved
# path and escapes backslashes and, without a UTF-8 locale, every non-ASCII
# character, so its text can differ from the path Finder handed over.
#
# Two limits by design: a file opened inside the residual window is still not
# covered (a race, where without the guard it was a certainty); and an
# unprivileged lsof cannot see files held open by root daemons.
SNAP_TTL=${AFSC_SNAP_TTL:-5}
typeset -A open_writers st
snap_taken=0

refresh_open_writers() {  # fails when the open files cannot be listed
	local now=$(/bin/date +%s)
	(( now - snap_taken < SNAP_TTL )) && return 0
	open_writers=()
	local line listed=0
	while IFS= read -r line; do
		if [[ $line == listed ]]; then
			listed=1
		else
			# lsof prints the device in hex, zstat in decimal
			open_writers[$(( ${line%%:*} )):${line#*:}]=1
		fi
	done < <(/usr/sbin/lsof -n -P -l -u "$UID" -F aDi 2>/dev/null \
		| /usr/bin/awk '
			/^f/ { mode = ""; dev = "" }
			/^a/ { mode = substr($0, 2) }
			/^D/ { dev = substr($0, 2) }
			/^i/ { if (dev == "") next
			       seen = 1
			       if (mode == "w" || mode == "u") print dev ":" substr($0, 2) }
			END  { if (seen) print "listed" }')
	# This very script has files open, so an empty list means lsof did not work.
	(( listed )) || return 1
	snap_taken=$now
}

(( $# )) || exit 0

if [[ -z $APPLESAUCE ]]; then
	alert "applesauce not found" "Run the install command of mac-finder-menu again. It installs applesauce:
https://github.com/sherman-yang/mac-finder-menu#install"
	exit 1
fi

load_mounts

# --- classify the selection ------------------------------------------------
typeset -a targets skipped
home_real=${HOME:A}

for p in "$@"; do
	rp=${p:A}
	name=${p:t}
	[[ -n $name ]] || name=$rp     # basename of "/" is empty

	if is_restricted "$rp"; then
		skipped+=("$name — SIP-protected system path")
		continue
	fi

	info=$(mount_of "$rp")
	mp=${info%%	*}
	ft=${info##*	}

	if [[ $rp == "/" || ( -n $mp && $rp == $mp ) ]]; then
		skipped+=("$name — volume root, too broad")
		continue
	fi

	# the home folder is also reachable below the Data volume's mount point
	vis=${rp#/System/Volumes/Data}
	if [[ $vis == $home_real ]]; then
		skipped+=("$name — home folder root, too broad")
		continue
	fi

	if [[ $home_real == "$vis"/* ]]; then
		skipped+=("$name — contains your home folder, too broad")
		continue
	fi

	inner=$(mount_inside "$rp")
	if [[ -n $inner ]]; then
		skipped+=("$name — contains the mounted volume $inner, too broad")
		continue
	fi

	if [[ $ft != apfs && $ft != hfs ]]; then
		skipped+=("$name — ${ft:-unknown} volume, no APFS/HFS+ compression")
		continue
	fi

	targets+=("$p")
done

skip_block=""
if (( $#skipped )); then
	skip_block=$'\n'"Skipped $#skipped item(s):"$'\n'
	for s in $skipped; do skip_block+="• $s"$'\n'; done
fi

if (( $#targets == 0 )); then
	alert "Nothing to compress" "Every selected item was skipped.
${skip_block}"
	exit 0
fi

# --- enumerate candidate files ----------------------------------------------
# Enumerating here rather than handing directories to applesauce is what makes
# the open-writer exclusion possible at all. It also skips already-compressed
# files at the find layer, so re-runs do less work. NUL-delimited, so paths with
# spaces and newlines survive.
find_errors=$(/usr/bin/mktemp -t compress) || exit 1
trap '/bin/rm -f "$find_errors"' EXIT
typeset -a files unreadable
files=("${(@0)$(/usr/bin/find "${targets[@]}" -type f ! -flags compressed -print0 2>"$find_errors")}")
# NUL-splitting leaves one empty element for an empty stream — drop empties.
files=(${files:#})

unreadable=("${(@f)$(/bin/cat "$find_errors")}")
unreadable=(${unreadable:#})
if (( $#unreadable )); then
	skip_block+="Could not read $#unreadable folder(s) or item(s):"$'\n'
	for s in "${(@)unreadable[1,5]}"; do skip_block+="• ${s#find: }"$'\n'; done
	(( $#unreadable > 5 )) && skip_block+="• … and $(( $#unreadable - 5 )) more"$'\n'
fi

if (( $#files == 0 )); then
	alert "Nothing to compress" "Found no uncompressed files in the selection.
${skip_block}"
	exit 0
fi

# --- compress in batches, re-checking open writers between them --------------
# Each batch is filtered against a snapshot at most SNAP_TTL seconds old, so a
# file's check happens moments before its compression, not at the start of a
# possibly long run. BATCH keeps each applesauce invocation well under ARG_MAX
# (getconf ARG_MAX = 1 MB; 500 paths ≈ 75 KB at typical lengths).
BATCH=${AFSC_BATCH:-500}
before=$(disk_kb "${targets[@]}")

open_skipped=0
gone=0
compressed_count=0
guard_failed=0
rc=0
output=""
typeset -a batch eligible

for (( i = 1; i <= $#files; i += BATCH )); do
	batch=("${(@)files[i, i + BATCH - 1]}")
	# Without the list nothing protects a file that is being written: stop here.
	refresh_open_writers || { guard_failed=1; break }

	eligible=()
	for f in "${batch[@]}"; do
		if ! zstat -LH st -- "$f" 2>/dev/null; then
			(( gone++ ))        # cannot be identified, so it cannot be checked
		elif [[ -n ${open_writers[$st[device]:$st[inode]]-} ]]; then
			(( open_skipped++ ))
		else
			eligible+=("$f")
		fi
	done
	(( $#eligible )) || continue

	batch_out=$("$APPLESAUCE" compress --verify "${eligible[@]}" 2>&1)
	if (( $? != 0 )); then
		rc=1
		output=$batch_out       # keep the most recent failure for the alert
	fi
	(( compressed_count += $#eligible ))
done

after=$(disk_kb "${targets[@]}")

if (( open_skipped > 0 )); then
	skip_block+="Skipped $open_skipped file(s) open for writing"$'\n'
fi
if (( gone > 0 )); then
	skip_block+="Skipped $gone file(s) that disappeared or could not be read"$'\n'
fi

if (( guard_failed )); then
	alert "Compression stopped" "Could not list the files that are open for writing, so the remaining files were left alone.
Files handed to applesauce before that: $compressed_count of $#files
${skip_block}"
	exit 1
fi

if (( compressed_count == 0 )); then
	alert "Nothing to compress" "Every uncompressed file in the selection was skipped.
${skip_block}"
	exit 0
fi

# What is still uncompressed now, besides the files skipped above. "-compressed"
# tests the one flag; without the dash find wants no other flag to be set.
count_files() { /usr/bin/find "${targets[@]}" -type f "$@" -print0 2>/dev/null | /usr/bin/tr -dc '\0' | /usr/bin/wc -c }
left=$(( $(count_files ! -flags -compressed) - open_skipped ))
locked=$(( $(count_files ! -flags -compressed -flags +uchg,schg) ))
if (( left > 0 )); then
	skip_block+="Not compressed: $left file(s) — no space to gain, or not possible"$'\n'
	(( locked > 0 )) && skip_block+="• $locked of the uncompressed files are locked"$'\n'
fi

if (( rc != 0 )); then
	alert "Compression failed" "$output
${skip_block}"
	exit 1
fi

saved=$(( before - after ))
(( saved < 0 )) && saved=0
pct=$(/usr/bin/awk -v b="$before" -v s="$saved" 'BEGIN { printf "%.1f", (b > 0 && s > 0) ? s * 100.0 / b : 0 }')

names=""
for p in "${targets[@]:0:10}"; do names+="• ${p:t}"$'\n'; done
(( $#targets > 10 )) && names+="• … and $(( $#targets - 10 )) more"$'\n'

alert "Compressed $#targets item(s)" "${names}
Before:   $(human $before)
After:    $(human $after)
Saved:    $(human $saved)   (${pct}%)
${skip_block}
Editing a file drops its compression — re-run this action after changes.
Undo with:  ${(q-)APPLESAUCE} decompress <path>"
