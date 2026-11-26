CROSS_COMPILE ?= riscv64-unknown-elf-
PORT ?= /dev/ttyUSB2
APP ?= firmware/upload_demo.c
BIN ?= build/download/$(notdir $(basename $(APP))).bin
FLAGS = -march=rv64i_zicsr_zifencei -mabi=lp64 -mcmodel=medany -mno-relax \
        -msmall-data-limit=0 -Os -ffreestanding -fno-pic -nostdlib -Wl,--build-id=none

MENU_SOURCES = firmware/sieve_demo.c firmware/benchmark.c firmware/memtest.c firmware/dhrystone.c
ifneq ($(filter menu.c,$(notdir $(APP))),)
EXTRA_SOURCES = $(MENU_SOURCES)
MENU_FLAGS = -DAC701_MENU
endif

.PHONY: c-to-bin upload
c-to-bin:
	mkdir -p "$(dir $(BIN))"
	$(CROSS_COMPILE)gcc $(FLAGS) $(APP_FLAGS) $(MENU_FLAGS) -T firmware/app.ld -o "$(basename $(BIN)).elf" firmware/app_start.S "$(APP)" firmware/console.c $(EXTRA_SOURCES) -lgcc
	$(CROSS_COMPILE)objcopy -O binary "$(basename $(BIN)).elf" "$(BIN)"
	$(CROSS_COMPILE)objdump -d "$(basename $(BIN)).elf" > "$(basename $(BIN)).dis"

upload:
	python3 tools/uart_upload.py "$(PORT)" "$(BIN)"
