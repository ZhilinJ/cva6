# CVA6 UART Loader on AC701

The AC701 Artix-7 `xc7a200tfbg676-2` design uses the repository's
`cv64a6_imafdc_sv39` configuration and a shared 40 MHz CPU and AXI clock.

| Address | Function |
| --- | --- |
| `0x00010000–0x00010FFF` | Boot ROM, reset entry and loader firmware |
| `0x10000000–0x10000FFF` | APB UART, registers at four-byte spacing |
| `0x40000000` | Test status register |
| `0x80000000–0x8000FFFF` | Application BRAM. The upper 4 KiB is reserved for stack. |

The ROM waits for a UART upload after SW8 reset. The host sends `U`, waits
for `R`, then sends the 32-bit little-endian length and CRC32. Each block
of up to 64 bytes is preceded by an `R` reply. The ROM writes the image
into BRAM, verifies CRC32 by reading it back, executes `fence.i`, sends
`K` and jumps to the application. `L`, `C` and `T` indicate invalid length,
CRC mismatch and receive timeout. Valid images are 4 bytes through 60 KiB.
The SoC marks UART and application BRAM as non-idempotent in the CVA6
configuration to serialize accesses during loading and execution.

## Vivado and simulation

Requires Vivado on PATH, Python 3 and the `riscv64-unknown-elf-` GNU toolchain.

```bash
mkdir -p build
cd build
vivado -mode batch -source ../scripts/build.tcl -tclargs sim
vivado -mode batch -source ../scripts/build.tcl -tclargs project
```

Simulation sends UART frames to the FPGA RX pin and checks replies at TX.
It exercises a bad CRC and two different RV64 applications. Its separate
Boot ROM uses divisor 2 to shorten simulation. The GUI project uses divisor
22 for a 115200-baud 8N1 terminal.

Open `build/uart_loader/project/cva6_ac701.xpr`, then run synthesis,
implementation and bitstream generation in Vivado and program over JTAG.

## Load software

From the project directory:

```bash
make c-to-bin
sudo make upload PORT=/dev/ttyUSB2
```

Close any serial terminal before uploading. Press and release SW8 to return
to the loader for each upload. The default demo prints `CVA6 UART BIN PASS`.
Use `make c-to-bin APP=path/to/app.c` and
`sudo make upload PORT=/dev/ttyUSB2 BIN=build/download/app.bin` for other
apps. C applications use the existing startup and linker script at `0x80000000`.
