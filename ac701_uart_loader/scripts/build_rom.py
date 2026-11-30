#!/usr/bin/env python3

import argparse
from pathlib import Path
import subprocess
import zlib

parser = argparse.ArgumentParser(description="Build the RV64 Boot ROM and preloaded BRAM images.")
parser.add_argument("out", type=Path)
parser.add_argument("--cross-compile", default="riscv64-unknown-elf-")
parser.add_argument("--simulation", action="store_true")
parser.add_argument("--preload-demo", choices=("dot_product_demo", "crc32_demo", "aes128_demo"))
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
        *(source / file for file in files), "-lgcc",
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


if args.preload_demo:
    build_image("boot_test", 4096, "boot_rom.ld", ["boot_jump.S"])
    build_image(args.preload_demo, 65536, "app.ld",
                ["app_start.S", args.preload_demo + ".c", "console.c"],
                ["-march=rv64im_zicsr_zifencei", "-DPRELOADED_DEMO_SIM"])
else:
    build_image("boot_test", 4096, "boot_rom.ld", ["loader_start.S", "loader.c"],
                ["-DUART_DIVISOR=2"] if args.simulation else [])

if args.simulation:
    build_image("test_a", 1024 - 8, "app.ld", ["app_start.S", "upload_demo.c"],
                ['-DMESSAGE="A"'])
    build_image("test_b", 1024 - 8, "app.ld", ["app_start.S", "mmio_test.c", "console.c"])
    for name in ("test_a", "test_b"):
        image = (args.out / (name + ".bin")).read_bytes()
        frame = len(image).to_bytes(4, "little") + zlib.crc32(image).to_bytes(4, "little") + image
        (args.out / (name + ".hex")).write_text("".join(f"{byte:02x}\n" for byte in frame.ljust(1024, b"\0")))
