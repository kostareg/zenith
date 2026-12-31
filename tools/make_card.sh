#!/usr/bin/env bash
# Writes a FAT32 card image holding the kernel and some programs. Run inside `nix develop`.
# usage: tools/make_card.sh [<image>]    (default: card.img)
# Add your own programs afterwards with mtools: mcopy -i card.img program.zlf ::bin/program.zlf
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
image=${1:-card.img}
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cxx=${CXX:-g++}
export ZENITH_COMPILER_SYSTEM_INCLUDE_BASE="$root/zenith-libc"

tool() { # name directory
    "$cxx" -std=c++20 -O1 -I "$root/$2/lib/$2/include" "$root/$2"/lib/"$2"/src/zenith/*.cpp \
        "$root/$2"/apps/"$2"/src/main.cpp -o "$build/$1"
}
tool zcc zenith-compiler
tool zasm zenith-assembler

program() { # source output name
    "$build/zcc" "$1" "$build/program.zasm"
    "$build/zasm" -o "$2" --name "$3" "$build/program.zasm" > /dev/null
}
program "$root/zenith-kernel/main.c" "$build/KERNEL.ZLF" kernel
program "$root/zenith-kernel/programs/hello.c" "$build/hello.zlf" hello

rm -f "$image"
mkfs.fat -F 32 -s 1 -C "$image" 65536 > /dev/null
mcopy -i "$image" "$build/KERNEL.ZLF" ::KERNEL.ZLF
mmd -i "$image" ::bin
mcopy -i "$image" "$build/hello.zlf" ::bin/hello.zlf
echo "wrote $image"
