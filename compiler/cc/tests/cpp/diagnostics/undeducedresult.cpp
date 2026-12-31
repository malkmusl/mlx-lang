// A function whose result type its first return says, called in the
// expression of that return: no type yet, so no value (g++: use of 'auto
// down(int)' before deduction of 'auto').
auto down(int n)
{
    return n ? down(n - 1) : 0;
}
int main() { return down(3); }
