// A statement `*call();` where the call's body is inlined: the read
// through a volatile pointer is an access and needs the pointer
// (JavaScriptCore's llint_trace reads the return address' first byte so).
// A statement that is the call alone, or a call that gives a reference,
// needs no result.
extern "C" int printf(const char *, ...);

template <class To, class From> constexpr To cast(const From &from) { return __builtin_bit_cast(To, from); }

struct Frame {
    char *place;
    void *get() const { return place; }
    int count = 0;
    Frame &step() {
        count += 1;
        return *this;
    }
    volatile char *made() {
        count += 10;
        return place;
    }
    int *plain(int *p) {
        count += 100;
        return p;
    }
};

void through(Frame *frame) { *cast<volatile char *>(frame->get()); }
void member(Frame *frame) { *frame->made(); }
void comma(Frame *frame) { (void)(frame->step(), *frame->made()); }
void ordinary(Frame *frame, int *p) { *frame->plain(p); }
void reference(Frame *frame) { frame->step(); }

int main() {
    char letter = 'x';
    int number = 5;
    Frame frame{&letter};
    through(&frame);
    member(&frame);
    comma(&frame);
    ordinary(&frame, &number);
    reference(&frame);
    printf("%d %c %d\n", frame.count, letter, number);
    return 0;
}
