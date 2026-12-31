// A function's `auto` result is known from its first return on, `return;`
// too: a lambda given to itself may call itself further down, there or in
// a lambda of its body (WebCore's PlatformMediaEngineConfigurationFactory::
// createDecodingConfiguration, which asks one factory after the other).
#include <cstdio>
#include <functional>
#include <type_traits>
#include <vector>

struct Info { bool ok; int level; };
using Callback = std::function<void(Info&&)>;
struct Factory { std::function<void(int, Callback&&)> create; };
std::vector<Factory> all;

void run(int start, Callback&& callback)
{
    auto step = [](auto step, Factory* next, int left, int config, Callback&& callback) mutable {
        if (!left) {
            callback({ false, config });
            return;
        }
        next->create(config, [step, next, left, config, callback = std::move(callback)](Info&& info) mutable {
            if (info.ok) {
                callback(std::move(info));
                return;
            }
            step(step, next + 1, left - 1, info.level + 1, std::move(callback));
        });
    };
    static_assert(std::is_void_v<decltype(step(step, all.data(), 0, 0, std::move(callback)))>);
    step(step, all.data(), (int)all.size(), start, std::move(callback));
}

struct Node { int value; Node* left; Node* right; };

auto count(Node* n)
{
    if (!n)
        return 0;
    return 1 + count(n->left) + count(n->right);
}

decltype(auto) down(int n)
{
    if (n <= 0) {
        std::printf("down\n");
        return;
    }
    down(n - 1);
}

template<typename T> auto total(T n)
{
    if (n == 0)
        return T { };
    auto rest = [&] { return total(n - 1); };
    return n + rest();
}

int main()
{
    for (int i = 0; i < 4; i++)
        all.push_back({ [i](int config, Callback&& callback) { std::printf("factory %d config %d\n", i, config); callback({ i == 2, config * 10 }); } });
    run(1, [](Info&& info) { std::printf("%d %d\n", info.ok, info.level); });
    all.resize(2);
    run(7, [](Info&& info) { std::printf("%d %d\n", info.ok, info.level); });

    Node a { 1, nullptr, nullptr }, b { 2, &a, nullptr }, c { 3, &b, &a };
    std::printf("%d\n", count(&c));
    auto sum = [](auto& self, Node* n) {
        if (!n)
            return 0l;
        long l = self(self, n->left);
        if (self(self, n->right) > 100)
            return -1l;
        return l + self(self, n->right) + n->value;
    };
    std::printf("%ld %d\n", sum(sum, &c), (int)sizeof(sum(sum, &c)));
    down(3);
    std::printf("%ld\n", total(4l));
}
