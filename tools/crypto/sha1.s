# SHA-1's compression for std.sha1 with the processor's SHA instructions,
# which std/src/crypto/machine.mlx asks for before it is called.
#
# tools/crypto/generate.py assembles this (GNU as) and writes
# std/src/crypto/x86_64/sha1.mlx. System V calls; rbp is left alone; SSE
# forms only. What held the message is cleared.
#
# sha1_native(state, data, blocks), at least one block.
        .intel_syntax noprefix
        .text

# xmm0 a b c d from the top word down, xmm1 and xmm2 the e's (e with the
# words, and the a's that turn into e's), xmm3..xmm6 the words.
        .macro sha1four m, e, next, f
        sha1nexte \e, \m
        movdqa  \next, xmm0
        sha1rnds4 xmm0, \e, \f
        .endm

        .macro sha1words a, b, c, d
        sha1msg1 \a, \b
        pxor    \a, \c
        sha1msg2 \a, \d
        .endm

        .globl  sha1_native
        .balign 16
sha1_native:
        movdqu  xmm9, [rip+SWAP128]
        movdqu  xmm0, [rdi]
        movd    xmm1, [rdi+16]
        pshufd  xmm0, xmm0, 0x1b
        pslldq  xmm1, 12
        .balign 16
1:      movdqa  xmm10, xmm0
        movdqa  xmm11, xmm1
        movdqu  xmm3, [rsi]
        movdqu  xmm4, [rsi+16]
        movdqu  xmm5, [rsi+32]
        movdqu  xmm6, [rsi+48]
        pshufb  xmm3, xmm9
        pshufb  xmm4, xmm9
        pshufb  xmm5, xmm9
        pshufb  xmm6, xmm9
        paddd   xmm1, xmm3
        movdqa  xmm2, xmm0
        sha1rnds4 xmm0, xmm1, 0
        sha1four xmm4, xmm2, xmm1, 0
        sha1four xmm5, xmm1, xmm2, 0
        sha1four xmm6, xmm2, xmm1, 0
        sha1words xmm3, xmm4, xmm5, xmm6
        sha1four xmm3, xmm1, xmm2, 0
        sha1words xmm4, xmm5, xmm6, xmm3
        sha1four xmm4, xmm2, xmm1, 1
        sha1words xmm5, xmm6, xmm3, xmm4
        sha1four xmm5, xmm1, xmm2, 1
        sha1words xmm6, xmm3, xmm4, xmm5
        sha1four xmm6, xmm2, xmm1, 1
        sha1words xmm3, xmm4, xmm5, xmm6
        sha1four xmm3, xmm1, xmm2, 1
        sha1words xmm4, xmm5, xmm6, xmm3
        sha1four xmm4, xmm2, xmm1, 1
        sha1words xmm5, xmm6, xmm3, xmm4
        sha1four xmm5, xmm1, xmm2, 2
        sha1words xmm6, xmm3, xmm4, xmm5
        sha1four xmm6, xmm2, xmm1, 2
        sha1words xmm3, xmm4, xmm5, xmm6
        sha1four xmm3, xmm1, xmm2, 2
        sha1words xmm4, xmm5, xmm6, xmm3
        sha1four xmm4, xmm2, xmm1, 2
        sha1words xmm5, xmm6, xmm3, xmm4
        sha1four xmm5, xmm1, xmm2, 2
        sha1words xmm6, xmm3, xmm4, xmm5
        sha1four xmm6, xmm2, xmm1, 3
        sha1words xmm3, xmm4, xmm5, xmm6
        sha1four xmm3, xmm1, xmm2, 3
        sha1words xmm4, xmm5, xmm6, xmm3
        sha1four xmm4, xmm2, xmm1, 3
        sha1words xmm5, xmm6, xmm3, xmm4
        sha1four xmm5, xmm1, xmm2, 3
        sha1words xmm6, xmm3, xmm4, xmm5
        sha1four xmm6, xmm2, xmm1, 3
        # The last e is the a of four rounds before, turned by 30.
        sha1nexte xmm1, xmm11
        paddd   xmm0, xmm10
        add     rsi, 64
        dec     rdx
        jnz     1b
        pshufd  xmm0, xmm0, 0x1b
        psrldq  xmm1, 12
        movdqu  [rdi], xmm0
        movd    [rdi+16], xmm1
        .irp    n, 0, 1, 2, 3, 4, 5, 6, 10, 11
        pxor    xmm\n, xmm\n
        .endr
        ret

        .balign 16
SWAP128:
        .byte   15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
