// Every call here is made in place: what b.cpp calls is made for it.
#include "bodies.h"
int fromA()
{
    Box box { 10 };
    return scaled(1) + box.half() + hidden(4) + box.whole() + doubled(2) + box.plus(1);
}
