#!/usr/bin/env bash
# Builds the toolchain and the emulator, then runs Zenith C programs that read a FAT32 image and load programs from it.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cxx=${CXX:-g++}
tests="$root/zenith-emulator/tests"

tool() { # name directory
    "$cxx" -std=c++20 -O1 -I "$root/$2/lib/$2/include" "$root/$2"/lib/"$2"/src/zenith/*.cpp \
        "$root/$2"/apps/"$2"/src/main.cpp -o "$build/$1"
}
tool zcc zenith-compiler
tool zasm zenith-assembler
tool emulator zenith-emulator

"$tests/make_image.sh" "$build/zcc" "$build/zasm" "$build"

expect() { # name expected-output actual-output
    if [[ "$2" != "$3" ]]; then
        printf 'FAIL %s\n--- expected\n%s\n--- got\n%s\n' "$1" "$2" "$3"
        exit 1
    fi
    echo "ok $1"
}

expect "reading files" "$(cat "$tests/expected/read.txt")" \
    "$("$build/emulator" --disk "$build/disk.img" "$build/read.zlf")"
expect "loading programs" "$(cat "$tests/expected/parent.txt")" \
    "$("$build/emulator" --disk "$build/disk.img" "$build/parent.zlf")"

expect "no disk" "mount -10" "$("$build/emulator" "$build/read.zlf")"

# a FAT16 volume is refused
mkfs.fat -F 16 -C "$build/fat16.img" 65536 > /dev/null
expect "FAT16 volume" "mount -11" "$("$build/emulator" --disk "$build/fat16.img" "$build/read.zlf")"
