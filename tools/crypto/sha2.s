# SHA-256 and SHA-512's (and so SHA-224's and SHA-384's) compression for
# std.sha2 on x86-64: with the processor's SHA instructions, which
# std/src/crypto/machine.mlx asks for before it calls sha256_native, and
# in the general registers, which every processor has.
#
# tools/crypto/generate.py assembles this (GNU as) and writes
# std/src/crypto/x86_64/sha2.mlx. System V calls; rbp is left alone; SSE
# forms only. What held the message is cleared.
#
# Each function: (state, data, blocks), at least one block.
        .intel_syntax noprefix
        .text

# Four rounds with the words in \m; rax the constants for them.
        .macro four m, at
        movdqu  xmm0, [rax+\at]
        paddd   xmm0, \m
        sha256rnds2 xmm2, xmm1
        pshufd  xmm0, xmm0, 0x0e
        sha256rnds2 xmm1, xmm2
        .endm

# The next four words into \a, from the sixteen before in \a \b \c \d.
        .macro words a, b, c, d
        movdqa  xmm8, \d
        palignr xmm8, \c, 4
        sha256msg1 \a, \b
        paddd   \a, xmm8
        sha256msg2 \a, \d
        .endm

        .globl  sha256_native
        .balign 16
sha256_native:
        movdqu  xmm9, [rip+SWAP32]
        lea     rax, [rip+K256]
        # a b c d, e f g h as the instructions have them: a b e f from
        # the top word down in xmm1, c d g h in xmm2.
        movdqu  xmm1, [rdi]
        movdqu  xmm2, [rdi+16]
        pshufd  xmm1, xmm1, 0xb1
        pshufd  xmm2, xmm2, 0x1b
        movdqa  xmm8, xmm1
        palignr xmm1, xmm2, 8
        pblendw xmm2, xmm8, 0xf0
        .balign 16
1:      movdqa  xmm10, xmm1
        movdqa  xmm11, xmm2
        movdqu  xmm3, [rsi]
        movdqu  xmm4, [rsi+16]
        movdqu  xmm5, [rsi+32]
        movdqu  xmm6, [rsi+48]
        pshufb  xmm3, xmm9
        pshufb  xmm4, xmm9
        pshufb  xmm5, xmm9
        pshufb  xmm6, xmm9
        four    xmm3, 0
        four    xmm4, 16
        four    xmm5, 32
        four    xmm6, 48
        .irp    at, 64, 128, 192
        words   xmm3, xmm4, xmm5, xmm6
        four    xmm3, \at
        words   xmm4, xmm5, xmm6, xmm3
        four    xmm4, \at+16
        words   xmm5, xmm6, xmm3, xmm4
        four    xmm5, \at+32
        words   xmm6, xmm3, xmm4, xmm5
        four    xmm6, \at+48
        .endr
        paddd   xmm1, xmm10
        paddd   xmm2, xmm11
        add     rsi, 64
        dec     rdx
        jnz     1b
        pshufd  xmm1, xmm1, 0x1b
        pshufd  xmm2, xmm2, 0xb1
        movdqa  xmm8, xmm1
        pblendw xmm1, xmm2, 0xf0
        palignr xmm2, xmm8, 8
        movdqu  [rdi], xmm1
        movdqu  [rdi+16], xmm2
        .irp    n, 0, 1, 2, 3, 4, 5, 6, 8, 10, 11
        pxor    xmm\n, xmm\n
        .endr
        ret

# --- SHA-256 and SHA-512 in the general registers ---------------------
# One macro for both: s is the word's size as a shift, the registers of
# the word's width, the turns of the functions of FIPS 180-4, 4.1.2 and
# 4.1.3. A sum of three turns is made of turns of turns: with x >>> i ^
# x >>> j ^ x >>> k (i < j < k), ((x >>> (k-j) ^ x) >>> (j-i) ^ x) >>> i.
#
# The sixteen words last made are on the stack; r14 points at the
# round's constants, rsi at the data.

# A round: h += S1(e) + Ch(e, f, g) + K + W; d += h; h += S0(a) + Maj(a,
# b, c). \w holds W on entry; \x, \y are for work.
        .macro round a, b, c, d, e, f, g, h, n, s, w, x, y, e1, e2, e3, a1, a2, a3
        mov     \x, \e
        add     \h, \w
        ror     \x, \e1
        mov     \y, \f
        xor     \x, \e
        xor     \y, \g
        ror     \x, \e2
        and     \y, \e
        xor     \x, \e
        xor     \y, \g
        ror     \x, \e3
        add     \h, \y
        add     \h, [r14+(\n<<\s)]
        add     \h, \x
        mov     \x, \a
        add     \d, \h
        ror     \x, \a1
        mov     \y, \a
        xor     \x, \a
        or      \y, \b
        ror     \x, \a2
        mov     \w, \a
        xor     \x, \a
        and     \w, \b
        ror     \x, \a3
        and     \y, \c
        add     \h, \x
        or      \y, \w
        add     \h, \y
        .endm

# The next word: W[n] += s0(W[n+1]) + W[n+9] + s1(W[n+14]) (indices mod
# 16), left in \w too.
        .macro next n, s, w, x, y, l1, l2, l3, h1, h2, h3
        mov     \x, [rsp+(((\n+1)&15)<<\s)]
        mov     \y, [rsp+(((\n+14)&15)<<\s)]
        mov     \w, \x
        ror     \x, \l1
        xor     \x, \w
        shr     \w, \l3
        ror     \x, \l2
        xor     \w, \x
        mov     \x, \y
        ror     \y, \h1
        xor     \y, \x
        shr     \x, \h3
        ror     \y, \h2
        xor     \x, \y
        add     \w, [rsp+(((\n+9)&15)<<\s)]
        add     \w, \x
        add     \w, [rsp+(\n<<\s)]
        mov     [rsp+(\n<<\s)], \w
        .endm

        .macro round256 a, b, c, d, e, f, g, h, n, first
        .if     \first
        mov     r12d, [rsi+4*\n]
        bswap   r12d
        mov     [rsp+4*\n], r12d
        .else
        next    \n, 2, r12d, r13d, r15d, 11, 7, 3, 2, 17, 10
        .endif
        round   \a, \b, \c, \d, \e, \f, \g, \h, \n, 2, r12d, r13d, r15d, 14, 5, 6, 9, 11, 2
        .endm

        .macro round512 a, b, c, d, e, f, g, h, n, first
        .if     \first
        mov     r12, [rsi+8*\n]
        bswap   r12
        mov     [rsp+8*\n], r12
        .else
        next    \n, 3, r12, r13, r15, 7, 1, 7, 42, 19, 6
        .endif
        round   \a, \b, \c, \d, \e, \f, \g, \h, \n, 3, r12, r13, r15, 23, 4, 14, 5, 6, 28
        .endm

        .macro sixteen round, first, a, b, c, d, e, f, g, h
        \round \a, \b, \c, \d, \e, \f, \g, \h, 0, \first
        \round \h, \a, \b, \c, \d, \e, \f, \g, 1, \first
        \round \g, \h, \a, \b, \c, \d, \e, \f, 2, \first
        \round \f, \g, \h, \a, \b, \c, \d, \e, 3, \first
        \round \e, \f, \g, \h, \a, \b, \c, \d, 4, \first
        \round \d, \e, \f, \g, \h, \a, \b, \c, 5, \first
        \round \c, \d, \e, \f, \g, \h, \a, \b, 6, \first
        \round \b, \c, \d, \e, \f, \g, \h, \a, 7, \first
        \round \a, \b, \c, \d, \e, \f, \g, \h, 8, \first
        \round \h, \a, \b, \c, \d, \e, \f, \g, 9, \first
        \round \g, \h, \a, \b, \c, \d, \e, \f, 10, \first
        \round \f, \g, \h, \a, \b, \c, \d, \e, 11, \first
        \round \e, \f, \g, \h, \a, \b, \c, \d, 12, \first
        \round \d, \e, \f, \g, \h, \a, \b, \c, 13, \first
        \round \c, \d, \e, \f, \g, \h, \a, \b, 14, \first
        \round \b, \c, \d, \e, \f, \g, \h, \a, 15, \first
        .endm

# The stack: the sixteen words, then the state's address, the blocks to
# go and the constants' address.
        .macro compress name, round, more, k, s, a, b, c, d, e, f, g, h
        .globl  \name
        .balign 32
\name:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, (16<<\s)+32
        mov     [rsp+(16<<\s)], rdi
        mov     [rsp+(16<<\s)+8], rdx
        mov     \a, [rdi]
        mov     \b, [rdi+(1<<\s)]
        mov     \c, [rdi+(2<<\s)]
        mov     \d, [rdi+(3<<\s)]
        mov     \e, [rdi+(4<<\s)]
        mov     \f, [rdi+(5<<\s)]
        mov     \g, [rdi+(6<<\s)]
        mov     \h, [rdi+(7<<\s)]
        .balign 16
1:      lea     r14, [rip+\k]
        sixteen \round, 1, \a, \b, \c, \d, \e, \f, \g, \h
        mov     edi, \more
2:      add     r14, 16<<\s
        sixteen \round, 0, \a, \b, \c, \d, \e, \f, \g, \h
        dec     edi
        jnz     2b
        mov     rdi, [rsp+(16<<\s)]
        add     \a, [rdi]
        add     \b, [rdi+(1<<\s)]
        add     \c, [rdi+(2<<\s)]
        add     \d, [rdi+(3<<\s)]
        add     \e, [rdi+(4<<\s)]
        add     \f, [rdi+(5<<\s)]
        add     \g, [rdi+(6<<\s)]
        add     \h, [rdi+(7<<\s)]
        mov     [rdi], \a
        mov     [rdi+(1<<\s)], \b
        mov     [rdi+(2<<\s)], \c
        mov     [rdi+(3<<\s)], \d
        mov     [rdi+(4<<\s)], \e
        mov     [rdi+(5<<\s)], \f
        mov     [rdi+(6<<\s)], \g
        mov     [rdi+(7<<\s)], \h
        add     rsi, 16<<\s
        dec     qword ptr [rsp+(16<<\s)+8]
        jnz     1b
        pxor    xmm0, xmm0
        .set    at, 0
        .rept   1<<\s
        movdqu  [rsp+at], xmm0
        .set    at, at+16
        .endr
        add     rsp, (16<<\s)+32
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret
        .endm

        compress sha256_blocks, round256, 3, K256, 2, eax, ebx, ecx, edx, r8d, r9d, r10d, r11d
        compress sha512_blocks, round512, 4, K512, 3, rax, rbx, rcx, rdx, r8, r9, r10, r11

        .balign 16
SWAP32: .byte   3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12
K256:
        .long   0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
        .long   0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
        .long   0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
        .long   0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
        .long   0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
        .long   0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
        .long   0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
        .long   0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
        .long   0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
        .long   0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
        .long   0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
        .long   0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
        .long   0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
        .long   0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
        .long   0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
        .long   0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
K512:
        .quad   0x428a2f98d728ae22, 0x7137449123ef65cd
        .quad   0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc
        .quad   0x3956c25bf348b538, 0x59f111f1b605d019
        .quad   0x923f82a4af194f9b, 0xab1c5ed5da6d8118
        .quad   0xd807aa98a3030242, 0x12835b0145706fbe
        .quad   0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2
        .quad   0x72be5d74f27b896f, 0x80deb1fe3b1696b1
        .quad   0x9bdc06a725c71235, 0xc19bf174cf692694
        .quad   0xe49b69c19ef14ad2, 0xefbe4786384f25e3
        .quad   0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65
        .quad   0x2de92c6f592b0275, 0x4a7484aa6ea6e483
        .quad   0x5cb0a9dcbd41fbd4, 0x76f988da831153b5
        .quad   0x983e5152ee66dfab, 0xa831c66d2db43210
        .quad   0xb00327c898fb213f, 0xbf597fc7beef0ee4
        .quad   0xc6e00bf33da88fc2, 0xd5a79147930aa725
        .quad   0x06ca6351e003826f, 0x142929670a0e6e70
        .quad   0x27b70a8546d22ffc, 0x2e1b21385c26c926
        .quad   0x4d2c6dfc5ac42aed, 0x53380d139d95b3df
        .quad   0x650a73548baf63de, 0x766a0abb3c77b2a8
        .quad   0x81c2c92e47edaee6, 0x92722c851482353b
        .quad   0xa2bfe8a14cf10364, 0xa81a664bbc423001
        .quad   0xc24b8b70d0f89791, 0xc76c51a30654be30
        .quad   0xd192e819d6ef5218, 0xd69906245565a910
        .quad   0xf40e35855771202a, 0x106aa07032bbd1b8
        .quad   0x19a4c116b8d2d0c8, 0x1e376c085141ab53
        .quad   0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8
        .quad   0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb
        .quad   0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3
        .quad   0x748f82ee5defb2fc, 0x78a5636f43172f60
        .quad   0x84c87814a1f0ab72, 0x8cc702081a6439ec
        .quad   0x90befffa23631e28, 0xa4506cebde82bde9
        .quad   0xbef9a3f7b2c67915, 0xc67178f2e372532b
        .quad   0xca273eceea26619c, 0xd186b8c721c0c207
        .quad   0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178
        .quad   0x06f067aa72176fba, 0x0a637dc5a2c898a6
        .quad   0x113f9804bef90dae, 0x1b710b35131c471b
        .quad   0x28db77f523047d84, 0x32caab7b40c72493
        .quad   0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c
        .quad   0x4cc5d4becb3e42b6, 0x597f299cfc657e2a
        .quad   0x5fcb6fab3ad6faec, 0x6c44198c4a475817
