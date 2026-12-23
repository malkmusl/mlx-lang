// A chain of comparisons of a member through a reference member that a base
// class holds (`m_graph.m_form == A || m_graph.m_form == B`, as in
// JavaScriptCore's compiler phases): the base on the way to the reference
// has no type of its own, and the compiler ended there by a fault.
extern "C" int printf(const char*, ...);
enum GraphForm { LoadStore, ThreadedCPS, SSA, Other };
struct Scannable { virtual ~Scannable() { } int seen = 3; };
struct Graph : virtual Scannable { GraphForm m_form = LoadStore; int n = 1; };
class Phase { public: Phase(Graph& graph) : m_graph(graph) { } protected: Graph& m_graph; int prefix = 0; };
class Folding : public Phase { public: Folding(Graph& graph) : Phase(graph) { }
    int one() { int changed = 0; if (m_graph.m_form == SSA || m_graph.m_form == ThreadedCPS) changed += 1; if (m_graph.m_form != SSA && m_graph.m_form != ThreadedCPS && m_graph.m_form != LoadStore) changed += 10; return changed; }
    int two() { auto f = [&] { return m_graph.m_form == SSA || m_graph.m_form == ThreadedCPS; }; if (f()) return 100; return 0; }
    int three() { int r = 0; auto f = [this, &r] { if (m_graph.m_form == SSA || m_graph.m_form == ThreadedCPS) r = 1000; }; f(); return r; }
    template<typename T> int four(T t) { if (m_graph.m_form == SSA || m_graph.m_form == ThreadedCPS) return 10000 + t; return 0; }
    int five() { switch (m_graph.n) { case 1: { if (m_graph.m_form == SSA || m_graph.m_form == ThreadedCPS) return 100000; } } return 0; }
};
int main() {
    for (int f = 0; f < 4; f++) { Graph g; g.m_form = (GraphForm)f; Folding p(g); printf("%d\n", p.one() + p.two() + p.three() + p.four(1) + p.five()); }
    return 0;
}
