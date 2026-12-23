# ChaCha20 and Poly1305 for std.crypto.chacha on x86-64: three blocks of
# keystream at once in the SSE registers (SSSE3's pshufb turns words by
# 16 and 8 bits: std/src/crypto/machine.mlx asks for it), and Poly1305
# in 64-bit limbs.
#
# tools/crypto/generate.py assembles this (GNU as) and writes
# std/src/crypto/x86_64/chacha.mlx. System V calls; rbp is left alone;
# SSE forms only. No branch and no address depends on key or text.
        .intel_syntax noprefix
        .text

# A quarter round on every column of the rows a, b, c, d (four words a
# register); xmm13 and xmm14 the turns by 16 and 8, xmm12 for work.
        .macro quarter a, b, c, d
        paddd   \a, \b
        pxor    \d, \a
        pshufb  \d, xmm13
        paddd   \c, \d
        pxor    \b, \c
        movdqa  xmm12, \b
        pslld   \b, 12
        psrld   xmm12, 20
        por     \b, xmm12
        paddd   \a, \b
        pxor    \d, \a
        pshufb  \d, xmm14
        paddd   \c, \d
        pxor    \b, \c
        movdqa  xmm12, \b
        pslld   \b, 7
        psrld   xmm12, 25
        por     \b, xmm12
        .endm

# The diagonals turned into columns, and back.
        .macro slant b, c, d, x, y, z
        pshufd  \b, \b, \x
        pshufd  \c, \c, \y
        pshufd  \d, \d, \z
        .endm

        .macro put row, at
        movdqu  xmm12, [rsi+\at]
        pxor    xmm12, \row
        movdqu  [rdi+\at], xmm12
        .endm

# chacha_blocks(out, input, blocks, state): `blocks` whole blocks of
# input XORed with the keystream; state is the 16 words (constants, key,
# counter, nonce), its counter counted on (mod 2^32). `out` may be
# `input`.
        .globl  chacha_blocks
        .balign 16
chacha_blocks:
        movdqu  xmm13, [rip+BY16]
        movdqu  xmm14, [rip+BY8]
        movdqu  xmm15, [rcx+48]
        sub     rdx, 3
        jb      3f
        .balign 16
1:      movdqu  xmm0, [rcx]
        movdqu  xmm1, [rcx+16]
        movdqu  xmm2, [rcx+32]
        movdqa  xmm3, xmm15
        movdqa  xmm4, xmm0
        movdqa  xmm5, xmm1
        movdqa  xmm6, xmm2
        movdqa  xmm7, xmm15
        movdqa  xmm8, xmm0
        movdqa  xmm9, xmm1
        movdqa  xmm10, xmm2
        movdqa  xmm11, xmm15
        movdqu  xmm12, [rip+ONE]
        paddd   xmm7, xmm12
        paddd   xmm11, xmm12
        paddd   xmm11, xmm12
        mov     eax, 10
        .balign 16
2:      quarter xmm0, xmm1, xmm2, xmm3
        quarter xmm4, xmm5, xmm6, xmm7
        quarter xmm8, xmm9, xmm10, xmm11
        slant   xmm1, xmm2, xmm3, 0x39, 0x4e, 0x93
        slant   xmm5, xmm6, xmm7, 0x39, 0x4e, 0x93
        slant   xmm9, xmm10, xmm11, 0x39, 0x4e, 0x93
        quarter xmm0, xmm1, xmm2, xmm3
        quarter xmm4, xmm5, xmm6, xmm7
        quarter xmm8, xmm9, xmm10, xmm11
        slant   xmm1, xmm2, xmm3, 0x93, 0x4e, 0x39
        slant   xmm5, xmm6, xmm7, 0x93, 0x4e, 0x39
        slant   xmm9, xmm10, xmm11, 0x93, 0x4e, 0x39
        dec     eax
        jnz     2b
        movdqu  xmm12, [rcx]
        paddd   xmm0, xmm12
        paddd   xmm4, xmm12
        paddd   xmm8, xmm12
        movdqu  xmm12, [rcx+16]
        paddd   xmm1, xmm12
        paddd   xmm5, xmm12
        paddd   xmm9, xmm12
        movdqu  xmm12, [rcx+32]
        paddd   xmm2, xmm12
        paddd   xmm6, xmm12
        paddd   xmm10, xmm12
        movdqu  xmm12, [rip+ONE]
        paddd   xmm3, xmm15
        paddd   xmm15, xmm12
        paddd   xmm7, xmm15
        paddd   xmm15, xmm12
        paddd   xmm11, xmm15
        paddd   xmm15, xmm12
        put     xmm0, 0
        put     xmm1, 16
        put     xmm2, 32
        put     xmm3, 48
        put     xmm4, 64
        put     xmm5, 80
        put     xmm6, 96
        put     xmm7, 112
        put     xmm8, 128
        put     xmm9, 144
        put     xmm10, 160
        put     xmm11, 176
        add     rsi, 192
        add     rdi, 192
        sub     rdx, 3
        jae     1b
3:      add     rdx, 3
        jz      6f
        # The one or two blocks left, one at a time.
4:      movdqu  xmm0, [rcx]
        movdqu  xmm1, [rcx+16]
        movdqu  xmm2, [rcx+32]
        movdqa  xmm3, xmm15
        mov     eax, 10
5:      quarter xmm0, xmm1, xmm2, xmm3
        slant   xmm1, xmm2, xmm3, 0x39, 0x4e, 0x93
        quarter xmm0, xmm1, xmm2, xmm3
        slant   xmm1, xmm2, xmm3, 0x93, 0x4e, 0x39
        dec     eax
        jnz     5b
        movdqu  xmm12, [rcx]
        paddd   xmm0, xmm12
        movdqu  xmm12, [rcx+16]
        paddd   xmm1, xmm12
        movdqu  xmm12, [rcx+32]
        paddd   xmm2, xmm12
        paddd   xmm3, xmm15
        movdqu  xmm12, [rip+ONE]
        paddd   xmm15, xmm12
        put     xmm0, 0
        put     xmm1, 16
        put     xmm2, 32
        put     xmm3, 48
        add     rsi, 64
        add     rdi, 64
        dec     rdx
        jnz     4b
6:      movdqu  [rcx+48], xmm15
        .irp    n, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15
        pxor    xmm\n, xmm\n
        .endr
        ret

        .balign 16
ONE:    .long   1, 0, 0, 0
BY16:   .byte   2, 3, 0, 1, 6, 7, 4, 5, 10, 11, 8, 9, 14, 15, 12, 13
BY8:    .byte   3, 0, 1, 2, 7, 4, 5, 6, 11, 8, 9, 10, 15, 12, 13, 14

# poly_blocks(h, r, data, blocks, high): h = (h + block + high 2^128) * r
# mod 2^130 - 5 for each 16 bytes; h three words (the third below 8), r
# two, clamped (so 5/4 of its second word is whole), at least one block.
#
# r8:r9:r10 h, r11 and r12 r, r13 r's second word * 5/4, r14:r15 and rbx
# the product's middle.
        .globl  poly_blocks
        .balign 16
poly_blocks:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        push    rdi
        push    r8
        mov     r11, [rsi]
        mov     r12, [rsi+8]
        mov     r8, [rdi]
        mov     r9, [rdi+8]
        mov     r10, [rdi+16]
        mov     rsi, rdx
        mov     r13, r12
        shr     r13, 2
        add     r13, r12
        .balign 16
1:      add     r8, [rsi]
        adc     r9, [rsi+8]
        adc     r10, [rsp]
        add     rsi, 16
        # h0 r0 + h1 s1
        mov     rax, r8
        mul     r11
        mov     rdi, rax
        mov     r14, rdx
        mov     rax, r9
        mul     r13
        add     rdi, rax
        adc     r14, rdx
        # h0 r1 + h1 r0 + h2 s1 (h2 is below 8: its products are a word)
        mov     rax, r8
        mul     r12
        mov     rbx, rax
        mov     r15, rdx
        mov     rax, r9
        mul     r11
        add     rbx, rax
        adc     r15, rdx
        mov     rax, r10
        imul    rax, r13
        add     rbx, rax
        adc     r15, 0
        # h2 r0
        imul    r10, r11
        mov     r8, rdi
        add     rbx, r14
        adc     r15, r10
        mov     r9, rbx
        # What is above 2^130, times 5, back in.
        mov     r10, r15
        and     r10d, 3
        mov     rax, r15
        and     rax, -4
        shr     r15, 2
        add     rax, r15
        add     r8, rax
        adc     r9, 0
        adc     r10, 0
        dec     rcx
        jnz     1b
        pop     rax
        pop     rdi
        mov     [rdi], r8
        mov     [rdi+8], r9
        mov     [rdi+16], r10
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret
