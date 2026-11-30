#include <stddef.h>
#include "console.h"

/* Keep the timed calculation as a runtime call even for fixed test vectors. */
static __attribute__((noipa)) uint64_t software_dot_product(const int32_t *a,
                                                            const int32_t *b,
                                                            size_t length)
{
    uint64_t sum = 0;

    for (size_t i = 0; i < length; ++i) {
        int64_t product = (int64_t)a[i] * b[i];

        /* Accumulate modulo 2^64, matching the proposed hardware interface. */
        sum += (uint64_t)product;
    }
    return sum;
}

enum {
    DOT_A,
    DOT_B,
    DOT_COMMAND,
    DOT_STATUS,
    DOT_RESULT_LO,
    DOT_RESULT_HI
};

static volatile uint32_t *const dot_regs = (volatile uint32_t *)(uintptr_t)0x50000000u;

static __attribute__((noipa)) int hardware_dot_product(
    const int32_t *a, const int32_t *b, size_t length, uint64_t *result)
{
    dot_regs[DOT_COMMAND] = 2;
    for (size_t i = 0; i < length; ++i) {
        dot_regs[DOT_A] = (uint32_t)a[i];
        dot_regs[DOT_B] = (uint32_t)b[i];
        dot_regs[DOT_COMMAND] = 1;

        unsigned polls = 0;
        while (dot_regs[DOT_STATUS] & 1u) {
            if (++polls == 1024)
                return 1;
        }
    }
    uint32_t low = dot_regs[DOT_RESULT_LO];
    uint32_t high = dot_regs[DOT_RESULT_HI];
    *result = ((uint64_t)high << 32) | low;
    return 0;
}

static void print_unsigned(uint64_t value)
{
    char text[21];
    char *position = text + sizeof(text) - 1;
    *position = '\0';

    do {
        *--position = '0' + value % 10;
        value /= 10;
    } while (value != 0);

    console_puts(position);
}

static void print_result(const char *label, uint64_t result, uint64_t cycles)
{
    console_puts(label);
    if (result >> 63) {
        console_puts("-");
        print_unsigned(UINT64_C(0) - result);
    } else {
        print_unsigned(result);
    }
    console_puts(", cycles: ");
    print_unsigned(cycles);
    console_puts("\n");
}

static int run_case(const char *label, const int32_t *a, const int32_t *b,
                    size_t length, int64_t expected)
{
    uint64_t begin, end;
    __asm__ volatile ("rdcycle %0" : "=r"(begin) : : "memory");
    uint64_t software = software_dot_product(a, b, length);
    __asm__ volatile ("rdcycle %0" : "=r"(end) : "r"(software) : "memory");
    uint64_t software_cycles = end - begin;

    uint64_t hardware = 0;
    __asm__ volatile ("rdcycle %0" : "=r"(begin) : : "memory");
    int timed_out = hardware_dot_product(a, b, length, &hardware);
    __asm__ volatile ("rdcycle %0" : "=r"(end) : "r"(timed_out) : "memory");
    uint64_t hardware_cycles = end - begin;

    console_puts(label);
    print_result("  Software: ", software, software_cycles);
    if (timed_out) {
        console_puts("  Hardware: timeout\n");
        return 1;
    }
    print_result("  Hardware: ", hardware, hardware_cycles);

    return software != (uint64_t)expected || hardware != software
        || software_cycles == 0 || hardware_cycles == 0;
}

int main(void)
{
    static const int32_t positive[] = {2, 3, 4};
    static const int32_t mixed[] = {-2, 3, -4};
    static const int32_t other[] = {5, 6, 7};
    size_t length = sizeof(other) / sizeof(other[0]);

#ifdef PRELOADED_DEMO_SIM
    volatile uint32_t *const uart = (volatile uint32_t *)(uintptr_t)0x10000000u;
    uart[3] = 0x83;
    uart[0] = 2;
    uart[1] = 0;
    uart[3] = 3;
#endif
    console_puts("Software and MMIO dot product\n");
    int failed = run_case("Positive inputs\n", positive, other, length, 56);
    failed |= run_case("Mixed-sign inputs\n", mixed, other, length, -20);
    console_puts(failed ? "DOT PRODUCT FAIL\n" : "DOT PRODUCT PASS\n");
    return failed;
}
