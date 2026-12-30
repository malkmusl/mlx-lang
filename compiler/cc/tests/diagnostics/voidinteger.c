// The same where a long double has the function made by the other back end.
void note(void);
long double choose(long double a) {
    int found = 1;
    while (note()) found++;
    return a + found;
}
