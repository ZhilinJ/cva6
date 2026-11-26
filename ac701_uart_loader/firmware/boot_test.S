    .section .text.boot, "ax"
    .globl _start
    .option norvc
_start:
    li t0, 1
    slli t0, t0, 32
    addi t0, t0, 5
    srli t1, t0, 32
    li t2, 1
    bne t1, t2, stop
    slli t1, t0, 32
    srli t1, t1, 32
    li t2, 5
    bne t1, t2, stop

    li t0, 0x40000000
    li t1, 0x43564136
    sw t1, 0(t0)
stop:
    j stop
