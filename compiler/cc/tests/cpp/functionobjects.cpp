// The function objects of <functional> without a type, `std::greater<>`:
// each compares or computes its arguments (only less, equal_to and plus did).
#include <cstdio>
#include <functional>
#include <numeric>
#include <vector>
#include <string>
int main() { printf("%d\n", std::multiplies<>{}(3, 4)); std::vector<int> v{1, 2, 3, 4}; printf("%d\n", std::accumulate(v.begin(), v.end(), 1, std::multiplies<>())); printf("%g\n", std::minus<>{}(3.5, 1)); 
 printf("%d %d %d\n", std::equal_to<>{}(3, 3), std::greater<>{}(3, 2), std::less<>{}(3, 2)); printf("%d\n", std::bit_or<>{}(3, 4)); printf("%d %d\n", std::bit_and<>{}(6, 4), std::bit_xor<>{}(6, 4)); printf("%d %d %d\n", std::divides<>{}(7, 2), std::modulus<>{}(7, 4), std::negate<>{}(7)); printf("%d %d %d\n", std::logical_and<>{}(1, 0), std::logical_or<>{}(1, 0), std::logical_not<>{}(1)); }
