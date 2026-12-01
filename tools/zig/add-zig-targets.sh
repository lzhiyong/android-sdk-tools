#!/bin/sh
# Add the arm, x86 and x86_64 musl wrappers next to aarch64-linux-musl-cc,
# and build mimalloc.o for these and aarch64 when the mimalloc sources are given.
#
#   sh add-zig-targets.sh [-b <bin dir>] [-m <mimalloc source dir>]
#
#   -b  default: ~/opt/zig-as-llvm/bin
#   -m  the mimalloc sources, or $MIMALLOC_SRC
#
#   $MI_CFLAGS replaces the compile flags of mimalloc.o
set -eu

BIN="$HOME/opt/zig-as-llvm/bin"
SRC="${MIMALLOC_SRC:-}"
while getopts b:m: opt; do
	case "$opt" in
	b) BIN="$OPTARG" ;;
	m) SRC="$OPTARG" ;;
	*) echo "usage: $0 [-b <bin dir>] [-m <mimalloc source dir>]" >&2; exit 1 ;;
	esac
done
shift $((OPTIND - 1))
[ $# -eq 0 ] || { echo "ERROR: unknown argument: $1" >&2; exit 1; }

BASE=aarch64-linux-musl-cc
TARGETS="aarch64-linux-musl arm-linux-musleabihf x86-linux-musl x86_64-linux-musl"
MI_DEFAULT="-O3 -DNDEBUG -fPIC -DMI_STATIC_LIB -DMI_MALLOC_OVERRIDE -DMI_LIBC_MUSL=1"
MI_DEFAULT="$MI_DEFAULT -ftls-model=local-dynamic -fno-builtin-malloc"
MI_CFLAGS="${MI_CFLAGS:-$MI_DEFAULT}"

[ -f "$BIN/$BASE" ] || { echo "ERROR: $BIN/$BASE not found" >&2; exit 1; }
if [ -n "$SRC" ] && [ ! -f "$SRC/src/static.c" ]; then
	echo "ERROR: $SRC/src/static.c not found" >&2
	exit 1
fi

# the wrappers take the zig target from their own name
unset ZIG_TARGET

for target in $TARGETS; do
	for tool in cc c++ ar ranlib; do
		dest="$BIN/$target-$tool"
		# never relink the base wrapper itself, keep the existing aarch64 tools
		[ "$target-$tool" != "$BASE" ] || continue
		if [ "$target" = aarch64-linux-musl ] && { [ -e "$dest" ] || [ -h "$dest" ]; }; then
			continue
		fi
		# keep files which are not symlinks
		if [ -e "$dest" ] && [ ! -h "$dest" ]; then
			echo "skip $dest (already exists)"
			continue
		fi
		ln -sf "$BASE" "$dest"
		echo "$dest -> $BASE"
	done

	[ -n "$SRC" ] || continue
	out="$BIN/../lib/$target"
	mkdir -p "$out"
	echo "building $out/mimalloc.o"
	# shellcheck disable=SC2086
	"$BIN/$target-cc" $MI_CFLAGS -I "$SRC/include" -c "$SRC/src/static.c" -o "$out/mimalloc.o"
done

[ -n "$SRC" ] || echo "mimalloc.o not built, use -m <mimalloc source dir>"
