// A TCP echo server for bsdsocket.library: it sends back whatever its
// clients send, to any number of them at once, until Ctrl-C. PORT 0 takes a
// free port, and the server prints which.
//
// One task serves every client with WaitSelect(), bsdsocket.library's
// select(): it waits for the sockets and for Exec signals at once, here
// Ctrl-C, so the server stops at once even while no client is talking.
//
// Like echoclient, it calls the library directly and only what AmiTCP 3
// already had.

#include <stdio.h>
#include <string.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/bsdsocket.h>

struct Library *SocketBase;

static const char template_[] = "HOST/A,PORT/A/N";

enum { ARG_HOST, ARG_PORT, ARG_COUNT };

// At most this many clients at once; more are refused.
enum { MAX_CLIENTS = 16 };

static int fail(const char *what)
{
    printf("echoserver: %s failed, error %ld\n", what, (long)Errno());
    return RETURN_FAIL;
}

static bool address(const char *host, long port, struct sockaddr_in *sa)
{
    const struct hostent *he = gethostbyname((STRPTR)host);

    if (he == nullptr) {
        return false;
    }
    memset(sa, 0, sizeof *sa);
    sa->sin_len = sizeof *sa;
    sa->sin_family = AF_INET;
    sa->sin_port = htons(port);
    memcpy(&sa->sin_addr, he->h_addr_list[0], sizeof sa->sin_addr);
    return true;
}

static LONG listener(const struct sockaddr_in *sa)
{
    const LONG s = socket(AF_INET, SOCK_STREAM, 0);

    if (s < 0) {
        return -1;
    }

    const LONG on = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, (APTR)&on, sizeof on);
    if (bind(s, (struct sockaddr *)sa, sizeof *sa) < 0 || listen(s, 5) < 0) {
        CloseSocket(s);
        return -1;
    }

    // With port 0 the stack picks one: tell the clients which.
    struct sockaddr_in local;
    socklen_t len = sizeof local;
    getsockname(s, (struct sockaddr *)&local, &len);
    printf("listening on %s port %u\n", Inet_NtoA(local.sin_addr.s_addr), ntohs(local.sin_port));
    fflush(stdout);
    return s;
}

static int serve(LONG ls)
{
    LONG clients[MAX_CLIENTS];
    int count = 0;
    int served = 0;
    int rc = RETURN_OK;

    for (;;) {
        fd_set readable;
        LONG nfds = ls + 1;

        FD_ZERO(&readable);
        FD_SET(ls, &readable);
        for (int i = 0; i < count; i++) {
            FD_SET(clients[i], &readable);
            if (clients[i] >= nfds) {
                nfds = clients[i] + 1;
            }
        }

        // In: the signals to wait for as well. Out: those that came.
        ULONG signals = SIGBREAKF_CTRL_C;
        if (WaitSelect(nfds, &readable, nullptr, nullptr, nullptr, &signals) < 0) {
            rc = fail("WaitSelect()");
            break;
        }
        if (signals & SIGBREAKF_CTRL_C) {
            break;
        }

        if (FD_ISSET(ls, &readable)) {
            const LONG c = accept(ls, nullptr, nullptr);
            if (c >= 0 && count < MAX_CLIENTS) {
                clients[count++] = c;
                served++;
            } else if (c >= 0) {
                CloseSocket(c);
            }
        }

        // Echo what each readable client sent; close those that are done.
        for (int i = 0; i < count; i++) {
            if (!FD_ISSET(clients[i], &readable)) {
                continue;
            }
            char buf[256];
            const LONG n = recv(clients[i], buf, sizeof buf, 0);
            if (n > 0) {
                send(clients[i], buf, n, 0);
            } else {
                CloseSocket(clients[i]);
                clients[i--] = clients[--count];
            }
        }
    }

    for (int i = 0; i < count; i++) {
        CloseSocket(clients[i]);
    }
    printf("echoserver: served %d clients\n", served);
    return rc;
}

int main(void)
{
    LONG args[ARG_COUNT] = {};
    struct RDArgs *rda = ReadArgs((CONST_STRPTR)template_, args, nullptr);

    if (rda == nullptr) {
        PrintFault(IoErr(), (CONST_STRPTR)"echoserver");
        return RETURN_FAIL;
    }

    SocketBase = OpenLibrary((CONST_STRPTR)"bsdsocket.library", 3);
    if (SocketBase == nullptr) {
        puts("echoserver: no TCP/IP stack");
        FreeArgs(rda);
        return RETURN_FAIL;
    }

    const char *host = (const char *)args[ARG_HOST];
    struct sockaddr_in sa;
    int rc;

    if (!address(host, *(const LONG *)args[ARG_PORT], &sa)) {
        printf("echoserver: unknown host %s\n", host);
        rc = RETURN_FAIL;
    } else {
        const LONG ls = listener(&sa);
        if (ls < 0) {
            rc = fail("bind() or listen()");
        } else {
            rc = serve(ls);
            CloseSocket(ls);
        }
    }

    CloseLibrary(SocketBase);
    FreeArgs(rda);
    return rc;
}
