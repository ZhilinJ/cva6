#include "console.h"

enum {
    UART_DATA = 0,
    UART_LSR = 5,
    UART_RX_READY = 1,
    UART_TX_READY = 1 << 5
};

static volatile uint32_t *const uart = (volatile uint32_t *)(uintptr_t)0x10000000;

static void console_putchar(uint8_t byte)
{
    while (!(uart[UART_LSR] & UART_TX_READY))
        ;
    uart[UART_DATA] = byte;
}

void console_puts(const char *text)
{
    for (; *text; ++text) {
        if (*text == '\n')
            console_putchar('\r');
        console_putchar((uint8_t)*text);
    }
}

uint8_t console_getchar(void)
{
    while (!(uart[UART_LSR] & UART_RX_READY))
        ;
    return (uint8_t)uart[UART_DATA];
}
