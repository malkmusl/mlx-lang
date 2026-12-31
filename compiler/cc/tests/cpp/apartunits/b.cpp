#include "declared.h"
#include <stdio.h>
int main()
{
    Box box { 21 };
    printf("%d %d %d %d %d %d\n", fromA(), scaled(7), box.half(), doubled(5), box.plus(4), Box::made);
    return 0;
}
