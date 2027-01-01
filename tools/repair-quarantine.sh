#!/usr/bin/env bash
# Remove com.apple.quarantine marks that an OLD build of this project applied.
#
# Builds before the broker change ran menu scripts inside the sandboxed Finder
# extension. Compression rewrites each file (temp copy + rename), and files
# created by a sandboxed process inherit com.apple.quarantine — so every file
# compressed by such a build was marked. Gatekeeper then refuses to load native
# extensions (.so, .dylib), which is how this surfaced: a virtualenv whose
# .so files all raised "Apple could not verify … is free of malware".
#
# Only marks whose agent field is AFSCFinderExtension are removed. Genuine
# quarantine from browsers, chat apps and the like is left alone — a blanket
# `xattr -dr com.apple.quarantine` would strip those too and quietly weaken
# Gatekeeper on real downloads.
#
# Dry run by default. Pass --apply to make changes.
#
# macOS-only by design.
set -euo pipefail

AGENT="AFSCFinderExtension"
APPLY=0
STATUS=0
declare -a DIRS=()

for arg in "$@"; do
	case "$arg" in
		--apply) APPLY=1 ;;
		-h|--help)
			echo "usage: $(basename "$0") [--apply] <dir>..."
			echo "  Removes com.apple.quarantine marks applied by $AGENT."
			echo "  Without --apply, only reports what would change."
			exit 0
			;;
		-*) echo "unknown option: $arg" >&2; exit 2 ;;
		*)  DIRS+=("$arg") ;;
	esac
done

if (( ${#DIRS[@]} == 0 )); then
	echo "usage: $(basename "$0") [--apply] <dir>..." >&2
	exit 2
fi

for dir in "${DIRS[@]}"; do
	[ -d "$dir" ] || { echo "skip (not a directory): $dir" >&2; continue; }
	echo "==> $dir"

	# find -xattrname is a single-pass predicate; xattr is read in batches so the
	# scan does not fork once per file (that turns minutes into seconds).
	APPLY="$APPLY" AGENT="$AGENT" /usr/bin/perl - "$dir" <<'PERL' || STATUS=1
use strict;
use warnings;

my ($dir)  = @ARGV;
my $apply  = $ENV{APPLY};
my $agent  = $ENV{AGENT};

# A quarantine value: flags;time;agent;id
my $value = qr/[0-9a-fA-F]+;[0-9a-fA-F]*;[^;\n]*(?:;[^\n]*)?/;

sub xattr_p {
	open(my $x, "-|", "xattr", "-p", "com.apple.quarantine", @_) or return "";
	local $/;
	my $out = <$x>;
	close $x;
	return $out // "";
}

# path => value. Names may contain ": " or a newline, so the output is matched
# against the exact paths that were asked for, never split at a separator. A file
# that does not match is read again alone, where the output is only its value.
sub marks {
	my @paths = @_;
	my %mark;
	while (my @chunk = splice(@paths, 0, 400)) {
		if (@chunk > 1) {
			my $out = xattr_p(@chunk);
			for my $path (@chunk) {
				$mark{$path} = $1 if $out =~ /\G\Q$path\E: ($value)\n/gc;
			}
		}
		for my $path (grep { !exists $mark{$_} } @chunk) {
			$mark{$path} = $1 if xattr_p($path) =~ /\A($value)\n?\z/;
		}
	}
	return %mark;
}

sub agent_of { return (split /;/, $_[0])[2] // '' }

sub marked_files {
	open(my $find, "-|", "find", $dir, "-type", "f", "-xattrname", "com.apple.quarantine", "-print0")
		or die "find failed: $!";
	local $/ = "\0";
	my @files = <$find>;
	chomp @files;
	close $find;
	return @files;
}

my (@ours, %other);
my @files = marked_files();
my %mark = marks(@files);
for my $path (@files) {
	my $who = exists $mark{$path} ? agent_of($mark{$path}) : '';
	if ($who eq $agent) { push @ours, $path } else { $other{$who || '(unknown)'}++ }
}

printf "    marked by %s: %d\n", $agent, scalar @ours;
printf "    left alone: %s\n",
	(%other ? join(", ", map { "$_ ($other{$_})" } sort keys %other) : "none");

exit 0 unless @ours;

unless ($apply) {
	print "    dry run — pass --apply to remove them\n";
	exit 0;
}

my @todo = @ours;
while (my @chunk = splice(@todo, 0, 400)) {
	system("xattr", "-d", "com.apple.quarantine", @chunk);
}

# Count what is really gone, not what was asked for.
my %still = map { $_ => 1 } marked_files();
my @left = grep { $still{$_} } @ours;
printf "    removed: %d\n", @ours - @left;
if (@left) {
	printf "    could not remove: %d\n", scalar @left;
	print "      $_\n" for @left[0 .. ($#left > 9 ? 9 : $#left)];
	exit 1;
}
PERL
done

if (( APPLY == 0 )); then
	echo
	echo "Nothing changed. Re-run with --apply to remove the marks."
fi
exit "$STATUS"
