#!/usr/bin/env bash
# Builds the toolchain and the emulator, then runs Zenith C programs that read a FAT32 image and load programs from it.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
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
tool emulator zenith-emulator

program() { # source output
    "$build/zcc" "$1" "$build/program.zasm"
    (cd "$build" && ./zasm program.zasm > /dev/null && mv out.zlf "$2")
}
for source in "$root"/zenith-emulator/tests/programs/*.c; do
    name=$(basename "$source" .c)
    program "$source" "$build/$name.zlf"
done

# 512-byte clusters, so that files and directories span several
image="$build/disk.img"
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

expect() { # name expected-output actual-output
    if [[ "$2" != "$3" ]]; then
        printf 'FAIL %s\n--- expected\n%s\n--- got\n%s\n' "$1" "$2" "$3"
        exit 1
    fi
    echo "ok $1"
}

fsck.fat -n "$image" > /dev/null
expect "reading files" "mount 0
FIRST.TXT 700 ok
first.txt 700 ok
/bin/deep/pattern.txt 5000 ok
bin/deep/../deep/./pattern.txt 5000 ok
bin/../FIRST.TXT 700 ok
many/LAST.TXT 700 ok
EMPTY.TXT 0 ok
GAP.TXT -2
nothing.txt -2
bin -3
bin/ -3
FIRST.TXT/ -2
FIRST.TXT/x -2
bin//child.zlf -1
/ -1
toolongname.txt -2
small buffer -7" "$("$build/emulator" --disk "$image" "$build/read.zlf")"

expect "loading programs" "parent
exec missing -2
exec directory -3
exec not zelf -4
child 1234 hello from child
grandchild 4321 done" "$("$build/emulator" --disk "$image" "$build/parent.zlf")"

expect "no disk" "mount -10" "$("$build/emulator" "$build/read.zlf")"

# a FAT16 volume is refused
mkfs.fat -F 16 -C "$build/fat16.img" 65536 > /dev/null
expect "FAT16 volume" "mount -11" "$("$build/emulator" --disk "$build/fat16.img" "$build/read.zlf")"
