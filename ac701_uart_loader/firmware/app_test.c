#include <stdint.h>

static const volatile uint64_t increment = UINT64_C(0x100000005);
static volatile uint64_t scratch;

enum {
    UART_THR = 0,
    UART_IER = 1,
    UART_LCR = 3,
    UART_LSR = 5,
    UART_LSR_THRE = 1 << 5,
    UART_LSR_TEMT = 1 << 6,
    UART_DIVISOR = 22  /* 40 MHz / (16 * 22) = 113636 baud */
};

static volatile uint32_t *const uart = (volatile uint32_t *)(uintptr_t)0x10000000;

static void print_pass(void)
{
    uart[UART_IER] = 0;
    uart[UART_LCR] = 0x83;  /* 8N1 and divisor latch access */
    uart[UART_THR] = UART_DIVISOR;
    uart[UART_IER] = 0;     /* Divisor high byte while DLAB is set */
    uart[UART_LCR] = 0x03;

    for (const char *text = "BRAM BOOT PASS\r\n"; *text; ++text) {
        while (!(uart[UART_LSR] & UART_LSR_THRE))
            ;
        uart[UART_THR] = (uint8_t)*text;
    }

    while (!(uart[UART_LSR] & UART_LSR_TEMT))
        ;
}

int main(void)
{
    if (scratch != 0)
        return 1;

    scratch = increment + 7;
    if (scratch != UINT64_C(0x10000000c))
        return 1;

    print_pass();
    *(volatile uint32_t *)(uintptr_t)0x40000000 = UINT32_C(0x43564136);
    return 0;
}
