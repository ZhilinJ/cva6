#include "console.h"

/* AES substitution table from FIPS 197. */
static const uint8_t sbox[256] = {
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
};

enum { CTRL, STATUS, KEY0, PLAIN0 = KEY0 + 4, CIPHER0 = PLAIN0 + 4 };
static volatile uint32_t *const aes = (volatile uint32_t *)(uintptr_t)0x50002000u;

static uint8_t xtime(uint8_t value)
{
    return (uint8_t)((value << 1) ^ ((value & 128) ? 0x1b : 0));
}

static __attribute__((noipa)) void expand_key(const uint8_t key[16],
                                               uint8_t schedule[11][16])
{
    uint8_t rcon = 1;
    for (unsigned i = 0; i < 16; ++i)
        schedule[0][i] = key[i];

    for (unsigned round = 1; round <= 10; ++round) {
        const uint8_t *previous = schedule[round - 1];
        uint8_t *next = schedule[round];
        next[0] = previous[0] ^ sbox[previous[13]] ^ rcon;
        next[1] = previous[1] ^ sbox[previous[14]];
        next[2] = previous[2] ^ sbox[previous[15]];
        next[3] = previous[3] ^ sbox[previous[12]];
        for (unsigned i = 4; i < 16; ++i)
            next[i] = previous[i] ^ next[i - 4];
        rcon = xtime(rcon);
    }
}

static __attribute__((noipa)) void software_aes(const uint8_t schedule[11][16],
                                               const uint8_t plain[16],
                                               uint8_t result[16])
{
    for (unsigned i = 0; i < 16; ++i)
        result[i] = plain[i] ^ schedule[0][i];

    for (unsigned round = 1; round <= 10; ++round) {
        uint8_t next[16];
        for (unsigned column = 0; column < 4; ++column)
            for (unsigned row = 0; row < 4; ++row)
                next[4 * column + row] = sbox[result[4 * ((column + row) & 3) + row]];

        if (round != 10) {
            for (unsigned i = 0; i < 16; i += 4) {
                uint8_t a = next[i], b = next[i + 1], c = next[i + 2], d = next[i + 3];
                uint8_t parity = a ^ b ^ c ^ d;
                next[i] ^= parity ^ xtime(a ^ b);
                next[i + 1] ^= parity ^ xtime(b ^ c);
                next[i + 2] ^= parity ^ xtime(c ^ d);
                next[i + 3] ^= parity ^ xtime(d ^ a);
            }
        }
        for (unsigned i = 0; i < 16; ++i)
            result[i] = next[i] ^ schedule[round][i];
    }
}

static uint32_t pack(const uint8_t *bytes)
{
    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16)
         | ((uint32_t)bytes[2] << 8) | bytes[3];
}

static void load_hardware_key(const uint8_t key[16])
{
    for (unsigned i = 0; i < 4; ++i)
        aes[KEY0 + i] = pack(key + 4 * i);
}

static __attribute__((noipa)) int hardware_aes(const uint8_t plain[16],
                                               uint8_t result[16])
{
    for (unsigned i = 0; i < 4; ++i)
        aes[PLAIN0 + i] = pack(plain + 4 * i);
    aes[CTRL] = 1;
    unsigned polls = 0;
    while (!(aes[STATUS] & 2u))
        if (++polls == 1024)
            return 0;

    for (unsigned i = 0; i < 4; ++i) {
        uint32_t word = aes[CIPHER0 + i];
        for (unsigned byte = 0; byte < 4; ++byte)
            result[4 * i + byte] = (uint8_t)(word >> (24 - 8 * byte));
    }
    return 1;
}

static uint32_t cycles(void)
{
    uint32_t value;
    __asm__ volatile ("rdcycle %0" : "=r"(value) : : "memory");
    return value;
}

static void print_hex(const char *label, const uint8_t block[16])
{
    const char *digits = "0123456789abcdef";
    char text[33];
    for (unsigned i = 0; i < 16; ++i) {
        text[2 * i] = digits[block[i] >> 4];
        text[2 * i + 1] = digits[block[i] & 15];
    }
    text[32] = 0;
    console_puts(label);
    console_puts(text);
}

static void print_unsigned(uint32_t value)
{
    char text[11];
    char *p = text + 10;
    *p = 0;
    do {
        *--p = '0' + value % 10;
        value /= 10;
    } while (value);
    console_puts(p);
}

static void print_cycles(uint32_t value)
{
    console_puts("  cycles=");
    print_unsigned(value);
    console_puts("\n");
}

static int check(const uint8_t key[16], const uint8_t plain[16],
                 const uint8_t expected[16])
{
    uint8_t sw[16], hw[16], schedule[11][16];
#ifdef AES128_ENTRY_TRACE
    console_puts("AES single: start software\n");
#endif
    uint32_t start = cycles();
    expand_key(key, schedule);
    software_aes(schedule, plain, sw);
    uint32_t sw_cycles = cycles() - start;
#ifdef AES128_ENTRY_TRACE
    console_puts("AES single: start hardware\n");
#endif
    start = cycles();
    load_hardware_key(key);
    int completed = hardware_aes(plain, hw);
    uint32_t hw_cycles = cycles() - start;

#ifdef AES128_ENTRY_TRACE
    console_puts("AES single: hardware returned\n");
#endif
#if !defined(PRELOADED_DEMO_SIM) && !defined(AES128_COMPACT_SINGLE)
    print_hex("Plaintext : ", plain);
    console_puts("\n");
    print_hex("Expected  : ", expected);
    console_puts("\n");
    print_hex("Software  : ", sw);
    print_cycles(sw_cycles);
    if (!completed) {
        console_puts("AXI HW    : timeout\n");
        return 0;
    }
    print_hex("AXI HW    : ", hw);
    print_cycles(hw_cycles);
#else
#    ifdef AES128_COMPACT_SINGLE
    if (!completed)
        console_puts("AXI HW    : timeout\n");
#    endif
    if (!completed)
        return 0;
#endif
    for (unsigned i = 0; i < 16; ++i)
        if (sw[i] != expected[i] || hw[i] != expected[i])
            return 0;
    return 1;
}

static void print_batch_cycles(const char *label, uint32_t setup,
                               uint32_t encryption, unsigned count)
{
    console_puts(label);
    console_puts(" key_setup=");
    print_unsigned(setup);
    console_puts(" encrypt=");
    print_unsigned(encryption);
    console_puts(" total=");
    print_unsigned(setup + encryption);
    console_puts(" encrypt_cycles/block=");
    print_unsigned(encryption / count);
    console_puts("\n");
}

#ifdef AES128_BATCH_UART_AB
/* Both images link the same code. Only this initialized byte selects logging. */
static volatile uint8_t batch_uart_mode = AES128_BATCH_UART_AB;
#endif

static int check_batch(const uint8_t key[16], unsigned count)
{
    /* OpenSSL AES-128-ECB, no padding, key bytes 00..0f, input bytes 00..ff. */
    static const uint8_t expected[16][16] = {
        {0x0a, 0x94, 0x0b, 0xb5, 0x41, 0x6e, 0xf0, 0x45, 0xf1, 0xc3, 0x94, 0x58, 0xc6, 0x53, 0xea, 0x5a},
        {0x07, 0xfe, 0xef, 0x74, 0xe1, 0xd5, 0x03, 0x6e, 0x90, 0x0e, 0xee, 0x11, 0x8e, 0x94, 0x92, 0x93},
        {0x5b, 0xe8, 0x7e, 0x2e, 0x5b, 0x44, 0x7c, 0x94, 0x4b, 0x21, 0xc9, 0xaf, 0x77, 0x56, 0xc0, 0xd8},
        {0x03, 0xf2, 0xc3, 0xbd, 0xca, 0x82, 0x6b, 0xf0, 0x82, 0xd7, 0xcf, 0xb0, 0x35, 0xcd, 0xb8, 0xc1},
        {0xd5, 0x33, 0xe5, 0x9b, 0x45, 0xa1, 0x53, 0xed, 0x7e, 0x5e, 0x9c, 0x5d, 0xfc, 0xfd, 0x4a, 0xaa},
        {0x3e, 0xf0, 0xb1, 0xa5, 0xe3, 0x05, 0x9d, 0xab, 0x21, 0xfc, 0xe2, 0x3a, 0x7b, 0x61, 0xc4, 0xca},
        {0xad, 0xde, 0x68, 0xf7, 0xad, 0x49, 0x72, 0x68, 0xd3, 0x1a, 0x0d, 0xdd, 0x5c, 0x74, 0xb0, 0x8f},
        {0x3d, 0x2d, 0x90, 0xdc, 0xef, 0x49, 0xd3, 0x28, 0x22, 0x29, 0x8b, 0x87, 0x8f, 0x81, 0x55, 0x81},
        {0xac, 0x26, 0x59, 0x1c, 0x0f, 0x8b, 0xd8, 0x0e, 0xe7, 0xc7, 0xe3, 0xa2, 0xd1, 0x4e, 0x2b, 0x22},
        {0x76, 0xf0, 0xdf, 0xa4, 0xf1, 0x07, 0xbd, 0x63, 0x03, 0x87, 0x9d, 0xac, 0x0e, 0x2f, 0xd7, 0x95},
        {0x5e, 0x18, 0xd1, 0xfe, 0xf6, 0x1d, 0x08, 0x7e, 0xc0, 0xa3, 0x3e, 0xd7, 0x34, 0xa7, 0x91, 0x8f},
        {0xe3, 0x15, 0x20, 0x9e, 0xd0, 0xe7, 0xc9, 0x4f, 0x74, 0xa6, 0x5c, 0x99, 0xf6, 0xea, 0xdc, 0x1e},
        {0xad, 0x39, 0x30, 0x03, 0xd3, 0xe6, 0xbc, 0x52, 0x68, 0xf0, 0xd8, 0x33, 0xe0, 0x05, 0x0b, 0x78},
        {0xd2, 0x00, 0x18, 0x26, 0x30, 0x2b, 0xd3, 0x13, 0xc4, 0x18, 0x09, 0xff, 0xda, 0x17, 0x13, 0xe8},
        {0xd0, 0x2a, 0x48, 0x24, 0x4e, 0xcc, 0xdc, 0x23, 0x79, 0x22, 0x4d, 0xbc, 0x54, 0x70, 0x36, 0x12},
        {0x66, 0xa7, 0xc7, 0xe8, 0x34, 0x52, 0x31, 0x48, 0x97, 0x51, 0xde, 0x07, 0x33, 0x16, 0xad, 0xad},
    };
#ifdef AES128_DIAGNOSTICS
    if (count == 16)
        console_puts("AES batch 16: prepare plaintext\n");
#endif
    uint8_t plain[16][16], hw[16][16];

    for (unsigned block = 0; block < count; ++block)
        for (unsigned byte = 0; byte < 16; ++byte)
            plain[block][byte] = (uint8_t)(16 * block + byte);

#ifndef PRELOADED_DEMO_SIM
    uint8_t sw[16][16], schedule[11][16];
#ifdef AES128_DIAGNOSTICS
    if (count == 16)
        console_puts("AES batch 16: start software\n");
#endif
    uint32_t start = cycles();
    expand_key(key, schedule);
    uint32_t sw_ready = cycles();
    for (unsigned block = 0; block < count; ++block)
        software_aes(schedule, plain[block], sw[block]);
    uint32_t sw_end = cycles();
    uint32_t sw_setup = sw_ready - start;

#endif
#ifdef AES128_DIAGNOSTICS
    if (count == 16)
        console_puts("AES batch 16: start hardware\n");
#endif
    uint32_t hw_start = cycles();
    load_hardware_key(key);
    uint32_t hw_ready = cycles();
    for (unsigned block = 0; block < count; ++block) {
        if (!hardware_aes(plain[block], hw[block])) {
            console_puts("AES-128 BATCH hardware timeout at block ");
            print_unsigned(block);
            console_puts("\n");
            return 0;
        }
    }
    uint32_t hw_end = cycles();

#if !defined(PRELOADED_DEMO_SIM) && (!defined(AES128_QUIET_SEQUENCE) || defined(AES128_BATCH_UART_AB))
#ifdef AES128_DIAGNOSTICS
    if (count == 16)
        console_puts("AES batch 16: hardware complete\n");
#endif
#ifdef AES128_BATCH_UART_AB
    if (batch_uart_mode == 2) {
#endif
    console_puts("Same-key batch: ");
    print_unsigned(count);
    console_puts(" block(s)\n");
    print_batch_cycles("Software", sw_setup, sw_end - sw_ready, count);
    print_batch_cycles("AXI HW  ", hw_ready - hw_start, hw_end - hw_ready, count);
#ifdef AES128_BATCH_UART_AB
    }
#endif
#endif
#ifdef AES128_DIAGNOSTICS
    if (count == 16)
        console_puts("AES batch 16: compare ciphertexts\n");
#endif
    for (unsigned block = 0; block < count; ++block) {
        for (unsigned byte = 0; byte < 16; ++byte) {
            if (hw[block][byte] != expected[block][byte]
#ifndef PRELOADED_DEMO_SIM
                || sw[block][byte] != expected[block][byte]
#endif
            ) {
                console_puts("Mismatch at block ");
                print_unsigned(block);
                console_puts("\n");
                print_hex("Expected  : ", expected[block]);
                console_puts("\n");
#ifndef PRELOADED_DEMO_SIM
                print_hex("Software  : ", sw[block]);
                console_puts("\n");
#endif
                print_hex("AXI HW    : ", hw[block]);
                console_puts("\n");
                return 0;
            }
        }
    }
#if !defined(PRELOADED_DEMO_SIM) && (!defined(AES128_QUIET_SEQUENCE) || defined(AES128_BATCH_UART_AB))
#ifdef AES128_BATCH_UART_AB
    if (batch_uart_mode == 2) {
#endif
    console_puts("All batch ciphertexts match OpenSSL\n");
#ifdef AES128_BATCH_UART_AB
    }
#endif
#ifdef AES128_BATCH4_PRINT_RETURN_LED
    if (count == 4)
        *(volatile uint32_t *)(uintptr_t)0x40000000u = UINT32_C(0x43564136);
#endif
#endif
    return 1;
}

#ifdef AES128_SEQUENCE_TRACE
static void print_trap_word(uintptr_t value)
{
    static const char digits[] = "0123456789abcdef";
    char hex[2 * sizeof(value) + 1];
    for (unsigned i = sizeof(hex) - 1; i > 0; --i) {
        hex[i - 1] = digits[value & 15u];
        value >>= 4;
    }
    hex[sizeof(hex) - 1] = '\0';
    console_puts(hex);
}

__attribute__((used, noinline, noreturn))
static void report_aes_trap(uintptr_t cause, uintptr_t pc, uintptr_t value)
{
    console_puts("\nAES TRAP mcause=0x");
    print_trap_word(cause);
    console_puts(" mepc=0x");
    print_trap_word(pc);
    console_puts(" mtval=0x");
    print_trap_word(value);
    console_puts("\n");
    for (;;)
        ;
}

__attribute__((naked, aligned(4)))
static void aes_trap(void)
{
    __asm__ volatile (
        "la sp, __stack_top\n"
        "csrr a0, mcause\n"
        "csrr a1, mepc\n"
        "csrr a2, mtval\n"
        "tail report_aes_trap"
    );
}
#endif

int main(void)
{
    static const uint8_t key[16] = {
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
        0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
    };
    static const uint8_t plain[16] = {
        0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
        0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff
    };
    static const uint8_t expected[16] = {
        0x69, 0xc4, 0xe0, 0xd8, 0x6a, 0x7b, 0x04, 0x30,
        0xd8, 0xcd, 0xb7, 0x80, 0x70, 0xb4, 0xc5, 0x5a
    };
    static const uint8_t zero[16] = {0};
    static const uint8_t expected_zero[16] = {
        0x66, 0xe9, 0x4b, 0xd4, 0xef, 0x8a, 0x2c, 0x3b,
        0x88, 0x4c, 0xfa, 0x59, 0xca, 0x34, 0x2b, 0x2e
    };

#ifdef PRELOADED_DEMO_SIM
    volatile uint32_t *const uart = (volatile uint32_t *)(uintptr_t)0x10000000u;
    uart[3] = 0x83;
    uart[0] = 2;
    uart[1] = 0;
    uart[3] = 3;
#endif

#ifdef AES128_BATCH16_ONLY
    console_puts("AES batch 16: call check_batch\n");
    int batch_passed = check_batch(key, 16);
    console_puts(batch_passed ? "AES-128 BATCH16 PASS\n" : "AES-128 BATCH16 FAIL\n");
    return !batch_passed;
#else
#ifdef AES128_SEQUENCE_TRACE
    __asm__ volatile ("csrw mtvec, %0" :: "r"((uintptr_t)aes_trap) : "memory");
#endif
#ifdef AES128_ENTRY_TRACE
    console_puts("AES entry: calling first test\n");
#endif
    int passed = check(key, plain, expected);
    passed &= check(zero, zero, expected_zero);
#ifndef AES128_QUIET_SEQUENCE
    console_puts(passed ? "AES-128 PASS\n" : "AES-128 FAIL\n");
#endif
    int batch_passed = check_batch(key, 1);
    batch_passed &= check_batch(key, 4);
#ifdef AES128_BATCH4_RETURN_LED
    /* Use the board's status register to mark the return independently of UART. */
    *(volatile uint32_t *)(uintptr_t)0x40000000u = UINT32_C(0x43564136);
#endif
#ifdef AES128_SEQUENCE_TRACE
    console_puts("AES sequence: returned from batch 4\n");
#ifdef AES128_SEQUENCE_FENCE
    __asm__ volatile ("fence rw, rw" ::: "memory");
#else
    __asm__ volatile ("nop" ::: "memory");
#endif
    console_puts("AES sequence: calling batch 16\n");
#endif
    batch_passed &= check_batch(key, 16);
#ifdef AES128_SEQUENCE_TRACE
    console_puts("AES sequence: returned from batch 16\n");
#endif
#ifdef AES128_QUIET_SEQUENCE
    if (passed && batch_passed)
        *(volatile uint32_t *)(uintptr_t)0x40000000u = UINT32_C(0x43564136);
    console_puts(passed && batch_passed ? "AES-128 FULL PASS\n" : "AES-128 FULL FAIL\n");
#else
    console_puts(batch_passed ? "AES-128 BATCH PASS\n" : "AES-128 BATCH FAIL\n");
#endif
    return !(passed && batch_passed);
#endif
}
