# What the processor can do, for std/src/crypto/machine.mlx: CPUID, once
# a program.
#
# tools/crypto/generate.py assembles this (GNU as) and writes
# std/src/crypto/x86_64/cpu.mlx.
        .intel_syntax noprefix
        .text

# cpu_features() -> 1: SSSE3; 2: AES, PCLMULQDQ, SSSE3 and SSE4.1; 4: SHA,
# SSSE3 and SSE4.1. (Leaf 1's ecx: bit 1 PCLMULQDQ, 9 SSSE3, 19 SSE4.1,
# 25 AES; leaf 7's ebx: bit 29 SHA.)
        .globl  cpu_features
cpu_features:
        push    rbx
        xor     r8d, r8d
        xor     eax, eax
        cpuid
        mov     r9d, eax
        test    eax, eax
        jz      9f
        mov     eax, 1
        cpuid
        mov     r10d, ecx
        bt      r10d, 9
        jnc     9f
        or      r8d, 1
        mov     eax, r10d
        and     eax, 0x02080002
        cmp     eax, 0x02080002
        jne     1f
        or      r8d, 2
1:      bt      r10d, 19
        jnc     9f
        cmp     r9d, 7
        jb      9f
        mov     eax, 7
        xor     ecx, ecx
        cpuid
        bt      ebx, 29
        jnc     9f
        or      r8d, 4
9:      mov     eax, r8d
        pop     rbx
        ret
