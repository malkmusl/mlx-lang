// The objects a jump leaves are destroyed, each once and innermost first:
// `continue` inside a switch inside a loop leaves the loop body's objects
// too, a goto out of a block the block's, a goto back past a declaration
// the declared object (made anew the next time around).
#include <stdio.h>

static int made, live;
struct Trace {
    int id;
    Trace(int i) : id(i) { made++; live++; }
    Trace(const Trace &o) : id(o.id) { made++; live++; }
    ~Trace() { live--; printf("~%d ", id); }
};

static void continues() {
    for (int i = 0; i < 4; i++) {
        Trace outer(i * 10);
        switch (i) {
        case 1: {
            Trace inner(i * 10 + 1);
            continue;
        }
        case 2:
            continue;
        case 3:
            break;
        default:
            break;
        }
        printf("end %d ", i);
    }
    printf("| live %d\n", live);
    int n = 0;
    while (n < 3) {
        Trace t(100 + n);
        n++;
        switch (n) {
        case 2:
            switch (n) {
            default:
                if (Trace c = Trace(200); c.id) continue;
            }
        }
        printf("tail %d ", n);
    }
    printf("| live %d\n", live);
    int items[] = { 1, 2, 3 };
    for (int item : items) {
        Trace t(300 + item);
        do {
            Trace u(310 + item);
            switch (item) {
            case 2: continue;
            case 3: break;
            }
            printf("after %d ", item);
        } while (0);
        switch (item) {
        case 1: continue;
        }
        printf("tail %d ", item);
    }
    printf("| live %d\n", live);
}

static void forward(int c) {
    Trace first(1);
    {
        Trace second(2);
        for (int i = 0; i < 3; i++) {
            Trace third(3);
            {
                Trace fourth(4);
                if (i == c) goto out;
            }
            printf("round %d ", i);
        }
        if (c == 5) goto end;
    }
out:
    printf("out ");
end:
    printf("end ");
}

static void backward(int n) {
again:
    Trace t(n);
    if (--n > 0) goto again;
    printf("done ");
}

static int retry(int n) {
    Trace whole(50);
    {
    retry:
        Trace part(60 + n);
        if (n-- > 0) {
            Trace extra(70 + n);
            goto retry;
        }
        if (n < -1) goto finished;
        n = -5;
    }
    {
        Trace other(80);
        goto finished;
    }
finished:
    return n;
}

static int within(int n) {
    // (A goto among objects made before both: none destroyed.)
    Trace t(90);
    int sum = 0;
loop:
    sum += n;
    if (--n > 0) goto loop;
    return sum;
}

int main() {
    continues();
    forward(0);
    printf("| live %d\n", live);
    forward(1);
    printf("| live %d\n", live);
    forward(5);
    printf("| live %d\n", live);
    backward(3);
    printf("| live %d\n", live);
    int r = retry(2);
    printf("| %d live %d\n", r, live);
    r = within(4);
    printf("| %d live %d\n", r, live);
    printf("made %d\n", made);
    return live;
}
