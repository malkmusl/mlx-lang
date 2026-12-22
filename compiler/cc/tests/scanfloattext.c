// scanf's floating conversions take a byte only while it can extend the
// number, as glibc does, and leave the rest to the next directive.
// mlxlibc took every byte of [0-9.+-eExXpPa-fA-FinINtyTY] and dropped what
// strtod did not use: sscanf("3.14abc", "%lf%s") stored 1, not 2 with "abc".
#include <stdio.h>
int main(void) {
  const char *in[] = {"3.14abc","12px","1.5e+x","1.5ex","nancy","nan(12)z","nan(12","infinity!","infinit","info","0x1p4g","0x1.8p","0xg","0x","1e5f","-.e1","+-1",".","-","1..2","0x1.8p+","1e","12e3e4","inf","INFINITYx","0X1P-2z","00012ab","1.5e+3x", "1,5", 0};
  for (int i=0; in[i]; i++){ double d=-7; char s[64]="-"; int n=sscanf(in[i], "%lf%s", &d, s); printf("%-10s %d %g [%s]\n", in[i], n, d, s); }
  for (int i=0; in[i]; i++){ double d=-7; char s[64]="-"; int n=sscanf(in[i], "%3lf%s", &d, s); printf("w3 %-10s %d %g [%s]\n", in[i], n, d, s); }
  const char *hex[] = {"0x9", "0xI", "0X.i(4", "0x.30.", "0xp(I", "0X(", 0};
  for (int i=0; hex[i]; i++){ double d=-7; char s[64]="-"; int n=sscanf(hex[i], "%2lf%s", &d, s); int m=sscanf(hex[i], "%lf", &d); printf("hex %-8s %d %g [%s] %d\n", hex[i], n, d, s, m); }
  FILE *f = tmpfile(); fputs("1.5e+x 12px nancy", f); rewind(f); double d; char s[16]; int n = fscanf(f, "%lf%s", &d, s); printf("file %d %g %s\n", n, d, s); n = fscanf(f, "%lf%s", &d, s); printf("file %d %g %s\n", n, d, s); n = fscanf(f, "%lf%s", &d, s); printf("file %d %g %s\n", n, d, s);
  return 0; }
