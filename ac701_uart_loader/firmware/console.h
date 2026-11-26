#ifndef AC701_CONSOLE_H
#define AC701_CONSOLE_H

#include <stdint.h>

void console_puts(const char *text);
uint8_t console_getchar(void);

int run_sieve(void);
int run_benchmark(void);
int run_memtest(void);
int run_dhrystone(void);

#endif
