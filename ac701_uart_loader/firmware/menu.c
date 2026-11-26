#include "console.h"

int main(void)
{
    static const char menu[] =
        "\nCVA6 AC701\n"
        "1 Hello\n"
        "2 Sieve+stats\n"
        "3 Benchmark\n"
        "4 Memtest\n"
        "5 Dhrystone\n"
        "Select [1-5]: ";

    for (;;) {
        console_puts(menu);
        uint8_t choice;
        do {
            choice = console_getchar();
        } while (choice == '\r' || choice == '\n');

        console_puts("\n");
        switch (choice) {
        case '1': console_puts("hello world\n"); break;
        case '2': run_sieve(); break;
        case '3': run_benchmark(); break;
        case '4': run_memtest(); break;
        case '5': run_dhrystone(); break;
        default: console_puts("Invalid selection\n"); break;
        }
    }
}
