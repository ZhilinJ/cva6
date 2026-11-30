# AC701 / CVA6 固件编译和上传命令

以下命令都从 CVA6 仓库根目录运行。

```bash
cd /home/zhilin/cva6
```

先通过 JTAG 烧录支持目标测试的 bitstream。当前包含 Dot Product、CRC32 和 AES-128 的 Vivado 工程是 [cva6_ac701.xpr](build/uart_loader/project_aes/cva6_ac701.xpr)。

每次上传前退出占用串口的程序，并按下后松开 SW8，让板卡回到 UART Loader。示例串口为 `/dev/ttyUSB2`，如有变化请替换。测试完成后按 `Ctrl+C` 退出串口控制台，Make 显示 `Interrupt` 属于正常现象。

`c-to-bin` 将指定 C 程序编译为 `ac701_uart_loader/build/download/` 下的同名 BIN。`upload` 通过串口发送指定 BIN。使用 `make -C ac701_uart_loader` 时，`APP` 和 `BIN` 的相对路径都以该工程目录为起点。

## `upload_demo.c`

默认 UART 下载测试，预期输出 `CVA6 UART BIN PASS`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/upload_demo.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/upload_demo.bin
```

## `download_hello.c`

UART 输出测试，预期输出 `UART BIN hello`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/download_hello.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/download_hello.bin
```

## `app_test.c`

64 位读写和状态寄存器测试，预期输出 `BRAM BOOT PASS`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/app_test.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/app_test.bin
```

## `menu.c`

交互菜单。按 `1` 至 `5` 选择 Hello、Sieve、Benchmark、Memtest 或 Dhrystone。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/menu.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/menu.bin
```

## `sieve_demo.c`

独立筛法测试，预期输出 `SIEVE PASS`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/sieve_demo.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/sieve_demo.bin
```

## `benchmark.c`

独立 CPU 基准测试，预期输出 `BENCHMARK PASS`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/benchmark.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/benchmark.bin
```

## `memtest.c`

独立 BRAM 测试，预期输出 `MEMTEST PASS`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/memtest.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/memtest.bin
```

## `dhrystone.c`

独立 Dhrystone 测试，预期输出 `DHRYSTONE PASS`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/dhrystone.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/dhrystone.bin
```

## `mmio_test.c`

32 位寄存器和字节写使能测试，预期输出 `MMIO PASS`。当前地址为 `0x5000_3000`，需要 Dot Product 版或更新的 bitstream。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/mmio_test.c
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/mmio_test.bin
```

## `dot_product_demo.c`

软硬件点积对照，预期结果为 `56` 和 `-20`，末尾输出 `DOT PRODUCT PASS`。需要包含 Dot Product 的 bitstream。M 扩展让软件基准使用 `mul`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/dot_product_demo.c APP_FLAGS=-march=rv64im_zicsr_zifencei
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/dot_product_demo.bin
```

## `crc32_demo.c`

软件、DATA8 和 DATA32 加尾字节三条路径对照，预期输出 `CRC32 PASS`。需要包含 CRC32 的 bitstream。

实板六组用例均通过的是 2092 字节诊断版。精简版可能在用例之间停住。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/crc32_demo.c APP_FLAGS='-march=rv64im_zicsr_zifencei -DCRC32_DIAGNOSTICS' BIN=build/download/crc32_diag.bin
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/crc32_diag.bin
```

## `aes128_demo.c`

需要包含 AES-128 的 bitstream。以下实板回归版连续检查两组单块向量和 1、4、16 块同密钥批量用例。全部密文匹配后，DS2 点亮，串口输出 `AES-128 FULL PASS`。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/aes128_demo.c \
  APP_FLAGS='-march=rv64im_zicsr_zifencei -O2 -DAES128_COMPACT_SINGLE -DAES128_QUIET_SEQUENCE' \
  BIN=build/download/aes128_quiet_sequence.bin
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/aes128_quiet_sequence.bin
```

以下详细版会打印软件和硬件的周期数。在 AC701 上观察到它在批量用例之间停住，完整回归以以上版本为准。

```bash
make -C ac701_uart_loader c-to-bin APP=firmware/aes128_demo.c APP_FLAGS=-march=rv64im_zicsr_zifencei
sudo make -C ac701_uart_loader upload PORT=/dev/ttyUSB2 BIN=build/download/aes128_demo.bin
```

## 固件构建中的辅助文件

`console.c` 由 Makefile 自动链接到测试应用。`loader.c` 由 Vivado 构建脚本编译到 Boot ROM，负责接收上传的 BIN。
