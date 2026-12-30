#!/usr/bin/env python3
"""Send a Zelf program to the boot loader over a serial port, then print its output.

The loader only runs after configuration, so press PROGRAM before loading
another program.
"""

import argparse
import os
import sys
import termios


def open_port(path):
    port = os.open(path, os.O_RDWR | os.O_NOCTTY)
    attributes = termios.tcgetattr(port)
    attributes[0] = 0                                               # input: raw
    attributes[1] = 0                                               # output: raw
    attributes[2] = termios.CS8 | termios.CREAD | termios.CLOCAL    # 8N1
    attributes[3] = 0                                               # no echo or line editing
    attributes[4] = attributes[5] = termios.B115200
    attributes[6][termios.VMIN] = 1
    attributes[6][termios.VTIME] = 0
    termios.tcsetattr(port, termios.TCSAFLUSH, attributes)
    return port


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("port", help="serial port, for example /dev/ttyACM0")
    parser.add_argument("program", help="Zelf file")
    arguments = parser.parse_args()

    with open(arguments.program, "rb") as file:
        image = file.read()
    if not image.startswith(b"ZELF"):
        sys.exit(f"{arguments.program} is not a Zelf file")

    port = open_port(arguments.port)
    sent = 0
    while sent < len(image):
        sent += os.write(port, image[sent:])
    termios.tcdrain(port)
    print(f"sent {len(image)} bytes, press Ctrl-C to stop", file=sys.stderr)

    try:
        while True:
            sys.stdout.buffer.write(os.read(port, 256))
            sys.stdout.flush()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
