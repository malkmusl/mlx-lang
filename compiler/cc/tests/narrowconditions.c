/* A constant condition behind a narrowing conversion is tested after the
   conversion: `if ((unsigned char)256)` is false. */
int printf(const char *, ...);

enum small { ONE = 1 };

static int turns(void) {
    int n = 0;
    for (int i = 0; i < 9; i++) {
        if ((short)4294901760u) break;
        if ((short)4294901761u) n++;
    }
    return n;
}
static int plain(void) { if ((unsigned char)256) return 1; return 0; }
static int negated(void) { if (!(unsigned char)256) return 1; return 0; }
static int both(void) { if ((unsigned)0x100000001l) return 1; else return 0; }
static int truth(void) { if ((_Bool)256) return 1; return 0; }
static int inner(void) { if ((long)(unsigned char)-256) return 1; return 0; }
static int named(void) { if ((enum small)ONE) return 1; return 0; }
static int whole(void) { while ((unsigned char)512) return 1; do { if ((signed char)128) return 2; } while ((short)65536); return 3; }
static int label(int x) { if (x) goto in; if ((unsigned char)256) { in: return 5; } return 6; }

int main(void) {
    printf("%d %d %d %d %d %d %d %d %d %d\n", turns(), plain(), negated(), both(), truth(), inner(), named(), whole(), label(0), label(1));
    return 0;
}
