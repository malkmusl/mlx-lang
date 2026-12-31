// A condition without a value: no code can be right (it was compiled as
// false).
void note(void);
int choose(int a) {
    if (a == 1) return 2;
    if (a && note()) return 1;
    return 0;
}
