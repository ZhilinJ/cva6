#include "console.h"

#define MMIO_BASE ((uintptr_t)0x50003000u)

int main(void)
{
    volatile uint32_t *const words = (volatile uint32_t *)MMIO_BASE;
    volatile uint8_t *const bytes = (volatile uint8_t *)MMIO_BASE;

    if (words[0] != 0 || words[1] != 0) {
        console_puts("MMIO FAIL: reset values\n");
        return 1;
    }

    words[0] = 0x12345678;
    words[1] = 0x89abcdef;
    if (words[0] != 0x12345678 || words[1] != 0x89abcdef) {
        console_puts("MMIO FAIL: word access\n");
        return 1;
    }

    bytes[1] = 0xa5;
    bytes[7] = 0x5a;
    if (words[0] != 0x1234a578 || words[1] != 0x5aabcdef ||
        bytes[1] != 0xa5 || bytes[7] != 0x5a) {
        console_puts("MMIO FAIL: byte access\n");
        return 1;
    }

    console_puts("MMIO PASS\n");
    return 0;
}
