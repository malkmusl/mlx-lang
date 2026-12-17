#include <stdio.h>
struct S3 { char c[3]; };
struct S16 { long a, b; };
constexpr int arr[10] = {};
constexpr long cd = &arr[7] - &arr[2];
int main() {
  short s[100]; S3 t[50]; S16 u[20]; long l[9];
  volatile int i = 37, j = 5;
  printf("%ld %ld %ld %ld %ld\n", (long)(&s[i] - &s[j]), (long)(&s[j] - &s[i]), (long)(&t[i] - &t[j]), (long)(&u[j+10] - &u[i-30]), (long)(&l[1]-&l[8]));
  printf("%ld\n", cd);
  return 0;
}
