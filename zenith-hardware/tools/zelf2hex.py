#!/usr/bin/env python3
"""Turn the code of a Zelf program into a $readmemh image for the boot ROM."""

import struct
import sys

HEADER = struct.Struct("<4sB3s8sQQQ")
ROM_BYTES = 4096


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: zelf2hex.py <input.zelf> <output.hex>")

    with open(sys.argv[1], "rb") as file:
        image = file.read()
    magic, _, _, _, data_size, code_size, entry_off = HEADER.unpack_from(image)
    if magic != b"ZELF":
        sys.exit("not a Zelf file")
    if data_size != 0 or entry_off != 0:
        sys.exit("a ROM program cannot have a data section, and starts at its first instruction")
    code = image[HEADER.size : HEADER.size + code_size]
    if len(code) > ROM_BYTES:
        sys.exit(f"program is {len(code)} bytes, the ROM holds {ROM_BYTES}")

    code = code.ljust(ROM_BYTES, b"\0")
    with open(sys.argv[2], "w") as file:
        for offset in range(0, ROM_BYTES, 8):
            file.write(f"{int.from_bytes(code[offset:offset + 8], 'little'):016x}\n")


if __name__ == "__main__":
    main()
