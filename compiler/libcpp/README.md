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
- `<map>` and `<set>` (with their multi forms): a red-black tree
  (`<__rb_tree>`), iterators valid until their own node is erased.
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

A short string held in the object itself (every `std::string` has a
block of the heap: 15 ns against 2 of libstdc++'s); the library's own exceptions (`std::string::at` out of
range aborts), and what the standard promises when one of a program's
own (`-fexceptions`) comes from an element: a vector that grows moves its
elements and does not take them back when a copy or a move throws (a
sort that is thrown out of leaves its elements usable and nothing behind:
`compiler/cc/tests/cpp/sortsthatthrow.cpp`); a vector's elements at more
than 16 bytes' alignment on another C library (`--host-libc`; mlxlibc's
malloc aligns them); strings of wide characters (`std::wstring`,
`std::u16string`; the views of them are there); node handles
(`extract`); `std::stoll`; `partial_sort_copy`.

## Speed

Arrays of trivially copyable elements are copied, moved and compared as
blocks of bytes (`<__blocks>`: `copy`, `copy_n`, `move`, `copy_backward`,
`move_backward`, `equal`, `fill` of bytes, and everything `std::vector`
does with several elements), except in constant expressions, for volatile
elements and for a single one. `partial_sort` keeps a heap of the
smallest, `nth_element` partitions only the part that holds the place,
`stable_sort` merges with room for half of the elements (in place when
there is none, and in constant expressions), a tree's search goes down
without a branch, `std::hash` of a string takes eight bytes at a time, and
integers become text two digits at a time.

Seventy-one operations, mlx-cc with this library against g++ -O2 with
libstdc++: 1.26 times its time in the geometric mean (2.68 before these).
What is left above 1.3 is the compiler's code, `std::string`'s heap block,
and the owners' counts and the mutex, which libstdc++ and glibc change
without a lock while a process has one thread.

## Check

`tools/check_cpp.sh` builds the library and runs `compiler/cc/tests/cpp`
(`blocksandorders.cpp`: what is under Speed; `stdlib.cpp` uses it,
reading `stdlib.stdin`; `containers.cpp` and
`maps.cpp` its templates; `misc.cpp` the streams into strings and the
smart pointers; `interp.cpp` all of it together) against the
output of g++'s builds, on glibc and on mlxlibc.
