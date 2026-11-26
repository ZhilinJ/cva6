    .section .text.boot, "ax"
    .globl _start
_start:
    li sp, 0x80010000
    call loader_main
1:
    j 1b
