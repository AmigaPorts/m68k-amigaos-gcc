// A TCP echo client for bsdsocket.library, the API of every Amiga TCP/IP
// stack: AmiTCP, Miami, Roadshow and AmiNetXDuo. It sends a line to HOST
// PORT, and prints what comes back until the server closes.
//
// It calls the library directly, through <proto/bsdsocket.h>, and only what
// AmiTCP 3 already had, so it builds the same with libnix, newlib and clib2,
// and runs with any stack.

#include <stdio.h>
#include <string.h>
#include <proto/exec.h>
#include <proto/dos.h>
#include <proto/bsdsocket.h>

struct Library *SocketBase;

static const char template_[] = "HOST/A,PORT/A/N";

enum { ARG_HOST, ARG_PORT, ARG_COUNT };

// Prints what failed and the stack's error code; returns the shell's
// failure code.
static int fail(const char *what, LONG error)
{
    printf("echoclient: %s failed, error %ld\n", what, (long)error);
    return RETURN_FAIL;
}

// Closes s after a failure, keeping the error code of the call that failed:
// CloseSocket() may change Errno().
static int close_and_fail(LONG s, const char *what)
{
    const LONG error = Errno();

    CloseSocket(s);
    return fail(what, error);
}

// Sends all len bytes of buf: send() may send fewer than asked.
static bool send_all(LONG s, const char *buf, LONG len)
{
    while (len > 0) {
        const LONG n = send(s, (APTR)buf, len, 0);
        if (n <= 0) {
            return false;
        }
        buf += n;
        len -= n;
    }
    return true;
}

// Fills *sa with host's address and port. gethostbyname() takes a name, or a
// numeric address, which it answers without a name server.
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

static int echo(const struct sockaddr_in *sa)
{
    const LONG s = socket(AF_INET, SOCK_STREAM, 0);

    if (s < 0) {
        return fail("socket()", Errno());
    }
    if (connect(s, (struct sockaddr *)sa, sizeof *sa) < 0) {
        return close_and_fail(s, "connect()");
    }

    const char line[] = "Hello from echoclient!\n";
    if (!send_all(s, line, sizeof line - 1)) {
        return close_and_fail(s, "send()");
    }

    // Done sending: the server sees the end of the stream, and closes.
    if (shutdown(s, SHUT_WR) < 0) {
        return close_and_fail(s, "shutdown()");
    }

    char buf[256];
    LONG n;
    while ((n = recv(s, buf, sizeof buf, 0)) > 0) {
        fwrite(buf, 1, n, stdout);
    }
    if (n < 0) {
        return close_and_fail(s, "recv()");
    }

    CloseSocket(s);
    return RETURN_OK;
}

int main(void)
{
    LONG args[ARG_COUNT] = {};
    struct RDArgs *rda = ReadArgs((CONST_STRPTR)template_, args, nullptr);

    if (rda == nullptr) {
        PrintFault(IoErr(), (CONST_STRPTR)"echoclient");
        return RETURN_FAIL;
    }

    // The stack provides the library: without one, it doesn't open.
    SocketBase = OpenLibrary((CONST_STRPTR)"bsdsocket.library", 3);
    if (SocketBase == nullptr) {
        puts("echoclient: no TCP/IP stack");
        FreeArgs(rda);
        return RETURN_FAIL;
    }

    const char *host = (const char *)args[ARG_HOST];
    struct sockaddr_in sa;
    int rc;

    if (address(host, *(const LONG *)args[ARG_PORT], &sa)) {
        rc = echo(&sa);
    } else {
        printf("echoclient: unknown host %s\n", host);
        rc = RETURN_FAIL;
    }

    CloseLibrary(SocketBase);
    FreeArgs(rda);
    return rc;
}
