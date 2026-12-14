// An explicit static_cast from a base lvalue to a derived reference names
// the existing object. It must not make a target temporary: WebKit's
// MutableStyleProperties copy constructor uses the same downcast and
// recursively constructed another MutableStyleProperties until the stack ran out.
#include <stdio.h>
#include <type_traits>

struct Before { int padding = 4; };
struct Base {
    bool mutable_ = true;
    bool isMutable() const { return mutable_; }
};
struct Derived : Before, Base {
    int value = 42;
    Derived() = default;
    Derived(const Base& source) {
        auto target = static_cast<const Derived&>(source);
        value = target.value;
    }
};

template<class Target, class Source>
inline std::conditional_t<std::is_const_v<Source>, const Target, Target>*
dynamicDowncast(Source& source) {
    return source.isMutable()
        ? &static_cast<std::conditional_t<std::is_const_v<Source>, const Target, Target>&>(source)
        : nullptr;
}

int main() {
    Derived input;
    const Base& base = input;
    const Derived* direct = &static_cast<const Derived&>(base);
    const Derived* templated = dynamicDowncast<Derived>(base);
    Derived copy(base);
    printf("%d %d %d %d\n", direct == &input, templated == &input, copy.padding, copy.value);
    return 0;
}
