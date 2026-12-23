// __attribute__((cleanup(f))) on a reference: refused, rather than the
// object it is bound to left without its cleanup.
static void end(int* p) { *p = 0; }
int use(int& of)
{
    __attribute__((cleanup(end))) int& r = of;
    return r;
}
