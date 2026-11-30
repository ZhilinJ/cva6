#include "console.h"

enum { CRC_CTRL, CRC_DATA8, CRC_DATA32, CRC_RESULT };
static volatile uint32_t *const crc_regs = (volatile uint32_t *)(uintptr_t)0x50001000u;

static __attribute__((noipa)) uint32_t software_crc(const uint8_t *data, unsigned length)
{
    uint32_t crc = UINT32_MAX;
    for (unsigned i = 0; i < length; ++i) {
        crc ^= data[i];
        #pragma GCC unroll 8
        for (unsigned bit = 0; bit < 8; ++bit)
            crc = (crc >> 1) ^ ((0u - (crc & 1)) & UINT32_C(0xedb88320));
    }
    return ~crc;
}

static __attribute__((noipa)) uint32_t hardware_crc(const uint8_t *data, unsigned length,
                                                  unsigned word_mode)
{
    unsigned i = 0;
    crc_regs[CRC_CTRL] = 1;
    if (word_mode) {
        for (; length - i >= 4; i += 4) {
            uint32_t word = (uint32_t)data[i] | (uint32_t)data[i + 1] << 8
                          | (uint32_t)data[i + 2] << 16 | (uint32_t)data[i + 3] << 24;
            crc_regs[CRC_DATA32] = word;
        }
    }
    for (; i < length; ++i)
        crc_regs[CRC_DATA8] = data[i];
    return crc_regs[CRC_RESULT];
}

static void print_hex(uint32_t value)
{
    static const char digits[] = "0123456789ABCDEF";
    char text[11];
    text[0] = '0';
    text[1] = 'x';
    text[10] = '\0';
    for (unsigned i = 0; i < 8; ++i) {
        text[9 - i] = digits[value & 15];
        value >>= 4;
    }
    console_puts(text);
}

static void print_cycles(uint32_t cycles)
{
    char text[11];
    char *position = text + sizeof(text) - 1;
    *position = '\0';
    do {
        *--position = '0' + cycles % 10;
        cycles /= 10;
    } while (cycles != 0);
    console_puts(position);
}

#define BEGIN_CYCLES(value) __asm__ volatile ("rdcycle %0" : "=r"(value) : : "memory")
#define END_CYCLES(value, crc) __asm__ volatile ("rdcycle %0" : "=r"(value) : "r"(crc) : "memory")

static void print_measurement(const char *label, uint32_t crc, uint32_t cycles)
{
    console_puts(label);
    print_hex(crc);
    console_puts("  cycles=");
    print_cycles(cycles);
    console_puts("\n");
}

static unsigned run_case(const char *label, const uint8_t *data, unsigned length, uint32_t expected)
{
    uint32_t start, sw_end, byte_end, word_end;
#ifdef CRC32_DIAGNOSTICS
    console_puts(label);
    console_puts("Start software\n");
#endif
    BEGIN_CYCLES(start);
    uint32_t sw = software_crc(data, length);
    END_CYCLES(sw_end, sw);
    uint32_t sw_cycles = sw_end - start;

#ifdef CRC32_DIAGNOSTICS
    console_puts("Start DATA8\n");
#endif
    BEGIN_CYCLES(start);
    uint32_t bytes = hardware_crc(data, length, 0);
    END_CYCLES(byte_end, bytes);
    uint32_t byte_cycles = byte_end - start;

#ifdef CRC32_DIAGNOSTICS
    console_puts("Start DATA32 + tail\n");
#endif
    BEGIN_CYCLES(start);
    uint32_t words = hardware_crc(data, length, 1);
    END_CYCLES(word_end, words);
    uint32_t word_cycles = word_end - start;

    unsigned failed = sw != expected || bytes != expected || words != expected;
#ifdef PRELOADED_DEMO_SIM
    /* Keep pin-level UART simulation short while retaining failure diagnostics. */
    if (!failed)
        return 0;
#endif
    console_puts(label);
    console_puts("Expected CRC32 : ");
    print_hex(expected);
    console_puts("\n");
    print_measurement("Software       : ", sw, sw_cycles);
    print_measurement("AXI DATA8      : ", bytes, byte_cycles);
    print_measurement("AXI DATA32+tail: ", words, word_cycles);
    console_puts(failed ? "Case: FAIL\n\n" : "Case: PASS\n\n");
    return failed;
}

int main(void)
{
    static uint8_t sequence[1024];
    static const uint8_t standard[] = "123456789";
#ifdef PRELOADED_DEMO_SIM
    volatile uint32_t *const uart = (volatile uint32_t *)(uintptr_t)0x10000000u;
    uart[3] = 0x83;
    uart[0] = 2;
    uart[1] = 0;
    uart[3] = 3;
#endif
    for (unsigned i = 0; i < sizeof(sequence); ++i)
        sequence[i] = (uint8_t)i;

    /* Expected values independently generated with Python zlib.crc32. */
    unsigned failed = run_case("Input: empty (0 bytes)\n", sequence, 0, 0);
    failed |= run_case("Input: \"123456789\" (9 bytes)\n", standard, 9, 0xcbf43926u);
    failed |= run_case("Input: data[i] = i & 0xff (6 bytes)\n", sequence, 6, 0x30ebcf4au);
    failed |= run_case("Input: data[i] = i & 0xff (7 bytes)\n", sequence, 7, 0xad5809f9u);
    failed |= run_case("Input: data[i] = i & 0xff (64 bytes)\n", sequence, 64, 0x100ece8cu);
    failed |= run_case("Input: data[i] = i & 0xff (1024 bytes)\n", sequence, 1024, 0xb70b4c26u);

    console_puts(failed ? "CRC32 FAIL\n" : "CRC32 PASS\n");
    return failed;
}
