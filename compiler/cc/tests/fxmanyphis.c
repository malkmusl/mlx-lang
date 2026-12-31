/* Many values that meet at the end of a switch, each written in few of
   its arms: written back as LIR the function has far more instructions
   than it has nodes (a store an edge and a value), so the exporter's
   arrays grow while it writes the end of a block. What the block's own
   table took went back then with the new arrays in it, and the next
   table was written over the function's first instructions. */
#include <stdio.h>
__attribute__((noinline)) long meet(long a, long b, long c) {
    long v0 = 0, v1 = 1, v2 = 2, v3 = 3, v4 = 4, v5 = 5, v6 = 6, v7 = 7, v8 = 8, v9 = 9, v10 = 10, v11 = 11, v12 = 12, v13 = 13, v14 = 14, v15 = 15, v16 = 16, v17 = 17, v18 = 18, v19 = 19;
    for (long round = 0; round < 9; round++) {
        switch (a) {
        case 0: v0 += b * 3; break;
        case 1: v1 += b * 4; break;
        case 2: v2 += b * 5; break;
        case 3: v3 += b * 6; break;
        case 4: v4 += b * 7; break;
        case 5: v5 += b * 8; break;
        case 6: v6 += b * 9; break;
        case 7: v7 += b * 10; break;
        case 8: v8 += b * 11; break;
        case 9: v9 += b * 12; break;
        case 10: v10 += b * 13; break;
        case 11: v11 += b * 14; break;
        case 12: v12 += b * 15; break;
        case 13: v13 += b * 16; break;
        case 14: v14 += b * 17; break;
        case 15: v15 += b * 18; break;
        case 16: v16 += b * 19; break;
        case 17: v17 += b * 20; break;
        case 18: v18 += b * 21; break;
        case 19: v19 += b * 22; break;
        case 20: v0 += b * 23; break;
        case 21: v1 += b * 24; break;
        case 22: v2 += b * 25; break;
        case 23: v3 += b * 26; break;
        case 24: v4 += b * 27; break;
        case 25: v5 += b * 28; break;
        case 26: v6 += b * 29; break;
        case 27: v7 += b * 30; break;
        case 28: v8 += b * 31; break;
        case 29: v9 += b * 32; break;
        case 30: v10 += b * 33; break;
        case 31: v11 += b * 34; break;
        case 32: v12 += b * 35; break;
        case 33: v13 += b * 36; break;
        case 34: v14 += b * 37; break;
        case 35: v15 += b * 38; break;
        case 36: v16 += b * 39; break;
        case 37: v17 += b * 40; break;
        case 38: v18 += b * 41; break;
        case 39: v19 += b * 42; break;
        case 40: v0 += b * 43; break;
        case 41: v1 += b * 44; break;
        case 42: v2 += b * 45; break;
        case 43: v3 += b * 46; break;
        case 44: v4 += b * 47; break;
        case 45: v5 += b * 48; break;
        case 46: v6 += b * 49; break;
        case 47: v7 += b * 50; break;
        case 48: v8 += b * 51; break;
        case 49: v9 += b * 52; break;
        case 50: v10 += b * 53; break;
        case 51: v11 += b * 54; break;
        case 52: v12 += b * 55; break;
        case 53: v13 += b * 56; break;
        case 54: v14 += b * 57; break;
        case 55: v15 += b * 58; break;
        case 56: v16 += b * 59; break;
        case 57: v17 += b * 60; break;
        case 58: v18 += b * 61; break;
        case 59: v19 += b * 62; break;
        default: v0 = b; break;
        }
        a = (a * 5 + 1 + (v3 & 1)) & 63;
        b += v3;
    }
    long h = b;
    h = h * 31 + v0;
    h = h * 31 + v1;
    h = h * 31 + v2;
    h = h * 31 + v3;
    h = h * 31 + v4;
    h = h * 31 + v5;
    h = h * 31 + v6;
    h = h * 31 + v7;
    h = h * 31 + v8;
    h = h * 31 + v9;
    h = h * 31 + v10;
    h = h * 31 + v11;
    h = h * 31 + v12;
    h = h * 31 + v13;
    h = h * 31 + v14;
    h = h * 31 + v15;
    h = h * 31 + v16;
    h = h * 31 + v17;
    h = h * 31 + v18;
    h = h * 31 + v19;
    return h;
}
int main(void) {
    unsigned long h = 0;
    for (long a = 0; a < 64; a++)
        for (long b = 0; b < 40; b++) h = h * 1099511628211ul + (unsigned long)meet(a, b, a ^ b);
    printf("%lu\n", h);
    return 0;
}
