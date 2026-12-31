#!/usr/bin/env bash
# Builds the toolchain and the emulator, then runs Zenith C programs that read a FAT32 image and load programs from it,
# and boots the kernel shell from the image through the boot ROM.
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

for name in magic namelen reserved padding codesize entry; do
    if "$build/emulator" "$build/$name.zlf" > /dev/null 2>&1; then
        echo "FAIL the emulator loaded a program with a bad $name"
        exit 1
    fi
done
echo "ok bad programs refused"

# a volume too small to be FAT32: shrink total_secs to 60000
cp "$build/disk.img" "$build/small.img"
printf '\x60\xea\x00\x00' | dd of="$build/small.img" bs=1 seek=32 conv=notrunc status=none
expect "too few clusters" "mount -11" "$("$build/emulator" --disk "$build/small.img" "$build/read.zlf")"

"$build/zasm" -o "$build/loader.zlf" "$root/zenith-hardware/boot/loader.zasm" > /dev/null

boot() { # image [typed text]; file sizes change with the programs, so they are replaced
    "$build/emulator" --rom "$build/loader.zlf" --disk "$1" --type "${2:-}" | sed -E 's/  [0-9]+$/  N/'
}

commands=$'help\nls\nls bin\nls bin/deep\nls first.txt\nls none\nnothing\nrun none\nrun bin\n'
for name in magic namelen reserved padding codesize entry; do
    commands+="run bad/$name.zlf"$'\n'
done
commands+=$'run bin/child.zlf\n'
expect "shell" "$(cat "$tests/expected/shell.txt")" "$(boot "$build/disk.img" "$commands")"
expect "listing a long directory" 41 "$(boot "$build/disk.img" $'ls many\n' | grep -c '\.TXT  N$')"

expect "boot without a card" "no card" "$("$build/emulator" --rom "$build/loader.zlf")"
expect "boot from FAT16" "not FAT32" "$(boot "$build/fat16.img")"
cp "$build/disk.img" "$build/broken.img"
mdel -i "$build/broken.img" ::KERNEL.ZLF
expect "boot without a kernel" "no KERNEL.ZLF" "$(boot "$build/broken.img")"
mcopy -i "$build/broken.img" "$build/magic.zlf" ::KERNEL.ZLF
expect "boot a bad kernel" "bad kernel" "$(boot "$build/broken.img")"
head -c 1000 "$build/KERNEL.ZLF" > "$build/short.zlf"
mcopy -o -i "$build/broken.img" "$build/short.zlf" ::KERNEL.ZLF
expect "boot a truncated kernel" "bad kernel" "$(boot "$build/broken.img")"
