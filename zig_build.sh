#!/usr/bin/env bash
# Build static musl android-sdk-tools with the zig wrappers.
# Put it next to build.py.
#
#   ./zig_build.sh [arch...] [build.py options] [-- cmake args]
#
#   arch: aarch64 arm x86_64 x86 all, default is all
#   build.py options need the = form for values: --jobs=4 --target=adb
#
#   ./zig_build.sh                     all four archs
#   ./zig_build.sh aarch64 arm         two of them
#   ./zig_build.sh x86 --clean         rebuild from scratch
#   ./zig_build.sh arm -- -DSDK_TERMUX_USB=OFF
#
#   ZIG_BIN: directory of the wrappers, default ~/opt/zig-as-llvm/bin
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZIG_BIN="${ZIG_BIN:-$HOME/opt/zig-as-llvm/bin}"
ALL_ARCHS=(aarch64 arm x86_64 x86)

usage() { sed -n '2,/^set /{/^#/s/^# \{0,1\}//p}' "${BASH_SOURCE[0]}"; }
die() { echo "ERROR: $*" >&2; exit 1; }

# the zig target, which is also the prefix of the wrapper names
zig_target() {
	case "$1" in
	arm) echo arm-linux-musleabihf ;;
	*)   echo "$1-linux-musl" ;;
	esac
}

archs=()
build_args=()
cmake_args=(-DSDK_TERMUX_USB=ON -DRUST_BUILD_STD=ON)

while [ $# -gt 0 ]; do
	case "$1" in
	aarch64 | arm | x86_64 | x86) archs+=("$1") ;;
	all) archs+=("${ALL_ARCHS[@]}") ;;
	-h | --help) usage; exit 0 ;;
	--) shift; cmake_args+=("$@"); break ;;
	-*) build_args+=("$1") ;;
	*) die "unknown arch: $1 (aarch64 arm x86_64 x86 all)" ;;
	esac
	shift
done
[ ${#archs[@]} -gt 0 ] || archs=("${ALL_ARCHS[@]}")

[ -f "$ROOT/build.py" ] || die "build.py not found in $ROOT"

# check all the compilers before the first long build
for arch in "${archs[@]}"; do
	for tool in cc c++; do
		path="$ZIG_BIN/$(zig_target "$arch")-$tool"
		[ -x "$path" ] || die "$path not found, run add-zig-targets.sh"
	done
done

# it would override the target which the wrappers take from their names
unset ZIG_TARGET

# build.py puts the build directory relative to the current directory
cd "$ROOT"
# Ctrl-C stops the whole script, not only the current arch
trap 'exit 130' INT

failed=()
for arch in "${archs[@]}"; do
	prefix="$ZIG_BIN/$(zig_target "$arch")"
	env_args=()
	# 32-bit ARM: the Rust std fails to assemble with several codegen units
	[ "$arch" != arm ] || env_args+=(CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1)

	echo "==================== $arch ===================="
	if ! env ${env_args[@]+"${env_args[@]}"} ./build.py \
		--cc="$prefix-cc" --cxx="$prefix-c++" \
		${build_args[@]+"${build_args[@]}"} \
		-- "${cmake_args[@]}"; then
		failed+=("$arch")
	fi
done

echo "================================================"
for arch in "${archs[@]}"; do
	case " ${failed[*]-} " in
	*" $arch "*) echo "$arch: FAILED" ;;
	*) echo "$arch: ok" ;;
	esac
done
[ ${#failed[@]} -eq 0 ]
