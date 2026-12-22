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

static void showWith(const char *node, const char *service, int family, int socktype, int protocol, int flags) {
    struct addrinfo hints; memset(&hints, 0, sizeof hints);
    hints.ai_family = family; hints.ai_socktype = socktype; hints.ai_protocol = protocol; hints.ai_flags = flags;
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

static void show(const char *node, const char *service, int family, int socktype, int flags) {
    showWith(node, service, family, socktype, 0, flags);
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
    // Flags: an unknown one; AI_V4MAPPED (8) for AF_INET6; AI_CANONNAME
    // (2) of an address; the wildcard and loopback of AF_INET6 asked for.
    show("1.2.3.4", "1", AF_INET, SOCK_STREAM, 0x8000);
    show("1.2.3.4", "1", AF_INET6, SOCK_STREAM, 8);
    show("1.2.3.4", "1", AF_INET6, SOCK_STREAM, 8 | 0x10);
    show("::2", "1", AF_INET6, SOCK_STREAM, 8 | 0x10);
    show("1.2.3.4", "1", AF_INET, SOCK_STREAM, 2 | 4);
    show(0, "5000", AF_INET6, SOCK_STREAM, 1);
    show(0, "5000", AF_INET6, SOCK_DGRAM, 0);
    // A protocol hinted without a socket type: the type that goes with
    // it alone (a raw socket for any other); a type and a protocol that
    // do not go together; a service for a raw socket.
    showWith("10.0.0.1", "7", AF_INET, 0, IPPROTO_TCP, 0);
    showWith("10.0.0.1", "7", AF_INET, 0, IPPROTO_UDP, 0);
    showWith("10.0.0.1", 0, AF_INET, 0, IPPROTO_ICMP, 0);
    showWith("10.0.0.1", "7", AF_INET, SOCK_STREAM, IPPROTO_UDP, 0);
    showWith("10.0.0.1", "7", AF_INET, SOCK_RAW, 0, 0);
    // getnameinfo: a link-local address's scope (an interface numbered
    // 77, which there is not: its number), a name required and neither a
    // host nor a service asked for, an unknown flag.
    struct sockaddr_in6 scoped; memset(&scoped, 0, sizeof scoped);
    scoped.sin6_family = AF_INET6; scoped.sin6_port = htons(9);
    inet_pton(AF_INET6, "fe80::1", &scoped.sin6_addr);
    scoped.sin6_scope_id = 77;
    char host[64], serv[16];
    int r = getnameinfo((struct sockaddr *)&scoped, sizeof scoped, host, sizeof host, serv, sizeof serv, 1 | 2);
    printf("%d %s %s\n", r, r ? "?" : host, r ? "?" : serv);
    printf("%d %d\n", getnameinfo((struct sockaddr *)&scoped, sizeof scoped, 0, 0, 0, 0, 8),
           getnameinfo((struct sockaddr *)&scoped, sizeof scoped, host, sizeof host, 0, 0, 0x4000));
    printf("%s|%s\n", gai_strerror(-2), gai_strerror(-3));
    return 0;
}
