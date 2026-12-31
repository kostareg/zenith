#!/usr/bin/env bash
# Builds the test programs and a FAT32 image holding some of them, for the emulator and hardware tests.
# usage: make_image.sh <compiler> <assembler> <output directory>
set -euo pipefail

zcc=$1
zasm=$2
build=$3
tests=$(cd "$(dirname "$0")" && pwd)
export ZENITH_COMPILER_SYSTEM_INCLUDE_BASE="$tests/../../zenith-libc"

program() { # source output
    "$zcc" "$1" "$build/program.zasm"
    (cd "$build" && "$zasm" program.zasm > /dev/null && mv out.zlf "$2")
}
for source in "$tests"/programs/*.c; do
    name=$(basename "$source" .c)
    program "$source" "$build/$name.zlf"
done

# 512-byte clusters, so that files and directories span several
image="$build/disk.img"
rm -f "$image"
mkfs.fat -F 32 -s 1 -C "$image" 65536 > /dev/null
put() { mcopy -i "$image" "$1" "::$2"; }

# every byte of the pattern files depends on its position, so misplaced clusters show up
awk 'BEGIN { for (i = 0; i < 1000; i++) printf "%04d\n", i }' > "$build/pattern"
head -c 700 "$build/pattern" > "$build/first"
mmd -i "$image" ::bin ::bin/deep ::many
put "$build/first" FIRST.TXT
put "$build/first" GAP.TXT
put "$build/first" AFTER.TXT
mdel -i "$image" ::GAP.TXT
# point the FSInfo next-free hint (sector 1, offset 492) back at the start, so this fills the gap first
printf '\x02\x00\x00\x00' | dd of="$image" bs=1 seek=1004 conv=notrunc status=none
put "$build/pattern" bin/deep/pattern.txt
if [[ $(mshowfat -i "$image" ::bin/deep/pattern.txt) != *,* && $(mshowfat -i "$image" ::bin/deep/pattern.txt) != *"> <"* ]]; then
    echo "FAIL pattern.txt is not fragmented, so the test would not cover that"
    exit 1
fi
: > "$build/empty"
put "$build/empty" EMPTY.TXT
for i in $(seq 1 40); do put "$build/empty" "many/F$i.TXT"; done
put "$build/first" many/LAST.TXT
put "$build/child.zlf" bin/child.zlf
put "$build/grand.zlf" bin/grand.zlf
put "$build/pattern" bin/notzelf.zlf
put "$build/first" "a long file name.txt"

fsck.fat -n "$image" > /dev/null
