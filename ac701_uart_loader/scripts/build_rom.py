#!/usr/bin/env python3

import argparse
from pathlib import Path
import subprocess
import zlib

parser = argparse.ArgumentParser(description="Build the RV64 Boot ROM and preloaded BRAM images.")
parser.add_argument("out", type=Path)
parser.add_argument("--cross-compile", default="riscv64-unknown-elf-")
parser.add_argument("--simulation", action="store_true")
args = parser.parse_args()

source = Path(__file__).resolve().parents[1] / "firmware"
args.out.mkdir(parents=True, exist_ok=True)
def build_image(name, capacity, linker, files, flags=()):
    elf = args.out / (name + ".elf")
    binary = args.out / (name + ".bin")
    subprocess.run([
        args.cross_compile + "gcc", "-march=rv64i_zicsr_zifencei", "-mabi=lp64",
        "-mcmodel=medany", "-mno-relax", "-msmall-data-limit=0",
        "-ffreestanding", "-fno-pic", "-Os", "-nostdlib",
        "-Wl,--build-id=none", *flags, "-T", source / linker, "-o", elf,
        *(source / file for file in files),
    ], check=True)
    subprocess.run([args.cross_compile + "objcopy", "-O", "binary", elf, binary], check=True)
    with (args.out / (name + ".dis")).open("w") as listing:
        subprocess.run([args.cross_compile + "objdump", "-d", elf], stdout=listing, check=True)

    image = binary.read_bytes()
    if not 0 < len(image) <= capacity:
        parser.error(f"{name} must fit within {capacity} bytes")
    image = image.ljust(capacity, b"\0")
    with (args.out / (name + ".mem")).open("w") as memory:
        for offset in range(0, len(image), 8):
            memory.write(f"{int.from_bytes(image[offset:offset + 8], 'little'):016x}\n")


build_image("boot_test", 4096, "boot_rom.ld", ["loader_start.S", "loader.c"],
            ["-DUART_DIVISOR=2"] if args.simulation else [])

if args.simulation:
    for name, message in (("test_a", "A"), ("test_b", "B")):
        build_image(name, 65536, "app.ld", ["app_start.S", "upload_demo.c"],
                    [f'-DMESSAGE="{message}"'])
        image = (args.out / (name + ".bin")).read_bytes()
        frame = len(image).to_bytes(4, "little") + zlib.crc32(image).to_bytes(4, "little") + image
        (args.out / (name + ".hex")).write_text("".join(f"{byte:02x}\n" for byte in frame.ljust(1024, b"\0")))
