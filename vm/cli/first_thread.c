/* On macOS windows exist only on the first thread of a program. OTP keeps that one free and lends it to a library that asks, which is
 * how its `wx` works. So here, too, everything else runs on a second thread from the beginning. Other systems do not need this, and
 * their OTP does not have these functions. */
#ifdef __APPLE__
#include "../nif/library.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <unistd.h>

extern int main(int count, char **arguments, char **environment);

struct Start { int count; char **arguments, **environment; };
struct Order { void *(*run)(void *); void *argument; };
static int orders[2] = {-1, -1}, answers[2] = {-1, -1};
static atomic_int lent;

static void *everything(void *at)
{
    struct Start *s = at;
    /* For the report of a stack that is too small, which has to be written somewhere else. */
    stack_t other = {.ss_size = SIGSTKSZ, .ss_sp = malloc(SIGSTKSZ)};
    if (other.ss_sp) sigaltstack(&other, NULL);
    int code = main(s->count, s->arguments, s->environment);
    /* `exit` would take the library's data apart while its loop still runs on the first thread. In OTP that is a crash now and then. */
    if (lent) fflush(NULL), _exit(code);
    exit(code);
}

/* Runs before `main`, and is the last thing this thread does for the program itself. If it cannot start another thread all goes on as
 * usual, only that nobody can borrow this one. */
__attribute__((constructor)) static void keep_first_thread(int count, char **arguments, char **environment)
{
    static struct Start start;
    start = (struct Start){count, arguments, environment};
    if (pipe(orders)) return;
    if (pipe(answers)) goto one_pipe;
    for (int i = 0; i < 2; i++) fcntl(orders[i], F_SETFD, FD_CLOEXEC), fcntl(answers[i], F_SETFD, FD_CLOEXEC);
    struct rlimit most;
    size_t size = getrlimit(RLIMIT_STACK, &most) || most.rlim_cur == RLIM_INFINITY || most.rlim_cur < 8 << 20 ? 8 << 20 : (size_t)most.rlim_cur;
    pthread_attr_t how;
    pthread_attr_init(&how);
    pthread_attr_setstacksize(&how, size);
    pthread_t second;
    int code = pthread_create(&second, &how, everything, &start);
    pthread_attr_destroy(&how);
    if (code) goto both_pipes;
    for (;;) {
        struct Order o;
        ssize_t n = read(orders[0], &o, sizeof o);
        if (n < 0 && errno == EINTR) continue;
        /* Nobody closes the other end before the program is over. */
        if (n != (ssize_t)sizeof o) for (;;) pause();
        lent = 1;
        void *answer = o.run(o.argument);
        lent = 0;
        while (write(answers[1], &answer, sizeof answer) < 0 && errno == EINTR) {}
    }
both_pipes:
    close(answers[0]), close(answers[1]);
one_pipe:
    close(orders[0]), close(orders[1]);
    orders[1] = answers[0] = -1;
}

EXPORT int erl_drv_steal_main_thread(char *name, ErlNifTid *to, void *(*run)(void *), void *argument, ErlNifThreadOpts *options)
{
    (void)name, (void)options;
    struct Order o = {run, argument};
    *to = NULL;
    return write(orders[1], &o, sizeof o) == (ssize_t)sizeof o ? 0 : errno;
}
EXPORT int erl_drv_stolen_main_thread_join(ErlNifTid thread, void **to)
{
    (void)thread;
    void *answer;
    struct pollfd p = {.fd = answers[0], .events = POLLIN};
    /* It may need the engine before it is through. */
    while (on_seat() && poll(&p, 1, 1) == 0) serve_strangers();
    while (read(answers[0], &answer, sizeof answer) < 0) if (errno != EINTR) return errno;
    if (to) *to = answer;
    return 0;
}
#else
/* An empty file is no C. */
extern int nothing_to_do_here;
#endif
