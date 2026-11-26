#!/usr/bin/env python3
"""Upload an AC701 BRAM application using the loader on J17."""

import argparse
import os
from pathlib import Path
import select
import struct
import sys
import termios
import tty
import zlib

BLOCK_BYTES = 64
MAX_BYTES = 60 * 1024
REPLY_TIMEOUT = 5
ERRORS = {
    b"L": "The loader rejected the application size",
    b"C": "CRC32 verification failed on the board",
    b"T": "The loader timed out waiting for data. Please retry",
}


def write_all(fd, data):
    while data:
        written = os.write(fd, data)
        if written == 0:
            raise OSError("Could not write to the serial port")
        data = data[written:]


def expect_reply(fd, expected):
    ready, _, _ = select.select([fd], [], [], REPLY_TIMEOUT)
    if not ready:
        raise TimeoutError("Timed out waiting for a reply. Make sure the loader is programmed, then press SW8 and retry")
    reply = os.read(fd, 1)
    if reply != expected:
        raise OSError(ERRORS.get(reply, f"Unexpected loader reply {reply!r}. Expected {expected!r}"))


def upload(fd, image):
    write_all(fd, b"U")
    expect_reply(fd, b"R")
    write_all(fd, struct.pack("<II", len(image), zlib.crc32(image)))
    print(f"Uploading {len(image)} bytes", file=sys.stderr, flush=True)
    for offset in range(0, len(image), BLOCK_BYTES):
        expect_reply(fd, b"R")
        if offset and offset % 4096 == 0:
            print(f"Board received {offset}/{len(image)} bytes", file=sys.stderr, flush=True)
        write_all(fd, image[offset:offset + BLOCK_BYTES])
    expect_reply(fd, b"K")


def monitor(fd, message="Upload verified. Starting the application. Press Ctrl+C to exit the serial console."):
    keyboard = sys.stdin.fileno()
    original = termios.tcgetattr(keyboard)
    print(message, file=sys.stderr, flush=True)
    try:
        tty.setcbreak(keyboard)
        while True:
            ready, _, _ = select.select([fd, keyboard], [], [])
            if fd in ready:
                data = os.read(fd, 4096)
                if not data:
                    raise OSError("Serial port disconnected")
                sys.stdout.buffer.write(data)
                sys.stdout.buffer.flush()
            if keyboard in ready:
                data = os.read(keyboard, 1)
                if not data:
                    return
                write_all(fd, data)
    finally:
        termios.tcsetattr(keyboard, termios.TCSANOW, original)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="Serial port for J17, for example /dev/ttyUSB2")
    parser.add_argument("image", type=Path, help="BIN file linked with app.ld")
    parser.add_argument("--no-monitor", action="store_true", help="Exit after the board acknowledges the upload")
    args = parser.parse_args()
    try:
        with args.image.open("rb") as image_file:
            image = image_file.read(MAX_BYTES + 1)
        if not 4 <= len(image) <= MAX_BYTES:
            raise ValueError(f"BIN size must be between 4 and {MAX_BYTES} bytes")

        fd = os.open(args.port, os.O_RDWR | os.O_NOCTTY)
        try:
            original = termios.tcgetattr(fd)
            try:
                settings = termios.tcgetattr(fd)
                settings[:6] = [
                    0, 0, termios.CS8 | termios.CREAD | termios.CLOCAL,
                    0, termios.B115200, termios.B115200,
                ]
                settings[6][termios.VMIN] = 1
                settings[6][termios.VTIME] = 0
                termios.tcsetattr(fd, termios.TCSAFLUSH, settings)
                upload(fd, image)
                if not args.no_monitor and sys.stdin.isatty():
                    monitor(fd)
                else:
                    print(f"Board verified {len(image)} bytes. CRC32 check passed.")
            finally:
                termios.tcsetattr(fd, termios.TCSANOW, original)
        finally:
            os.close(fd)
    except KeyboardInterrupt:
        return 130
    except (OSError, ValueError, termios.error) as exc:
        print(f"Upload failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
