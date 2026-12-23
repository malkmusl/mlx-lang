# The field of 2^255 - 19 for std.crypto.curve25519 on x86-64: products
# and squares of numbers in five limbs of 51 bits, and X25519's whole
# ladder.
#
# tools/crypto/generate.py assembles this (GNU as) and writes
# std/src/crypto/x86_64/curve25519.mlx. Everything here is the x86-64
# every processor has. System V calls; rbp is left alone, so a stack walk
# from inside works. No branch and no address depends on the numbers.
# `out` may be an operand.
#
# A limb given may have up to 54 bits (a sum of a few products, or a
# difference with a multiple of p added); a limb given back has 51 bits,
# the second one a little more.
        .intel_syntax noprefix
        .text

# r8:r9 += rax * \by
        .macro plus by
        mul     \by
        add     r8, rax
        adc     r9, rdx
        .endm

# \limb = r8:r9 mod 2^51; r8:r9 = what is above it.
        .macro cut limb
        mov     \limb, r8
        and     \limb, [rip+MASK]
        shrd    r8, r9, 51
        xor     r9d, r9d
        .endm

# fe_mul(out, a, b)
        .globl  fe_mul
        .balign 32
fe_mul:
MUL:    push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rcx, rdx
        # 19 times b's limbs 1 to 4, for what is above 2^255.
        imul    r10, [rcx+8], 19
        imul    r11, [rcx+16], 19
        imul    r12, [rcx+24], 19
        imul    r13, [rcx+32], 19
        mov     rax, [rsi]
        mul     qword ptr [rcx]
        mov     r8, rax
        mov     r9, rdx
        mov     rax, [rsi+8]
        plus    r13
        mov     rax, [rsi+16]
        plus    r12
        mov     rax, [rsi+24]
        plus    r11
        mov     rax, [rsi+32]
        plus    r10
        cut     r14
        mov     rax, [rsi]
        plus    "qword ptr [rcx+8]"
        mov     rax, [rsi+8]
        plus    "qword ptr [rcx]"
        mov     rax, [rsi+16]
        plus    r13
        mov     rax, [rsi+24]
        plus    r12
        mov     rax, [rsi+32]
        plus    r11
        cut     r15
        mov     rax, [rsi]
        plus    "qword ptr [rcx+16]"
        mov     rax, [rsi+8]
        plus    "qword ptr [rcx+8]"
        mov     rax, [rsi+16]
        plus    "qword ptr [rcx]"
        mov     rax, [rsi+24]
        plus    r13
        mov     rax, [rsi+32]
        plus    r12
        cut     rbx
        mov     rax, [rsi]
        plus    "qword ptr [rcx+24]"
        mov     rax, [rsi+8]
        plus    "qword ptr [rcx+16]"
        mov     rax, [rsi+16]
        plus    "qword ptr [rcx+8]"
        mov     rax, [rsi+24]
        plus    "qword ptr [rcx]"
        mov     rax, [rsi+32]
        plus    r13
        cut     r10
        mov     rax, [rsi]
        plus    "qword ptr [rcx+32]"
        mov     rax, [rsi+8]
        plus    "qword ptr [rcx+24]"
        mov     rax, [rsi+16]
        plus    "qword ptr [rcx+16]"
        mov     rax, [rsi+24]
        plus    "qword ptr [rcx+8]"
        mov     rax, [rsi+32]
        plus    "qword ptr [rcx]"
        cut     r11
        imul    r8, r8, 19
        add     r8, r14
        mov     r14, r8
        and     r14, [rip+MASK]
        shr     r8, 51
        add     r15, r8
        mov     [rdi], r14
        mov     [rdi+8], r15
        mov     [rdi+16], rbx
        mov     [rdi+24], r10
        mov     [rdi+32], r11
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# fe_square(out, a, count): a^(2^count), count at least 1.
        .globl  fe_square
        .balign 32
fe_square:
SQUARE: push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        push    rdi
        mov     rdi, rdx
        mov     r10, [rsi]
        mov     r11, [rsi+8]
        mov     r12, [rsi+16]
        mov     r13, [rsi+24]
        mov     r14, [rsi+32]
        .balign 16
1:      imul    rbx, r14, 38
        mov     rax, r10
        mul     rax
        mov     r8, rax
        mov     r9, rdx
        mov     rax, r11
        plus    rbx
        imul    rax, r13, 38
        plus    r12
        cut     rcx
        add     r10, r10
        mov     rax, r10
        plus    r11
        mov     rax, r12
        plus    rbx
        imul    rax, r13, 19
        plus    r13
        cut     rsi
        mov     rax, r10
        plus    r12
        mov     rax, r11
        plus    r11
        mov     rax, r13
        plus    rbx
        cut     r15
        add     r11, r11
        mov     rax, r10
        plus    r13
        mov     rax, r11
        plus    r12
        imul    rax, r14, 19
        plus    r14
        cut     rbx
        mov     rax, r10
        plus    r14
        mov     rax, r11
        plus    r13
        mov     rax, r12
        plus    r12
        cut     r14
        imul    r8, r8, 19
        add     r8, rcx
        mov     r10, r8
        and     r10, [rip+MASK]
        shr     r8, 51
        lea     r11, [rsi+r8]
        mov     r12, r15
        mov     r13, rbx
        dec     rdi
        jnz     1b
        pop     rdi
        mov     [rdi], r10
        mov     [rdi+8], r11
        mov     [rdi+16], r12
        mov     [rdi+24], r13
        mov     [rdi+32], r14
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# --- X25519's ladder --------------------------------------------------
# x25519_ladder(work, k): RFC 7748's ladder over the 256 bits of k (32
# little-endian bytes, from the top one down) in `work`, 13 numbers: x1,
# then x2 and z2 (the result, x2 / z2), x3 and z3, which the caller has
# set to x1, 1, 0, x1, 1, and eight for the work.
        .equ    X1, 0
        .equ    X2, 40
        .equ    Z2, 80
        .equ    X3, 120
        .equ    Z3, 160
        .equ    A, 200
        .equ    AA, 240
        .equ    B, 280
        .equ    BB, 320
        .equ    E, 360
        .equ    C, 400
        .equ    D, 440
        .equ    T, 480

        .macro mult o, a, b
        lea     rdi, [r12+\o]
        lea     rsi, [r12+\a]
        lea     rdx, [r12+\b]
        call    MUL
        .endm

        .macro sqr o, a
        lea     rdi, [r12+\o]
        lea     rsi, [r12+\a]
        mov     edx, 1
        call    SQUARE
        .endm

# Sums are not carried: their limbs have 53 bits at most.
        .macro sum o, a, b
        .irp    i, 0, 8, 16, 24, 32
        mov     rax, [r12+\a+\i]
        add     rax, [r12+\b+\i]
        mov     [r12+\o+\i], rax
        .endr
        .endm

# a + 2p - b, not carried either (b a product: below 2p limb by limb).
        .macro minus o, a, b
        mov     rcx, [rip+TWICE]
        mov     rax, [r12+\a]
        add     rax, rcx
        sub     rax, [r12+\b]
        mov     [r12+\o], rax
        add     rcx, 36
        .irp    i, 8, 16, 24, 32
        mov     rax, [r12+\a+\i]
        add     rax, rcx
        sub     rax, [r12+\b+\i]
        mov     [r12+\o+\i], rax
        .endr
        .endm

# The numbers at \a and \b change places when r14 is all ones.
        .macro swap a, b
        .irp    i, 0, 8, 16, 24, 32
        mov     rax, [r12+\a+\i]
        mov     rcx, [r12+\b+\i]
        mov     rdx, rax
        xor     rdx, rcx
        and     rdx, r14
        xor     rax, rdx
        xor     rcx, rdx
        mov     [r12+\a+\i], rax
        mov     [r12+\b+\i], rcx
        .endr
        .endm

        .globl  x25519_ladder
        .balign 32
x25519_ladder:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     r13, rsi
        mov     r15d, 256
        # The bit before (rbx): the pairs lie swapped when it was 1.
        xor     ebx, ebx
1:      dec     r15
        mov     rcx, r15
        shr     rcx, 6
        mov     rax, [r13+rcx*8]
        mov     rcx, r15
        shr     rax, cl
        and     eax, 1
        mov     r14, rbx
        xor     r14, rax
        neg     r14
        mov     rbx, rax
        swap    X2, X3
        swap    Z2, Z3
        sum     A, X2, Z2
        minus   B, X2, Z2
        sum     C, X3, Z3
        minus   D, X3, Z3
        sqr     AA, A
        sqr     BB, B
        minus   E, AA, BB
        mult    D, D, A
        mult    C, C, B
        sum     T, D, C
        sqr     X3, T
        minus   T, D, C
        sqr     T, T
        mult    Z3, X1, T
        mult    X2, AA, BB
        # T = AA + 121665 E, E's limbs of 53 bits times 17 bits.
        xor     r8d, r8d
        mov     ecx, 121665
        .irp    i, 0, 8, 16, 24, 32
        mov     rax, [r12+E+\i]
        mul     rcx
        add     rax, r8
        adc     rdx, 0
        mov     r8, rax
        and     rax, [rip+MASK]
        shrd    r8, rdx, 51
        add     rax, [r12+AA+\i]
        mov     [r12+T+\i], rax
        .endr
        imul    r8, r8, 19
        add     [r12+T], r8
        mult    Z2, E, T
        test    r15, r15
        jnz     1b
        mov     r14, rbx
        neg     r14
        swap    X2, X3
        swap    Z2, Z3
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

        .balign 8
MASK:   .quad   0x7ffffffffffff
# 2p's lowest limb, 2^52 - 38 (the others 2^52 - 2).
TWICE:  .quad   0xfffffffffffda
