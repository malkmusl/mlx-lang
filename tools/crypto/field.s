# The prime fields' arithmetic for std.crypto on x86-64: Montgomery
# products modulo P-256's and P-384's primes, which their special form
# reduces without a multiplication, modulo any odd number of four or six
# limbs (the curves' orders) and of any length (P-521, RSA, primes under
# test), sums and differences, and a table read whole.
#
# tools/crypto/generate.py assembles this (GNU as) and writes
# std/src/crypto/x86_64/field.mlx. Everything here is the x86-64 every
# processor has. System V calls; rbp is left alone, so a stack walk from
# inside works. No branch and no address depends on the numbers, only on
# their length. `out` may be an operand.
        .intel_syntax noprefix
        .text

# --- P-256 ------------------------------------------------------------
# p = 2^256 - 2^224 + 2^192 + 2^96 - 1, R = 2^256, -p^-1 mod 2^64 = 1:
# the factor that clears the lowest limb is that limb itself, and
# limb * p = limb * (2^256 - 2^224 + 2^192) + limb * 2^96 - limb.

# t0..t4 += a (at rsi) * the limb at \b; t5 (0 before) gets the carry.
        .macro row4 b, t0, t1, t2, t3, t4, t5
        mov     rax, [rsi]
        mul     qword ptr [\b]
        add     \t0, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+8]
        mul     qword ptr [\b]
        add     \t1, rbx
        adc     rdx, 0
        add     \t1, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+16]
        mul     qword ptr [\b]
        add     \t2, rbx
        adc     rdx, 0
        add     \t2, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+24]
        mul     qword ptr [\b]
        add     \t3, rbx
        adc     rdx, 0
        add     \t3, rax
        adc     rdx, 0
        add     \t4, rdx
        adc     \t5, 0
        .endm

# t0..t5 += t0 * p: t0 becomes 0, the next row's top limb.
        .macro clear256 t0, t1, t2, t3, t4, t5
        mov     r14, \t0
        shl     r14, 32
        mov     r15, \t0
        shr     r15, 32
        mov     rax, \t0
        mov     rdx, \t0
        sub     rax, r14
        sbb     rdx, r15
        add     \t1, r14
        adc     \t2, r15
        adc     \t3, rax
        adc     \t4, rdx
        adc     \t5, 0
        xor     \t0, \t0
        .endm

# The number t0..t3 with the carry `top` (below 2p), less p unless that
# goes below zero, to rdi. Uses rax, rdx, rbx, rsi.
        .macro final256 t0, t1, t2, t3, top
        mov     rax, \t0
        mov     rdx, \t1
        mov     rbx, \t2
        mov     rsi, \t3
        sub     rax, [rip+P256]
        sbb     rdx, [rip+P256+8]
        sbb     rbx, 0
        sbb     rsi, [rip+P256+24]
        sbb     \top, 0
        cmovc   rax, \t0
        cmovc   rdx, \t1
        cmovc   rbx, \t2
        cmovc   rsi, \t3
        mov     [rdi], rax
        mov     [rdi+8], rdx
        mov     [rdi+16], rbx
        mov     [rdi+24], rsi
        .endm

# p256_mul(out, a, b): a b / R mod p.
        .globl  p256_mul
        .balign 32
p256_mul:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rcx, rdx
        mov     rbx, [rcx]
        mov     rax, [rsi]
        mul     rbx
        mov     r8, rax
        mov     r9, rdx
        mov     rax, [rsi+8]
        mul     rbx
        add     r9, rax
        adc     rdx, 0
        mov     r10, rdx
        mov     rax, [rsi+16]
        mul     rbx
        add     r10, rax
        adc     rdx, 0
        mov     r11, rdx
        mov     rax, [rsi+24]
        mul     rbx
        add     r11, rax
        adc     rdx, 0
        mov     r12, rdx
        xor     r13d, r13d
        clear256 r8, r9, r10, r11, r12, r13
        row4    rcx+8, r9, r10, r11, r12, r13, r8
        clear256 r9, r10, r11, r12, r13, r8
        row4    rcx+16, r10, r11, r12, r13, r8, r9
        clear256 r10, r11, r12, r13, r8, r9
        row4    rcx+24, r11, r12, r13, r8, r9, r10
        clear256 r11, r12, r13, r8, r9, r10
        final256 r12, r13, r8, r9, r10
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# One limb of the low half cleared, the half turning: t0 becomes the
# limb above t3 (a half below 2^256 stays below it: (h + t0 p) / 2^64).
        .macro turn256 t0, t1, t2, t3
        mov     rbx, \t0
        shl     rbx, 32
        mov     rcx, \t0
        shr     rcx, 32
        mov     rax, \t0
        sub     rax, rbx
        sbb     \t0, rcx
        add     \t1, rbx
        adc     \t2, rcx
        adc     \t3, rax
        adc     \t0, 0
        .endm

# p256_square(out, a): a a / R mod p.
        .globl  p256_square
        .balign 32
p256_square:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        # The products of two different limbs, once each.
        mov     rcx, [rsi]
        mov     rax, [rsi+8]
        mul     rcx
        mov     r9, rax
        mov     r10, rdx
        mov     rax, [rsi+16]
        mul     rcx
        add     r10, rax
        adc     rdx, 0
        mov     r11, rdx
        mov     rax, [rsi+24]
        mul     rcx
        add     r11, rax
        adc     rdx, 0
        mov     r12, rdx
        mov     rcx, [rsi+8]
        mov     rax, [rsi+16]
        mul     rcx
        add     r11, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+24]
        mul     rcx
        add     r12, rbx
        adc     rdx, 0
        add     r12, rax
        adc     rdx, 0
        mov     r13, rdx
        mov     rax, [rsi+24]
        mul     qword ptr [rsi+16]
        add     r13, rax
        adc     rdx, 0
        mov     r14, rdx
        # Twice them, and the squares.
        xor     r15d, r15d
        add     r9, r9
        adc     r10, r10
        adc     r11, r11
        adc     r12, r12
        adc     r13, r13
        adc     r14, r14
        adc     r15, 0
        mov     rax, [rsi]
        mul     rax
        mov     r8, rax
        mov     rbx, rdx
        mov     rax, [rsi+8]
        mul     rax
        add     r9, rbx
        adc     r10, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+16]
        mul     rax
        add     r11, rbx
        adc     r12, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+24]
        mul     rax
        add     r13, rbx
        adc     r14, rax
        adc     r15, rdx
        turn256 r8, r9, r10, r11
        turn256 r9, r10, r11, r8
        turn256 r10, r11, r8, r9
        turn256 r11, r8, r9, r10
        add     r8, r12
        adc     r9, r13
        adc     r10, r14
        adc     r11, r15
        mov     r12d, 0
        adc     r12, 0
        final256 r8, r9, r10, r11, r12
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# p256_add(out, a, b): a + b mod p.
        .globl  p256_add
        .balign 32
p256_add:
        push    rbx
        mov     r8, [rsi]
        mov     r9, [rsi+8]
        mov     r10, [rsi+16]
        mov     r11, [rsi+24]
        xor     ecx, ecx
        add     r8, [rdx]
        adc     r9, [rdx+8]
        adc     r10, [rdx+16]
        adc     r11, [rdx+24]
        adc     rcx, 0
        final256 r8, r9, r10, r11, rcx
        pop     rbx
        ret

# p256_sub(out, a, b): a - b mod p.
        .globl  p256_sub
        .balign 32
p256_sub:
        mov     r8, [rsi]
        mov     r9, [rsi+8]
        mov     r10, [rsi+16]
        mov     r11, [rsi+24]
        sub     r8, [rdx]
        sbb     r9, [rdx+8]
        sbb     r10, [rdx+16]
        sbb     r11, [rdx+24]
        sbb     rax, rax
        # p, or 0 when nothing was borrowed.
        mov     rcx, [rip+P256+8]
        and     rcx, rax
        mov     rdx, [rip+P256+24]
        and     rdx, rax
        add     r8, rax
        adc     r9, rcx
        adc     r10, 0
        adc     r11, rdx
        mov     [rdi], r8
        mov     [rdi+8], r9
        mov     [rdi+16], r10
        mov     [rdi+24], r11
        ret

        .balign 8
P256:   .quad   0xffffffffffffffff, 0x00000000ffffffff, 0, 0xffffffff00000001

# --- P-384 ------------------------------------------------------------
# p = 2^384 - 2^128 - 2^96 + 2^32 - 1, R = 2^384, -p^-1 mod 2^64 =
# 2^32 + 1. With q = t0 (2^32 + 1) mod 2^64, t + q p is a multiple of
# 2^64, and q p = q 2^384 - q (2^128 + 2^96 - 2^32 + 1): what is taken
# away has the low limb t0 and, l and h the halves of q << 32, the limbs
# l - h - (q < l) and q + h - (the borrow of that) above it.

# t0..t6 += a * the limb at \b; t7 (0 before) gets the carry.
        .macro row6 b, t0, t1, t2, t3, t4, t5, t6, t7
        mov     rax, [rsi]
        mul     qword ptr [\b]
        add     \t0, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+8]
        mul     qword ptr [\b]
        add     \t1, rbx
        adc     rdx, 0
        add     \t1, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+16]
        mul     qword ptr [\b]
        add     \t2, rbx
        adc     rdx, 0
        add     \t2, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+24]
        mul     qword ptr [\b]
        add     \t3, rbx
        adc     rdx, 0
        add     \t3, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+32]
        mul     qword ptr [\b]
        add     \t4, rbx
        adc     rdx, 0
        add     \t4, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+40]
        mul     qword ptr [\b]
        add     \t5, rbx
        adc     rdx, 0
        add     \t5, rax
        adc     rdx, 0
        add     \t6, rdx
        adc     \t7, 0
        .endm

# q p / 2^64's parts for the limb t0: rax = q, rdx and rbx the two limbs
# to take from t1 and t2, t0 the carry to take from t3.
        .macro parts384 t0
        mov     rax, \t0
        shl     rax, 32
        add     rax, \t0
        mov     rdx, rax
        shl     rdx, 32
        mov     rbx, rax
        shr     rbx, 32
        cmp     rax, rdx
        sbb     rdx, rbx
        # (h = 0 means q < 2^32, l = q 2^32 >= q, and nothing borrowed:
        # h - 1 does not go below zero.)
        sbb     rbx, 0
        mov     \t0, 0
        add     rbx, rax
        adc     \t0, 0
        .endm

# t0..t7 += q p: t0 becomes 0, the next row's top limb.
        .macro clear384 t0, t1, t2, t3, t4, t5, t6, t7
        parts384 \t0
        sub     \t1, rdx
        sbb     \t2, rbx
        sbb     \t3, \t0
        sbb     \t4, 0
        sbb     \t5, 0
        sbb     rax, 0
        xor     \t0, \t0
        add     \t6, rax
        adc     \t7, 0
        .endm

# One limb of the low half cleared, the half turning.
        .macro turn384 t0, t1, t2, t3, t4, t5
        parts384 \t0
        sub     \t1, rdx
        sbb     \t2, rbx
        sbb     \t3, \t0
        sbb     \t4, 0
        sbb     \t5, 0
        sbb     rax, 0
        mov     \t0, rax
        .endm

# The number t0..t5 with the carry `top` (below 2p), less p unless that
# goes below zero, to rdi. Uses rax, rdx, rbx, rcx, rsi and s.
        .macro final384 t0, t1, t2, t3, t4, t5, top, s
        mov     rax, \t0
        mov     rdx, \t1
        mov     rbx, \t2
        mov     rcx, \t3
        mov     rsi, \t4
        mov     \s, \t5
        sub     rax, [rip+P384]
        sbb     rdx, [rip+P384+8]
        sbb     rbx, -2
        sbb     rcx, -1
        sbb     rsi, -1
        sbb     \s, -1
        sbb     \top, 0
        cmovc   rax, \t0
        cmovc   rdx, \t1
        cmovc   rbx, \t2
        cmovc   rcx, \t3
        cmovc   rsi, \t4
        cmovc   \s, \t5
        mov     [rdi], rax
        mov     [rdi+8], rdx
        mov     [rdi+16], rbx
        mov     [rdi+24], rcx
        mov     [rdi+32], rsi
        mov     [rdi+40], \s
        .endm

# p384_mul(out, a, b): a b / R mod p.
        .globl  p384_mul
        .balign 32
p384_mul:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rcx, rdx
        xor     r8d, r8d
        xor     r9d, r9d
        xor     r10d, r10d
        xor     r11d, r11d
        xor     r12d, r12d
        xor     r13d, r13d
        xor     r14d, r14d
        xor     r15d, r15d
        row6    rcx, r8, r9, r10, r11, r12, r13, r14, r15
        clear384 r8, r9, r10, r11, r12, r13, r14, r15
        row6    rcx+8, r9, r10, r11, r12, r13, r14, r15, r8
        clear384 r9, r10, r11, r12, r13, r14, r15, r8
        row6    rcx+16, r10, r11, r12, r13, r14, r15, r8, r9
        clear384 r10, r11, r12, r13, r14, r15, r8, r9
        row6    rcx+24, r11, r12, r13, r14, r15, r8, r9, r10
        clear384 r11, r12, r13, r14, r15, r8, r9, r10
        row6    rcx+32, r12, r13, r14, r15, r8, r9, r10, r11
        clear384 r12, r13, r14, r15, r8, r9, r10, r11
        row6    rcx+40, r13, r14, r15, r8, r9, r10, r11, r12
        clear384 r13, r14, r15, r8, r9, r10, r11, r12
        final384 r14, r15, r8, r9, r10, r11, r12, r13
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# rax:rdx = the limb in rcx times the limb at \m, added to \lo with the
# carry limb rbx, the new carry in rbx.
        .macro step m, lo
        mov     rax, [\m]
        mul     rcx
        add     \lo, rbx
        adc     rdx, 0
        add     \lo, rax
        adc     rdx, 0
        mov     rbx, rdx
        .endm

# p384_square(out, a): a a / R mod p.
        .globl  p384_square
        .balign 32
p384_square:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 48
        # The products of two different limbs, once each: limbs 1 to 10,
        # the first five as they are done to the stack's 1 to 5.
        mov     rcx, [rsi]
        mov     rax, [rsi+8]
        mul     rcx
        mov     r8, rax
        mov     r9, rdx
        mov     rax, [rsi+16]
        mul     rcx
        add     r9, rax
        adc     rdx, 0
        mov     r10, rdx
        mov     rax, [rsi+24]
        mul     rcx
        add     r10, rax
        adc     rdx, 0
        mov     r11, rdx
        mov     rax, [rsi+32]
        mul     rcx
        add     r11, rax
        adc     rdx, 0
        mov     r12, rdx
        mov     rax, [rsi+40]
        mul     rcx
        add     r12, rax
        adc     rdx, 0
        mov     r13, rdx
        # r8..r13: limbs 1 to 6.
        mov     [rsp+8], r8
        mov     [rsp+16], r9
        mov     rcx, [rsi+8]
        xor     ebx, ebx
        step    rsi+16, r10
        step    rsi+24, r11
        step    rsi+32, r12
        step    rsi+40, r13
        mov     r14, rbx
        # r10..r14: limbs 3 to 7.
        mov     [rsp+24], r10
        mov     [rsp+32], r11
        mov     rcx, [rsi+16]
        xor     ebx, ebx
        step    rsi+24, r12
        step    rsi+32, r13
        step    rsi+40, r14
        mov     r15, rbx
        # r12..r15: limbs 5 to 8.
        mov     [rsp+40], r12
        mov     rcx, [rsi+24]
        xor     ebx, ebx
        step    rsi+32, r14
        step    rsi+40, r15
        mov     r8, rbx
        # r13..r15, r8: limbs 6 to 9.
        mov     rcx, [rsi+32]
        xor     ebx, ebx
        step    rsi+40, r8
        mov     r9, rbx
        # r13 r14 r15 r8 r9: limbs 6 to 10. Twice all, limb 11 in r10.
        xor     r10d, r10d
        mov     rax, [rsp+8]
        add     rax, rax
        mov     [rsp+8], rax
        mov     rax, [rsp+16]
        adc     rax, rax
        mov     [rsp+16], rax
        mov     rax, [rsp+24]
        adc     rax, rax
        mov     [rsp+24], rax
        mov     rax, [rsp+32]
        adc     rax, rax
        mov     [rsp+32], rax
        mov     rax, [rsp+40]
        adc     rax, rax
        mov     [rsp+40], rax
        adc     r13, r13
        adc     r14, r14
        adc     r15, r15
        adc     r8, r8
        adc     r9, r9
        adc     r10, 0
        # The squares.
        mov     rax, [rsi]
        mul     rax
        mov     [rsp], rax
        mov     rbx, rdx
        mov     rax, [rsi+8]
        mul     rax
        add     [rsp+8], rbx
        adc     [rsp+16], rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+16]
        mul     rax
        add     [rsp+24], rbx
        adc     [rsp+32], rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+24]
        mul     rax
        add     [rsp+40], rbx
        adc     r13, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+32]
        mul     rax
        add     r14, rbx
        adc     r15, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rsi+40]
        mul     rax
        add     r8, rbx
        adc     r9, rax
        adc     r10, rdx
        # The low half (the stack's limbs) cleared in r11, r12, rcx, rsi
        # and two of the high half's registers, which wait on the stack.
        mov     r11, [rsp]
        mov     r12, [rsp+8]
        mov     rcx, [rsp+16]
        mov     rsi, [rsp+24]
        mov     rax, [rsp+32]
        mov     rdx, [rsp+40]
        mov     [rsp], r13
        mov     [rsp+8], r14
        mov     [rsp+16], r15
        mov     r13, rax
        mov     r14, rdx
        turn384 r11, r12, rcx, rsi, r13, r14
        turn384 r12, rcx, rsi, r13, r14, r11
        turn384 rcx, rsi, r13, r14, r11, r12
        turn384 rsi, r13, r14, r11, r12, rcx
        turn384 r13, r14, r11, r12, rcx, rsi
        turn384 r14, r11, r12, rcx, rsi, r13
        # r11 r12 rcx rsi r13 r14, and the high half [rsp] [rsp+8]
        # [rsp+16] r8 r9 r10.
        add     r11, [rsp]
        adc     r12, [rsp+8]
        adc     rcx, [rsp+16]
        adc     r8, rsi
        adc     r9, r13
        adc     r10, r14
        mov     r13d, 0
        adc     r13, 0
        mov     r14, rcx
        final384 r11, r12, r14, r8, r9, r10, r13, r15
        add     rsp, 48
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# p384_add(out, a, b): a + b mod p.
        .globl  p384_add
        .balign 32
p384_add:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r8, [rsi]
        mov     r9, [rsi+8]
        mov     r10, [rsi+16]
        mov     r11, [rsi+24]
        mov     r12, [rsi+32]
        mov     r13, [rsi+40]
        xor     r14d, r14d
        add     r8, [rdx]
        adc     r9, [rdx+8]
        adc     r10, [rdx+16]
        adc     r11, [rdx+24]
        adc     r12, [rdx+32]
        adc     r13, [rdx+40]
        adc     r14, 0
        final384 r8, r9, r10, r11, r12, r13, r14, r15
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# p384_sub(out, a, b): a - b mod p.
        .globl  p384_sub
        .balign 32
p384_sub:
        push    rbx
        push    r12
        mov     r8, [rsi]
        mov     r9, [rsi+8]
        mov     r10, [rsi+16]
        mov     r11, [rsi+24]
        mov     rbx, [rsi+32]
        mov     r12, [rsi+40]
        sub     r8, [rdx]
        sbb     r9, [rdx+8]
        sbb     r10, [rdx+16]
        sbb     r11, [rdx+24]
        sbb     rbx, [rdx+32]
        sbb     r12, [rdx+40]
        sbb     rax, rax
        # p, or 0 when nothing was borrowed.
        mov     rcx, [rip+P384]
        and     rcx, rax
        mov     rdx, [rip+P384+8]
        and     rdx, rax
        mov     rsi, -2
        and     rsi, rax
        add     r8, rcx
        adc     r9, rdx
        adc     r10, rsi
        adc     r11, rax
        adc     rbx, rax
        adc     r12, rax
        mov     [rdi], r8
        mov     [rdi+8], r9
        mov     [rdi+16], r10
        mov     [rdi+24], r11
        mov     [rdi+32], rbx
        mov     [rdi+40], r12
        pop     r12
        pop     rbx
        ret

        .balign 8
P384:   .quad   0x00000000ffffffff, 0xffffffff00000000

# --- Any odd modulus --------------------------------------------------

# mont_mul(out, a, b, m, inverse, n): a b / 2^(64 n) mod m for numbers of
# n limbs, inverse = -m^-1 mod 2^64, b < m (a may be any n limbs).
#
# Row by row (one limb of b): t += a b_i + q m, q clearing t's lowest
# limb, both products in one pass, t a limb down. t (n + 1 limbs) is on
# the stack, wiped at the end.
#
# In a row: rsi a, rcx m, r8 b_i, r9 q, r10 the index, r11 a b_i's carry,
# rbx q m's carry, r12 n, r13 t.
        .globl  mont_mul
        .balign 32
mont_mul:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, r9
        mov     rax, rsp
        lea     r13, [r12*8+72]
        sub     rsp, r13
        and     rsp, -32
        # [rsp] the stack before, out, inverse, b, b's end; then t.
        mov     [rsp], rax
        mov     [rsp+8], rdi
        mov     [rsp+16], r8
        lea     rax, [rdx+r12*8]
        mov     [rsp+32], rax
        mov     r14, rdx
        lea     r13, [rsp+40]
        xor     eax, eax
        xor     r10d, r10d
1:      mov     [r13+r10*8], rax
        inc     r10
        cmp     r10, r12
        jbe     1b
        .balign 16
2:      mov     r8, [r14]
        add     r14, 8
        mov     [rsp+24], r14
        # The first limb makes q and is dropped.
        mov     rax, [rsi]
        mul     r8
        add     rax, [r13]
        adc     rdx, 0
        mov     r11, rdx
        mov     r15, rax
        mov     r9, rax
        imul    r9, [rsp+16]
        mov     rax, [rcx]
        mul     r9
        add     rax, r15
        adc     rdx, 0
        mov     rbx, rdx
        mov     r10d, 1
        cmp     r10, r12
        jae     4f
        .balign 16
3:      mov     rax, [rsi+r10*8]
        mul     r8
        add     r11, rax
        mov     rax, [rcx+r10*8]
        mov     r14, rdx
        adc     r14, 0
        add     r11, [r13+r10*8]
        adc     r14, 0
        mul     r9
        add     rbx, rax
        adc     rdx, 0
        add     rbx, r11
        adc     rdx, 0
        mov     [r13+r10*8-8], rbx
        mov     r11, r14
        mov     rbx, rdx
        inc     r10
        cmp     r10, r12
        jb      3b
        # The top: t_n + both carries (below 2^65).
4:      xor     edx, edx
        add     rbx, r11
        adc     rdx, 0
        add     rbx, [r13+r12*8]
        adc     rdx, 0
        mov     [r13+r12*8-8], rbx
        mov     [r13+r12*8], rdx
        mov     r14, [rsp+24]
        cmp     r14, [rsp+32]
        jb      2b
        # t - m to out, then whichever of the two is below m; t wiped.
        mov     rdi, [rsp+8]
        xor     r10d, r10d
        mov     r11, r12
5:      mov     rax, [r13+r10*8]
        sbb     rax, [rcx+r10*8]
        mov     [rdi+r10*8], rax
        lea     r10, [r10+1]
        dec     r11
        jnz     5b
        mov     rax, [r13+r12*8]
        sbb     rax, 0
        # rax: all ones when t < m.
        sbb     rax, rax
        xor     r10d, r10d
        xor     r9d, r9d
6:      mov     rdx, [r13+r10*8]
        mov     r8, [rdi+r10*8]
        xor     rdx, r8
        and     rdx, rax
        xor     rdx, r8
        mov     [rdi+r10*8], rdx
        mov     [r13+r10*8], r9
        inc     r10
        cmp     r10, r12
        jb      6b
        mov     rsp, [rsp]
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# mont4_mul(out, a, b, m, inverse): mont_mul for four limbs, unrolled (the
# order of P-256, Ed25519's).
        .macro clear4 t0, t1, t2, t3, t4, t5
        mov     r15, \t0
        imul    r15, [rsp]
        mov     rax, [rcx]
        mul     r15
        add     \t0, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rcx+8]
        mul     r15
        add     \t1, rbx
        adc     rdx, 0
        add     \t1, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rcx+16]
        mul     r15
        add     \t2, rbx
        adc     rdx, 0
        add     \t2, rax
        adc     rdx, 0
        mov     rbx, rdx
        mov     rax, [rcx+24]
        mul     r15
        add     \t3, rbx
        adc     rdx, 0
        add     \t3, rax
        adc     rdx, 0
        add     \t4, rdx
        adc     \t5, 0
        .endm

        .globl  mont4_mul
        .balign 32
mont4_mul:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        push    r8
        mov     r14, rdx
        xor     r8d, r8d
        xor     r9d, r9d
        xor     r10d, r10d
        xor     r11d, r11d
        xor     r12d, r12d
        xor     r13d, r13d
        row4    r14, r8, r9, r10, r11, r12, r13
        clear4  r8, r9, r10, r11, r12, r13
        row4    r14+8, r9, r10, r11, r12, r13, r8
        clear4  r9, r10, r11, r12, r13, r8
        row4    r14+16, r10, r11, r12, r13, r8, r9
        clear4  r10, r11, r12, r13, r8, r9
        row4    r14+24, r11, r12, r13, r8, r9, r10
        clear4  r11, r12, r13, r8, r9, r10
        mov     rax, r12
        mov     rdx, r13
        mov     rbx, r8
        mov     rsi, r9
        sub     rax, [rcx]
        sbb     rdx, [rcx+8]
        sbb     rbx, [rcx+16]
        sbb     rsi, [rcx+24]
        sbb     r10, 0
        cmovc   rax, r12
        cmovc   rdx, r13
        cmovc   rbx, r8
        cmovc   rsi, r9
        mov     [rdi], rax
        mov     [rdi+8], rdx
        mov     [rdi+16], rbx
        mov     [rdi+24], rsi
        pop     r8
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# mod_add(out, a, b, m, n): a + b mod m, for a, b < m of n limbs.
        .globl  mod_add
        .balign 32
mod_add:
        push    rbx
        # The sum to out, then m off it when that leaves something. The
        # borrow is found first: out may be a or b, never m.
        xor     r9d, r9d
        mov     r10, r8
1:      mov     rax, [rsi+r9*8]
        adc     rax, [rdx+r9*8]
        mov     [rdi+r9*8], rax
        lea     r9, [r9+1]
        dec     r10
        jnz     1b
        sbb     r11, r11
        xor     r9d, r9d
        mov     r10, r8
2:      mov     rax, [rdi+r9*8]
        sbb     rax, [rcx+r9*8]
        lea     r9, [r9+1]
        dec     r10
        jnz     2b
        sbb     rax, rax
        # Take m off when the sum carried or nothing was borrowed.
        not     rax
        or      r11, rax
        xor     r9d, r9d
        xor     r10d, r10d
3:      mov     rax, [rcx+r9*8]
        and     rax, r11
        neg     r10
        mov     rbx, [rdi+r9*8]
        sbb     rbx, rax
        sbb     r10, r10
        neg     r10
        mov     [rdi+r9*8], rbx
        inc     r9
        cmp     r9, r8
        jb      3b
        pop     rbx
        ret

# mod_sub(out, a, b, m, n): a - b mod m, for a, b < m of n limbs.
        .globl  mod_sub
        .balign 32
mod_sub:
        push    rbx
        xor     r9d, r9d
        mov     r10, r8
1:      mov     rax, [rsi+r9*8]
        sbb     rax, [rdx+r9*8]
        mov     [rdi+r9*8], rax
        lea     r9, [r9+1]
        dec     r10
        jnz     1b
        sbb     r11, r11
        xor     r9d, r9d
        xor     r10d, r10d
2:      mov     rax, [rcx+r9*8]
        and     rax, r11
        neg     r10
        mov     rbx, [rdi+r9*8]
        adc     rbx, rax
        sbb     r10, r10
        neg     r10
        mov     [rdi+r9*8], rbx
        inc     r9
        cmp     r9, r8
        jb      2b
        pop     rbx
        ret

# pick(out, table, index, words, count): out = the entry `index` (from 0)
# of a table of `count` entries of `words` limbs (an even number), read
# whole; zeroes for an index out of it.
        .globl  pick
        .balign 32
pick:
        movdqu  xmm6, [rip+ONE]
        movq    xmm5, rdx
        punpcklqdq xmm5, xmm5
        xor     r9d, r9d
        # Two limbs of every entry at a time.
1:      pxor    xmm0, xmm0
        pxor    xmm4, xmm4
        lea     r10, [rsi+r9*8]
        mov     r11, r8
2:      movdqa  xmm1, xmm4
        pcmpeqd xmm1, xmm5
        pshufd  xmm2, xmm1, 0xb1
        pand    xmm1, xmm2
        movdqu  xmm3, [r10]
        pand    xmm3, xmm1
        por     xmm0, xmm3
        paddq   xmm4, xmm6
        lea     r10, [r10+rcx*8]
        dec     r11
        jnz     2b
        movdqu  [rdi+r9*8], xmm0
        add     r9, 2
        cmp     r9, rcx
        jb      1b
        ret

        .balign 8
ONE:    .quad   1, 1
