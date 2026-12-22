// unordered_map and unordered_set of keys that differ only in high bits
// (std::hash of an integer or a pointer is the value itself): each
// finds its keys, quickly (a table of power-of-two buckets that took the
// low bits alone kept all of them in one chain).
#include <unordered_map>
#include <unordered_set>
#include <cstdio>
int main() {
    std::unordered_map<long, int> m;
    for (long i = 0; i < 200000; i++) m[i << 20] = (int)i;
    long sum = 0;
    for (long i = 0; i < 200000; i += 7) sum += m.find(i << 20)->second;
    printf("map size %zu sum %ld missing %d\n", m.size(), sum, (int)(m.find(5) == m.end()));
    std::unordered_set<unsigned long> s;
    for (unsigned long i = 0; i < 100000; i++) s.insert(i << 32);
    for (unsigned long i = 0; i < 100000; i += 2) s.erase(i << 32);
    long walked = 0;
    for (unsigned long k : s) walked += (long)(k >> 32) & 1;
    printf("set size %zu odd %ld\n", s.size(), walked);
    return 0;
}
