// The translator's test of: see tools/check_lattice_emit.sh (ends).
namespace ends {
static unsigned trail = 0;
static void note(unsigned digit) { trail = trail * 7 + digit; }

struct Part
{
    unsigned digit;
    ~Part() { note(digit); }
};

// A destructor that returns early: at its top, out of a loop, out of a
// loop in a loop, out of a switch in a loop, out of a do loop. The members
// are destroyed after each.
struct Whole
{
    unsigned way;
    Part first;
    Part second;
    Whole(unsigned way) : way(way), first{1}, second{2} {}
    ~Whole()
    {
        if (way == 0) return;
        for (unsigned i = 0; i < 4; ++i)
        {
            if (way == 1 && i == 2) return;
            note(3);
            unsigned j = 0;
            while (j < 3)
            {
                if (way == 2 && i + j == 3) return;
                note(4);
                ++j;
            }
        }
        for (unsigned i = 0; i < 3; ++i)
        {
            switch (i + way)
            {
                case 3:
                    note(5);
                    break;
                case 5:
                    return;
                default:
                    note(6);
            }
        }
        do
        {
            if (way == 4) return;
            note(3);
            ++way;
        } while (way < 7);
        note(0);
    }
};

// Out of a statement expression: in an expression, a call's argument, a
// loop's condition. What it has made by then is destroyed first.
struct Asked
{
    unsigned way;
    Part part{4};
    Asked(unsigned way) : way(way) {}
    ~Asked()
    {
        unsigned got = way + ({ Part in{3}; if (way == 1) return; in.digit; });
        note(got % 7);
        note(({ if (way == 2) return; way % 7; }));
        while (({ Part held{6}; if (way == 3) return; way > 4; }))
        {
            note(({ if (way == 5) break; 1u; }));
            --way;
        }
        note(2);
    }
};

struct Derived : Whole
{
    Part third{5};
    Derived(unsigned way) : Whole(way) {}
    ~Derived()
    {
        for (;;)
        {
            for (;;)
            {
                if (way > 1) return;
                break;
            }
            if (way < 2) break;
        }
        note(6);
    }
};

// `continue` in a do loop goes to its condition, from a loop in it too.
static unsigned skipped(unsigned n)
{
    unsigned sum = 0;
    do
    {
        if (n & 1) continue;
        for (unsigned i = 0; i < n; ++i)
        {
            sum = sum * 3 + i;
            if (i == 2) goto next;
        }
        sum += 100;
    next:
        continue;
    } while (--n);
    return sum;
}

// One for each thread.
static thread_local unsigned kept = 5;
static unsigned count()
{
    static thread_local unsigned calls;
    return kept++ * 10 + ++calls;
}

unsigned run()
{
    unsigned total = skipped(9);
    total = total * 31 + count();
    total = total * 31 + count();
    for (unsigned way = 0; way < 8; ++way)
    {
        trail = way;
        {
            Whole whole(way);
        }
        total = total * 31 + trail;
        {
            Asked asked(way);
        }
        total = total * 31 + trail;
        {
            Derived derived(way);
        }
        total = total * 31 + trail;
    }
    return total;
}
}
