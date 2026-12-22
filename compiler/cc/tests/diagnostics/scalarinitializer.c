// A scalar initialized from a structure (C11 6.7.9p11: as simple
// assignment).
union U { double d; long l; };
double first(union U u)
{
    double d = u;
    return d;
}
