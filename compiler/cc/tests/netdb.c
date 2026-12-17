// inet_ntop, getaddrinfo, freeaddrinfo, gai_strerror and getnameinfo
// (mlxlibc: compiler/libc/netdb.mlx) on addresses, not names: what the
// lookup of a name finds depends on the machine. mlx-cc has no netdb.h
// yet, so its declarations are here (glibc's layout of struct addrinfo).
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

struct addrinfo { int ai_flags, ai_family, ai_socktype, ai_protocol; unsigned ai_addrlen; struct sockaddr *ai_addr; char *ai_canonname; struct addrinfo *ai_next; };
int getaddrinfo(const char *, const char *, const struct addrinfo *, struct addrinfo **);
void freeaddrinfo(struct addrinfo *);
const char *gai_strerror(int);
int getnameinfo(const struct sockaddr *, unsigned, char *, unsigned, char *, unsigned, int);

static void show(const char *node, const char *service, int family, int socktype, int flags) {
    struct addrinfo hints; memset(&hints, 0, sizeof hints);
    hints.ai_family = family; hints.ai_socktype = socktype; hints.ai_flags = flags;
    struct addrinfo *list = 0;
    int code = getaddrinfo(node, service, &hints, &list);
    printf("%s %s %d %d %d: %d", node ? node : "(null)", service ? service : "(null)", family, socktype, flags, code);
    if (code) { printf(" %s\n", gai_strerror(code)); return; }
    for (struct addrinfo *a = list; a; a = a->ai_next) {
        char host[64], serv[16];
        int r = getnameinfo(a->ai_addr, a->ai_addrlen, host, sizeof host, serv, sizeof serv, 1 | 2);
        printf(" [%d %d %d %u %s %s %d %s]", a->ai_family, a->ai_socktype, a->ai_protocol, a->ai_addrlen, r ? "?" : host, r ? "?" : serv, r, a->ai_canonname ? a->ai_canonname : "-");
    }
    printf("\n");
    freeaddrinfo(list);
}

int main(void) {
    const char *six[] = { "::", "::1", "1::", "2001:db8::1", "2001:db8:0:0:1:0:0:1", "2001:0:0:1:0:0:0:1", "::ffff:1.2.3.4", "::1.2.3.4", "fe80::1:2:3:4", "1:2:3:4:5:6:7:8", "0:0:1::", "1:0:2:0:3:0:4:0" };
    for (unsigned i = 0; i < sizeof six / sizeof *six; i++) {
        unsigned char b[16]; char t[64];
        inet_pton(AF_INET6, six[i], b);
        printf("%s -> %s\n", six[i], inet_ntop(AF_INET6, b, t, sizeof t));
    }
    unsigned char four[4] = { 192, 168, 0, 255 }; char t[16];
    printf("%s\n", inet_ntop(AF_INET, four, t, sizeof t));
    printf("%p\n", (void *)inet_ntop(AF_INET, four, t, 8));
    show("127.0.0.1", "80", AF_UNSPEC, SOCK_STREAM, 0);
    show("::1", "443", AF_INET6, 0, 4);
    show("localhost", "8080", AF_INET, SOCK_STREAM, 0);
    show(0, "5000", AF_INET, SOCK_STREAM, 1);
    show(0, "5000", AF_INET, SOCK_DGRAM, 0);
    show("10.1.2.3", "http", AF_INET, SOCK_STREAM, 0);
    show("10.1.2.3", "nosuchservice", AF_INET, SOCK_STREAM, 0);
    show("not-an-address", "1", AF_INET, SOCK_STREAM, 4);
    show("1.2.3.4", "1", AF_INET6, SOCK_STREAM, 0);
    show("1.2.3.4", "99", 77, 0, 0);
    show(0, 0, AF_INET, 0, 0);
    printf("%s|%s\n", gai_strerror(-2), gai_strerror(-3));
    return 0;
}
