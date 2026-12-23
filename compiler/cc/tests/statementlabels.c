/* The value of a statement expression whose last statement has a label. It
 * had none, and its value was whatever a register held. */
int printf(const char *, ...);
int f(int k) { return ({ if (k) goto done; k = 5; done: 3 + k; }); }
int g(int k) { return ({ if (k) goto done; k = 5; done: more: k; }); }
int main(void) { printf("%d %d %d %d\n", f(0), f(1), g(0), g(1)); int t = sizeof(({ a: 3.5; })); printf("%d\n", t); return 0; }
