    .section .text.boot, "ax"
    .globl _start
    .option norvc
_start:
    li t0, 0x80000000
    jr t0
