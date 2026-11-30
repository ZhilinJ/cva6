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

Open `build/uart_loader/project_aes/cva6_ac701.xpr`, then run synthesis,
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

## AXI4-Lite MMIO smoke test

The 4 KiB window at `0x50003000` routes CVA6's 64-bit AXI requests
to a 32-bit AXI4-Lite peripheral through an adapter for aligned,
single-beat 8-, 16- and 32-bit accesses. The window is uncached and non-idempotent. Two scratch registers
at offsets `0x0` and `0x4` reset to zero and support byte write strobes.
Accesses within the window but outside the two register words return an AXI slave error.

The UART simulation uploads this test as its second application. It checks
both 32-bit data lanes of the CPU bus and byte accesses to both registers.

After programming the matching bitstream and pressing SW8, run from this
directory:

```bash
make c-to-bin APP=firmware/mmio_test.c
sudo make upload PORT=/dev/ttyUSB2 BIN=build/download/mmio_test.bin
```

The expected UART output is `MMIO PASS`.

## Dot product accelerator

The AXI4-Lite dot product peripheral uses the 4 KiB window at `0x50000000`.
It accepts aligned 32-bit writes with all byte strobes asserted and returns
the signed 64-bit accumulator as two 32-bit words.

| Offset | Register |
| --- | --- |
| `0x00` | Signed operand A |
| `0x04` | Signed operand B |
| `0x08` | Command (1 multiply-accumulate, 2 clear) |
| `0x0C` | Status (bit 0 busy) |
| `0x10` | Accumulator low word |
| `0x14` | Accumulator high word |

Run the CVA6 firmware simulation using `sim-dot` instead of `sim` in the
Vivado batch command above. It boots the demo from preloaded BRAM and checks
the result printed over the simulated UART.

After building and programming the FPGA and pressing SW8, run from this
directory:

```bash
make c-to-bin APP=firmware/dot_product_demo.c APP_FLAGS=-march=rv64im_zicsr_zifencei
sudo make upload PORT=/dev/ttyUSB2 BIN=build/download/dot_product_demo.bin
```

The M extension lets the timed software path use CVA6's multiply instruction.
The demo compares software and hardware results for positive and mixed-sign
inputs. Expected results are 56 and -20, followed by `DOT PRODUCT PASS`.

## CRC32 accelerator

CRC32 uses the 4 KiB window at `0x50001000`. All writes are aligned
32-bit MMIO accesses with all four strobes asserted. The register selects
how many input bytes the peripheral consumes.

| Offset | Register |
| --- | --- |
| `0x00` | CTRL, write 1 to initialize the CRC state |
| `0x04` | DATA8, consume bits [7:0] |
| `0x08` | DATA32, consume four bytes in least-significant-byte-first order |
| `0x0C` | RESULT, read the finalized CRC32 |

Run `sim-crc` in the Vivado batch command to test the firmware from
preloaded BRAM. Run `sim-dot` to reproduce the dot product regression on
the same SoC.

After generating and programming the bitstream from the CRC32 project,
press SW8 and run from this directory:

The diagnostic build passed all six cases on the board. The quiet build can stall between cases.

```bash
make c-to-bin APP=firmware/crc32_demo.c APP_FLAGS='-march=rv64im_zicsr_zifencei -DCRC32_DIAGNOSTICS' BIN=build/download/crc32_diag.bin
sudo make upload PORT=/dev/ttyUSB2 BIN=build/download/crc32_diag.bin
```

The demo prints results and cycle counts for software, DATA8, and DATA32
with a DATA8 tail. Expected output ends with `CRC32 PASS`.

## AES-128 accelerator

AES-128 uses the AXI4-Lite window at `0x50002000`. The control and status
registers are at offsets `0x00` and `0x04`. Key, plaintext, and ciphertext
start at offsets `0x08`, `0x18`, and `0x28`, respectively. Each block
occupies four 32-bit words in most-significant-word-first order. Within
each word, the first byte occupies bits [31:24].

Run `sim-aes` in the Vivado batch command to test two known-answer vectors
and same-key batches of 1, 4, and 16 blocks with preloaded firmware.

After programming the AES project bitstream and pressing SW8, run from
this directory:

```bash
make c-to-bin APP=firmware/aes128_demo.c APP_FLAGS=-march=rv64im_zicsr_zifencei
sudo make upload PORT=/dev/ttyUSB2 BIN=build/download/aes128_demo.bin
```

The expected output includes `AES-128 PASS` and `AES-128 BATCH PASS`.
