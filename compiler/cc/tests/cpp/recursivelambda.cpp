// A lambda that calls itself through a wrapper given to it (WTF's
// RecursableLambda, `[&](auto self, Node *n) -> bool`): the wrapper's
// decltype(auto) operator() has the lambda's own result type, which the
// lambda states, so its type is known before the lambda's body is read,
// also where that body calls the same instance of the operator() again
// (JavaScriptCore's DFGArgumentsEliminationPhase: `if (!self(spread))` was
// compiled as a call without a value, a condition always false).
#include <cstdio>
#include <functional>
#include <memory>
#include <string>
#include <type_traits>
#include <utility>

template<typename Functor>
class RecursableLambda {
public:
    explicit RecursableLambda(Functor&& functor)
        : m_functor(std::forward<Functor>(functor))
    {
    }

    template<typename... Args>
    decltype(auto) operator()(Args&&... args) const
    {
        return m_functor(std::ref(*this), std::forward<Args>(args)...);
    }

private:
    Functor m_functor;
};

template<typename Functor>
decltype(auto) recursableLambda(Functor&& f)
{
    return RecursableLambda<std::decay_t<Functor>>(std::forward<Functor>(f));
}

struct Node {
    int kind;
    Node* first;
    Node* second;
    std::string name;
};

struct Phase {
    Node* m_root;
    int visits = 0;

    template<typename Mode>
    int transform(Mode mode)
    {
        auto each = [&](Node* candidate) {
            // Called first with an lvalue, and with lvalues from inside:
            // one instance of operator()<Node *&>.
            auto good = recursableLambda([&](auto self, Node* candidate) -> bool {
                ++visits;
                if (candidate->kind == 1)
                    return true;
                if (candidate->kind == 2) {
                    for (unsigned i = 0; i < 2; ++i) {
                        Node* child = i ? candidate->second : candidate->first;
                        if (!self(child))
                            return false;
                    }
                    return true;
                }
                return false;
            });
            int result = 0;
            if (good(candidate)) {
                auto count = recursableLambda([&](auto self, Node* candidate) -> unsigned {
                    if (!candidate)
                        return 0;
                    Node* left = candidate->first;
                    Node* right = candidate->second;
                    return 1 + self(left) + self(right);
                });
                auto show = recursableLambda([&](auto self, Node* candidate) -> void {
                    if (!candidate)
                        return;
                    std::printf("%s", candidate->name.c_str());
                    Node* left = candidate->first;
                    self(left);
                    self(candidate->second);
                });
                result = count(candidate);
                show(candidate);
            }
            auto find = recursableLambda([&](auto self, Node* candidate) -> Node* {
                if (!candidate || candidate->kind == 3)
                    return candidate;
                Node* left = candidate->first;
                if (Node* found = self(left))
                    return found;
                Node* right = candidate->second;
                return self(right);
            });
            auto names = recursableLambda([&](auto self, Node* candidate) -> std::string {
                if (!candidate)
                    return "";
                Node* left = candidate->first;
                Node* right = candidate->second;
                return candidate->name + "(" + self(left) + self(right) + ")";
            });
            auto scale = recursableLambda([&](auto self, Node* candidate) -> double {
                if (!candidate)
                    return 0.25;
                Node* left = candidate->first;
                return self(left) * 2 + mode;
            });
            Node* found = find(candidate);
            std::printf(" %s %s %g\n", found ? found->name.c_str() : "-", names(candidate).c_str(), scale(candidate));
            return result;
        };
        return each(m_root);
    }
};

int main()
{
    Node bad { 3, nullptr, nullptr, "x" };
    Node leaf { 1, nullptr, nullptr, "l" };
    Node good { 2, &leaf, &leaf, "g" };
    Node mixed { 2, &leaf, &bad, "m" };
    Node deep { 2, &good, &mixed, "d" };
    Node whole { 2, &good, &good, "w" };
    for (Node* root : { &good, &mixed, &deep, &whole }) {
        Phase phase { root };
        int count = phase.transform(1);
        std::printf("%d after %d\n", count, phase.visits);
    }
    return 0;
}
