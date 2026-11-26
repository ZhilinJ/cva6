#include "console.h"

static void print_decimal(uint64_t value)
{
    char buffer[21];
    char *text = buffer + sizeof(buffer) - 1;
    *text = '\0';
    do {
        *--text = '0' + value % 10;
        value /= 10;
    } while (value);
    console_puts(text);
}

int run_sieve(void)
{
    enum { LIMIT = 129 };
    uint8_t composite[LIMIT + 1];
    uint64_t cycles_before, cycles_after, instructions_before, instructions_after;

    __asm__ volatile ("rdcycle %0; rdinstret %1"
                      : "=r"(cycles_before), "=r"(instructions_before) : : "memory");
    for (unsigned n = 0; n <= LIMIT; ++n)
        composite[n] = 0;

    unsigned count = 0;
    unsigned largest = 0;
    for (unsigned n = 2; n <= LIMIT; ++n) {
        if (composite[n])
            continue;
        ++count;
        largest = n;
        for (unsigned multiple = n * n; multiple <= LIMIT; multiple += n)
            composite[multiple] = 1;
    }
    __asm__ volatile ("rdinstret %0; rdcycle %1"
                      : "=r"(instructions_after), "=r"(cycles_after) : : "memory");

    console_puts("Primes <= 129: ");
    print_decimal(count);
    console_puts("\nLargest prime: ");
    print_decimal(largest);
    console_puts("\nCycles: ");
    print_decimal(cycles_after - cycles_before);
    console_puts("\nInstructions: ");
    print_decimal(instructions_after - instructions_before);
    if (count != 31 || largest != 127) {
        console_puts("\nSIEVE FAIL\n");
        return 1;
    }
    console_puts("\nSIEVE PASS\n");
    return 0;
}

#ifndef AC701_MENU
int main(void)
{
    return run_sieve();
}
#endif
