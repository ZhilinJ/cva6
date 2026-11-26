#include <stdint.h>

#ifndef UART_DIVISOR
#define UART_DIVISOR 22
#endif

enum {
    UART_DATA = 0,
    UART_IER = 1,
    UART_FCR = 2,
    UART_LCR = 3,
    UART_LSR = 5,
    RX_READY = 1,
    TX_READY = 32,
    BLOCK_SIZE = 64,
    MAX_IMAGE = 60 * 1024
};

static volatile uint32_t *const uart = (void *)(uintptr_t)0x10000000;
static volatile uint8_t *const app = (void *)(uintptr_t)0x80000000;

static void send(uint8_t byte)
{
    while (!(uart[UART_LSR] & TX_READY))
        ;
    uart[UART_DATA] = byte;
}

static uint64_t cycles(void)
{
    uint64_t value;
    __asm__ volatile("rdcycle %0" : "=r"(value));
    return value;
}

static int receive(void)
{
    uint64_t start = cycles();
    while (!(uart[UART_LSR] & RX_READY)) {
        if (cycles() - start >= 40000000)
            return -1;
    }
    return (uint8_t)uart[UART_DATA];
}

static int read_u32(uint32_t *word)
{
    *word = 0;
    for (unsigned shift = 0; shift < 32; shift += 8) {
        int byte = receive();
        if (byte < 0)
            return 0;
        *word |= (uint32_t)byte << shift;
    }
    return 1;
}

static uint32_t app_crc32(uint32_t length)
{
    uint32_t crc = UINT32_MAX;
    for (uint32_t i = 0; i < length; ++i) {
        crc ^= app[i];
        for (unsigned bit = 0; bit < 8; ++bit)
            crc = (crc >> 1) ^ ((0u - (crc & 1u)) & UINT32_C(0xedb88320));
    }
    return ~crc;
}

static uint8_t download(void)
{
    uint32_t length, expected_crc;
    send('R');
    if (!read_u32(&length) || !read_u32(&expected_crc))
        return 'T';
    if (length < 4 || length > MAX_IMAGE)
        return 'L';

    for (uint32_t offset = 0; offset < length;) {
        uint32_t end = offset + BLOCK_SIZE;
        if (end > length)
            end = length;
        send('R');
        for (; offset < end; ++offset) {
            int byte = receive();
            if (byte < 0)
                return 'T';
            app[offset] = (uint8_t)byte;
        }
    }

    if (app_crc32(length) != expected_crc)
        return 'C';

    __asm__ volatile("fence.i" ::: "memory");
    return 'K';
}

void loader_main(void)
{
    uart[UART_IER] = 0;
    uart[UART_LCR] = 0x83;
    uart[UART_DATA] = UART_DIVISOR;
    uart[UART_IER] = 0;
    uart[UART_LCR] = 0x03;
    uart[UART_FCR] = 0x07;

    for (;;) {
        if (receive() != 'U')
            continue;
        uint8_t response = download();
        send(response);
        if (response == 'K') {
            __asm__ volatile("jr %0" :: "r"((uintptr_t)app) : "memory");
            __builtin_unreachable();
        }
    }
}
