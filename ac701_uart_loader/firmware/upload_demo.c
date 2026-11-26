#include <stdint.h>

#ifndef MESSAGE
#define MESSAGE "CVA6 UART BIN PASS\r\n"
#endif

int main(void)
{
    volatile uint32_t *const uart = (void *)(uintptr_t)0x10000000;
    for (const char *text = MESSAGE; *text; ++text) {
        while (!(uart[5] & 0x20))
            ;
        uart[0] = (uint8_t)*text;
    }
    return 0;
}
