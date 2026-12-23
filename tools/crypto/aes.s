# AES and GHASH for std.aes and std.crypto.gcm with the processor's own
# instructions (AES-NI, PCLMULQDQ, SSSE3's pshufb), which
# std/src/crypto/machine.mlx asks for before it calls anything here.
#
# tools/crypto/generate.py assembles this (GNU as) and writes
# std/src/crypto/x86_64/aes.mlx. System V calls; rbp is left alone; the
# xmm registers' SSE forms only, so nothing of AVX's state is touched.
# The instructions take the same time for every key and block.
#
# The round keys are the standard's, 16 bytes a round, from the first
# used to the last; `rounds` is 10, 12 or 14. Registers that held key
# material are cleared.
        .intel_syntax noprefix
        .text

# \op on xmm0..xmm7 with \key.
        .macro all8 op, key
        .irp    n, 0, 1, 2, 3, 4, 5, 6, 7
        \op     xmm\n, \key
        .endr
        .endm

        .macro clear
        .irp    n, 0, 1, 2, 3, 4, 5, 6, 7, 8, 11
        pxor    xmm\n, xmm\n
        .endr
        .endm

# aes_word(word) -> the S-box on its four bytes (the key schedule's).
        .globl  aes_word
        .balign 16
aes_word:
        movd    xmm0, edi
        pshufd  xmm0, xmm0, 0
        pxor    xmm1, xmm1
        # (The four columns alike, ShiftRows changes nothing.)
        aesenclast xmm0, xmm1
        movd    eax, xmm0
        pxor    xmm0, xmm0
        ret

# aes_inverse(out, keys, rounds): the round keys of the inverse cipher.
        .globl  aes_inverse
        .balign 16
aes_inverse:
        mov     rax, rdx
        shl     rax, 4
        movdqu  xmm0, [rsi+rax]
        movdqu  [rdi], xmm0
        dec     rdx
1:      add     rdi, 16
        sub     rax, 16
        movdqu  xmm0, [rsi+rax]
        aesimc  xmm0, xmm0
        movdqu  [rdi], xmm0
        dec     rdx
        jnz     1b
        movdqu  xmm0, [rsi]
        movdqu  [rdi+16], xmm0
        pxor    xmm0, xmm0
        ret

# aes_encrypt(blocks, count, keys, rounds): each block in place.
# aes_decrypt: the same with aes_inverse's keys.
        .macro cipher name, turn, last
        .globl  \name
        .balign 16
\name:
        mov     r8, rcx
        shl     r8, 4
        add     r8, rdx
        sub     rsi, 8
        jb      3f
        .balign 16
1:      .irp    n, 0, 1, 2, 3, 4, 5, 6, 7
        movdqu  xmm\n, [rdi+16*\n]
        .endr
        movdqu  xmm11, [rdx]
        all8    pxor, xmm11
        lea     r9, [rdx+16]
2:      movdqu  xmm11, [r9]
        all8    \turn, xmm11
        add     r9, 16
        cmp     r9, r8
        jb      2b
        movdqu  xmm11, [r8]
        all8    \last, xmm11
        .irp    n, 0, 1, 2, 3, 4, 5, 6, 7
        movdqu  [rdi+16*\n], xmm\n
        .endr
        add     rdi, 128
        sub     rsi, 8
        jae     1b
3:      add     rsi, 8
        jz      6f
4:      movdqu  xmm0, [rdi]
        movdqu  xmm11, [rdx]
        pxor    xmm0, xmm11
        lea     r9, [rdx+16]
5:      movdqu  xmm11, [r9]
        \turn   xmm0, xmm11
        add     r9, 16
        cmp     r9, r8
        jb      5b
        movdqu  xmm11, [r8]
        \last   xmm0, xmm11
        movdqu  [rdi], xmm0
        add     rdi, 16
        dec     rsi
        jnz     4b
6:      clear
        ret
        .endm

        cipher  aes_encrypt, aesenc, aesenclast
        cipher  aes_decrypt, aesdec, aesdeclast

# aes_counter(input, out, blocks, keys, rounds, counter): `blocks` whole
# blocks XORed with E(K, counter), E(K, counter + 1), ..., the 16 bytes
# at `counter` counted on in their last four (big-endian, mod 2^32), as
# GCM does. `out` may be `input`.
        .globl  aes_counter
        .balign 16
aes_counter:
        shl     r8, 4
        add     r8, rcx
        movdqu  xmm8, [r9]
        movdqu  xmm9, [rip+LAST]
        movdqu  xmm10, [rip+ONE]
        # The count as the processor counts, in the fourth word.
        pshufb  xmm8, xmm9
        sub     rdx, 8
        jb      3f
        .balign 16
1:      .irp    n, 0, 1, 2, 3, 4, 5, 6, 7
        movdqa  xmm\n, xmm8
        paddd   xmm8, xmm10
        pshufb  xmm\n, xmm9
        .endr
        movdqu  xmm11, [rcx]
        all8    pxor, xmm11
        lea     rax, [rcx+16]
2:      movdqu  xmm11, [rax]
        all8    aesenc, xmm11
        add     rax, 16
        cmp     rax, r8
        jb      2b
        movdqu  xmm11, [r8]
        all8    aesenclast, xmm11
        .irp    n, 0, 1, 2, 3, 4, 5, 6, 7
        movdqu  xmm11, [rdi+16*\n]
        pxor    xmm\n, xmm11
        movdqu  [rsi+16*\n], xmm\n
        .endr
        sub     rdi, -128
        sub     rsi, -128
        sub     rdx, 8
        jae     1b
3:      add     rdx, 8
        jz      6f
4:      movdqa  xmm0, xmm8
        paddd   xmm8, xmm10
        pshufb  xmm0, xmm9
        movdqu  xmm11, [rcx]
        pxor    xmm0, xmm11
        lea     rax, [rcx+16]
5:      movdqu  xmm11, [rax]
        aesenc  xmm0, xmm11
        add     rax, 16
        cmp     rax, r8
        jb      5b
        movdqu  xmm11, [r8]
        aesenclast xmm0, xmm11
        movdqu  xmm11, [rdi]
        pxor    xmm0, xmm11
        movdqu  [rsi], xmm0
        add     rdi, 16
        add     rsi, 16
        dec     rdx
        jnz     4b
6:      pshufb  xmm8, xmm9
        movdqu  [r9], xmm8
        clear
        ret

        .balign 16
LAST:   .byte   0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 15, 14, 13, 12
ONE:    .long   0, 0, 0, 1

# --- GHASH ------------------------------------------------------------
# A block is a polynomial with its first bit the constant term: read as
# a 128-bit number (big-endian) its bits are in the other order, and the
# product of two such numbers is that of the polynomials a bit too low.
# So the key's powers are given times x (`twisted`, gcm.mlx), and the
# product, 256 bits, is right. Reduction folds the low half up twice,
# 64 bits at a time, by x^128 + x^127 + x^126 + x^121 + 1's reflection,
# 0xC2 at the top.

# xmm1:xmm0 (high, low) mod the polynomial to xmm0; xmm7 the constant,
# xmm2 for work.
        .macro reduce
        movdqa  xmm2, xmm0
        pclmulqdq xmm2, xmm7, 0x00
        pshufd  xmm0, xmm0, 0x4e
        pxor    xmm0, xmm2
        movdqa  xmm2, xmm0
        pclmulqdq xmm2, xmm7, 0x00
        pshufd  xmm0, xmm0, 0x4e
        pxor    xmm0, xmm2
        pxor    xmm0, xmm1
        .endm

# xmm0 (low), xmm1 (high), xmm3 (middle) ^= xmm4 * xmm5; xmm6 for work.
        .macro product
        movdqa  xmm6, xmm4
        pclmulqdq xmm6, xmm5, 0x00
        pxor    xmm0, xmm6
        movdqa  xmm6, xmm4
        pclmulqdq xmm6, xmm5, 0x11
        pxor    xmm1, xmm6
        movdqa  xmm6, xmm4
        pclmulqdq xmm6, xmm5, 0x01
        pclmulqdq xmm4, xmm5, 0x10
        pxor    xmm3, xmm6
        pxor    xmm3, xmm4
        .endm

        .macro join
        movdqa  xmm2, xmm3
        pslldq  xmm3, 8
        psrldq  xmm2, 8
        pxor    xmm0, xmm3
        pxor    xmm1, xmm2
        .endm

# ghash_power(out, a, b): the product of two twisted powers, twisted.
# Numbers are 16 bytes, the low word first.
        .globl  ghash_power
        .balign 16
ghash_power:
        movdqu  xmm4, [rsi]
        movdqu  xmm5, [rdx]
        movdqu  xmm7, [rip+POLY]
        pxor    xmm0, xmm0
        pxor    xmm1, xmm1
        pxor    xmm3, xmm3
        product
        join
        reduce
        movdqu  [rdi], xmm0
        clear
        ret

# ghash_blocks(state, powers, data, blocks): state = (state ^ block) * H
# for each block; `powers` H to H^8 twisted.
        .globl  ghash_blocks
        .balign 16
ghash_blocks:
        movdqu  xmm8, [rdi]
        movdqu  xmm9, [rip+TURN]
        movdqu  xmm7, [rip+POLY]
        sub     rcx, 8
        jb      2f
        .balign 16
1:      movdqu  xmm4, [rdx]
        pshufb  xmm4, xmm9
        pxor    xmm4, xmm8
        movdqu  xmm5, [rsi+112]
        pxor    xmm0, xmm0
        pxor    xmm1, xmm1
        pxor    xmm3, xmm3
        product
        .irp    n, 1, 2, 3, 4, 5, 6, 7
        movdqu  xmm4, [rdx+16*\n]
        pshufb  xmm4, xmm9
        movdqu  xmm5, [rsi+112-16*\n]
        product
        .endr
        join
        reduce
        movdqa  xmm8, xmm0
        sub     rdx, -128
        sub     rcx, 8
        jae     1b
2:      add     rcx, 8
        jz      5f
        # The rest (1 to 7 blocks) with one reduction: the first by
        # H^rest.
        mov     rax, rcx
        shl     rax, 4
        pxor    xmm0, xmm0
        pxor    xmm1, xmm1
        pxor    xmm3, xmm3
3:      movdqu  xmm4, [rdx]
        pshufb  xmm4, xmm9
        pxor    xmm4, xmm8
        pxor    xmm8, xmm8
        movdqu  xmm5, [rsi+rax-16]
        product
        add     rdx, 16
        sub     rax, 16
        jnz     3b
        join
        reduce
        movdqa  xmm8, xmm0
5:      movdqu  [rdi], xmm8
        clear
        ret

        .balign 16
TURN:   .byte   15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
POLY:   .quad   0xc200000000000000, 0
