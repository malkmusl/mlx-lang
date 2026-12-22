# mlxlibcpp

The C++ standard library for mlx-cc (`compiler/cc`, "C++"), written in
the C++ mlx-cc reads, over the C library (mlxlibc on MLX/Linux, glibc
elsewhere). It is small and grows with the compiler: what is here is
what programs use first.

    tools/build_mlxlibcpp.sh                  # mlx-out/libcpp/libmlxcpp.a
    MLX_CC_LIB=mlx-out/libcpp mlx-cc -o hello hello.cpp

mlx-cc links `libmlxcpp.a` into every C++ program by itself (from
`$MLX_CC_LIB`, from `lib/` next to the compiler, or from
`/usr/local/lib/mlx-cc/lib`; `-nostdlib++` leaves it out), and the math
library with it. Objects linked on their own are C++ with `-x c++`
(`mlx-cc -x c++ -o prog a.o b.o`) or with `-lmlxcpp`, as `g++` is the
driver for linking C++ objects. The headers are the compiler's, under
`compiler/cc/include/c++`.

## What is there

- `<new>` and `new.cpp`, `new_array.cpp`, `delete.cpp`,
  `delete_array.cpp`: `operator new`, `new[]`, `delete`, `delete[]`
  over malloc and free, one object each (a program defining some of
  them wins: the archive's others are taken only when needed, and
  `new[]` and `delete[]` call the program's `new` and `delete`), and
  placement new (built into mlx-cc). The other forms the same way, a
  file each: `std::nothrow` (`new_nothrow.cpp`, `new_array_nothrow.cpp`:
  the plain forms, which end the program rather than return null),
  `std::align_val_t` (`new_aligned.cpp` over posix_memalign, and its
  array and nothrow forms), and the sized, aligned and nothrow
  `delete` and `delete[]` (`delete_*.cpp`). `std::allocator` takes the
  aligned forms for a type aligned beyond 16 bytes; a new-expression
  of such a type does not yet (mlx-cc calls `operator new(size_t)`).
- `<string>` and `string.cpp`: `std::string` (a NUL-ended buffer grown by
  doubling): construction from C strings, counts and copies, `=`, `+=`,
  `+`, the comparisons, `[]`, `at`, `front`, `back`, `begin`/`end` as
  `char *`, `size`, `empty`, `c_str`, `data`, `push_back`, `pop_back`,
  `append`, `assign`, `insert`, `erase`, `replace`, `substr`, `find`,
  `rfind`, `find_first_of`, `find_first_not_of`, `find_last_of`,
  `find_last_not_of`, `compare`, `swap`, `clear`, `reserve`, `resize`,
  `npos`; `to_string` for the integer and floating types, `stoi`, `stol`,
  `stoul`, `stod`, `stof`.
- `<iostream>` (`<ostream>`, `<istream>`) and `iostream.cpp`: `cout`,
  `cerr`, `clog` with `<<` for the built-in types, C strings and
  `std::string` (doubles as `%g` with `precision()`), `endl`, `flush`,
  `ends`, `write`, `put`; `cin` with `>>` for the built-in types, C
  strings and `std::string` (a whitespace-separated word), `get`,
  `peek`, `ignore`, `getline` into a buffer, `std::getline` into a
  string, `eof`, `fail`, `good`, `clear`, and a conversion to bool
  (`while (cin >> x)`, `while (getline(cin, line))`). The stream objects are plain
  aggregates over stdio's streams, so a program's own globals may use
  them in their constructors.
- `<vector>`: `std::vector<T>` (a doubling array; pointers as iterators)
  with `push_back`, `pop_back`, `[]`, `at`, `front`, `back`, `begin`,
  `end`, `data`, `size`, `capacity`, `empty`, `reserve`, `resize`,
  `assign`, `insert`, `erase`, `clear`, `swap`, `==`, `!=`; elements are
  constructed and destroyed as C++ asks, through placement new.
- `<sstream>`: `std::ostringstream` (`stringstream` too) with the `<<`
  of ostream into a string and `str()`, `std::istringstream` with `>>`
  for the built-in types and strings and `getline`.
- `<memory>`: `std::unique_ptr` (a copy takes the pointer over, as a
  move would), `std::shared_ptr` (counted owners), `make_unique` and
  `make_shared` for up to two constructor arguments. `std::move` (in
  `<utility>`) is the identity: mlx-cc does not tell `&&` from `&`.
- `<map>` and `<set>`: `std::map<K, V>` and `std::set<K>` as sorted
  vectors (binary search, insertion in place: an insertion or erasure
  moves what follows, so iterators do not survive them) with `[]`, `at`,
  `find`, `count`, `insert` (a pair of iterator and bool), `erase`,
  `lower_bound`, `upper_bound`, `begin`, `end`, `size`, `empty`,
  `clear`, `swap`; iterators are pointers to the pairs or keys, and the
  keys compare with `<` (no comparator parameter).
- `<utility>`: `std::pair`, `make_pair`, the comparisons, `std::swap`.
- `<algorithm>`: `min`, `max`, `fill`, `count`, `find`, `reverse`,
  `copy`, `equal`, `sort` (with or without a comparison), `unique`,
  `find_if`, `count_if`, `for_each`, `transform`, `remove_if` (with
  lambdas as predicates); `<numeric>`: `accumulate`. They take pointers
  (a vector's, a string's, an array's) as iterators.
- The C headers in `std`: `<cstdio>`, `<cstdlib>` (with `std::abs` for
  int, long, and in `<cmath>` double and float), `<cstring>`,
  `<cctype>`, `<cmath>`, `<cstddef>`, `<cstdint>`, `<cstdarg>`,
  `<climits>`, `<cfloat>`, `<cassert>`, `<cerrno>`, `<ctime>`.

## Not there

`<list>`, `<deque>`, `<functional>`, file streams, iterators that are
not pointers, a map or set as a tree (large ones insert slowly);
exceptions (`std::string::at` out of range aborts); formatting
flags beyond the precision (`setw`, `hex`, `fixed`); file and string
streams; wide strings; `std::abs(long long)` and the other `long long`
overloads (`long long` is `long` to mlx-cc).

## Check

`tools/check_cpp.sh` builds the library and runs `compiler/cc/tests/cpp`
(`stdlib.cpp` uses it, reading `stdlib.stdin`; `containers.cpp` and
`maps.cpp` its templates; `misc.cpp` the streams into strings and the
smart pointers; `interp.cpp` all of it together) against the
output of g++'s builds, on glibc and on mlxlibc.
