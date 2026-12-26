/* The drivers `tcp_inet` and `udp_inet`: the sockets of `gen_tcp`, `gen_udp` and `inet`. The BEAM has them built in, so OTP's libraries
 * expect them to be there. They are drivers like any other, and need nothing of the runtime system but `erl_driver` and, for packets of
 * HTTP and the like, what `erlang:decode_packet/3` does.
 *
 * The numbers are those of lib/kernel/src/inet_int.hrl. What each command means is in the half that OTP has in Erlang, prim_inet.erl,
 * and in its documentation. What neither of them says was tried on OTP: compat/otp/sockets.erl does the same with both. */
#ifdef __APPLE__
#define __APPLE_USE_RFC_3542
#endif
#include "driver.h"
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <limits.h>
#include <net/if.h>
#ifdef __APPLE__
#include <net/if_dl.h>
#else
#include <netpacket/packet.h>
#endif
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#ifdef __linux__
#include <sys/sendfile.h>
#endif
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <unistd.h>

char *erl_errno_id(int code);
int driver_exit(ErlDrvPort p, int code);
int driver_failure_posix(ErlDrvPort p, int code);
int driver_set_timer(ErlDrvPort p, unsigned long ms);
int driver_cancel_timer(ErlDrvPort p);
ErlDrvTermData driver_mk_port(ErlDrvPort p);
ErlDrvTermData driver_connected(ErlDrvPort p);
ErlDrvTermData driver_caller(ErlDrvPort p);
ErlDrvPort driver_create_port(ErlDrvPort creator, ErlDrvTermData pid, char *name, ErlDrvData data);
int driver_monitor_process(ErlDrvPort p, ErlDrvTermData pid, ErlDrvMonitor *to);
int driver_demonitor_process(ErlDrvPort p, const ErlDrvMonitor *m);
int driver_compare_monitors(const ErlDrvMonitor *a, const ErlDrvMonitor *b);
int driver_enq(ErlDrvPort p, char *from, size_t size);
void erl_drv_busy_msgq_limits(ErlDrvPort p, size_t *low, size_t *high);
size_t driver_vec_to_buf(ErlIOVec *v, char *to, size_t room);
int enif_get_tuple(ErlNifEnv *env, ERL_NIF_TERM t, int *size, const ERL_NIF_TERM **parts);

/* ---- numbers */

#define FIRST_COMMAND 0x03f1a300u
enum {
    DO_OPEN = 1, DO_CLOSE, DO_CONNECT, GET_PEER, GET_NAME, DO_BIND, SET_OPTIONS, GET_OPTIONS, GET_STATISTICS = 11, GET_HOST, DO_ADOPT, GET_FILE, GET_KIND,
    GET_STATUS, SERVICE_NAMED, SERVICE_AT, SET_NAME, SET_PEER, LIST_INTERFACES, GET_INTERFACE, SET_INTERFACE, DO_SUBSCRIBE, ALL_INTERFACES, DO_ACCEPT,
    DO_LISTEN, IGNORE_FILE, GET_NAMES, GET_PEERS, DO_RECEIVE = 42, PUT_BACK, SHUT_DOWN, SEND_FILE, RECEIVE_PACKET = 60
};
enum { SAYS_ERROR, SAYS_OK };
/* Families of addresses. */
enum { UNSPECIFIED, INET, INET6, ANY, LOOPBACK, LOCAL, UNKNOWN_FAMILY };
enum { STREAM = 1, DATAGRAM, SEQUENCED };
enum { PASSIVE, ACTIVE, ONCE, COUNTED };
enum { AS_LIST, AS_BINARY };
enum { AS_PORT, AS_TERM };
enum { PLAIN, SIZE1, SIZE2, SIZE4, ASN1, RECORD, CDR, FCGI, LINE, TPKT, HTTP, HTTP_HEADERS, TLS, HTTP_BINARY, HTTP_HEADERS_BINARY };
/* What a socket is, as `inet:getstatus/1` shows it, but for one: that it is bound OTP never says. */
enum { IS_OPEN = 1, IS_BOUND = 2, IS_CONNECTED = 4, LISTENS = 8, CONNECTS = 0x10, ACCEPTS = 0x20, BUSY = 0x80 };
/* Errors that no operating system has. */
enum { NO_SOCKET = -1, HAS_CLOSED = -3, TOO_LATE = -4, NO_MORE_PORTS = -5 };
/* A packet that somebody asks for may have 64 MB. */
#define LARGEST 0x4000000

static const char *error_name(int code)
{
    switch (code) {
    case NO_SOCKET: return "exbadport";
    case HAS_CLOSED: return "closed";
    case TOO_LATE: return "timeout";
    case NO_MORE_PORTS: return "system_limit";
    default: return erl_errno_id(code);
    }
}

/* ---- sockets */

/* Somebody waits for something that will be told with a message. */
struct Request {
    struct Request *next;
    unsigned id;
    ErlDrvTermData from;
    ErlDrvMonitor seen;
    bool watched;
    int64_t due;
    size_t size;
};
struct Listener { struct Listener *next; ErlDrvTermData pid; };
/* A term that a sender gave us to give back, in the external format. */
struct Token { size_t size; char *at; };

struct Socket {
    ErlDrvPort port;
    ErlDrvTermData name;
    bool datagrams;
    int fd, family, type, protocol;
    unsigned state;
    /* What we wait for. */
    int selected;
    /* Somebody else closes the file. */
    bool foreign;
    /* The connection is over, and those have not been told yet who send or who receive: each hears it once. */
    bool over, tells_sender, tells_receiver, told_owner, knows;
    int why; /* what those hear who ask for the first time after sending has failed */
    unsigned ids;

    int active, left, mode, deliver, cut, header;
    size_t packet_size, buffer, came; /* so many bytes came at once, the last time */
    /* Somebody has said how large the buffer is, so that it does not grow with that of the operating system. */
    bool buffer_said;
    bool exits, tells_reset, delays, reads_ahead, times_out_for_good, debugs;
    int delimiter, read_packets;
    size_t low, high;
    int64_t send_timeout;
    /* The first line of a message has been read. */
    bool in_headers;
    bool wants_tos, wants_class, wants_ttl;

    struct Request *first, **last;
    struct Listener *listeners;
    /* What has been read and not delivered. `needs` is the size of the next packet, or 0. */
    char *in;
    size_t room, from, to, needs;

    /* Who gets an answer once there is room again, and until when. */
    ErlDrvTermData sender;
    struct Token token;
    int64_t send_due;
    /* What is to be closed once everything is written, as for `shutdown`, and whether that is done. From then on nobody can send. */
    int shuts;
    bool has_shut;
    /* A file that is sent, where from and up to where, what has been sent, and for whom. */
    int file;
    int64_t file_at, file_end, file_sent;
    size_t before_file; // how much of the queue goes before the file
    ErlDrvTermData file_for;

    struct sockaddr_storage said_name, said_peer;
    socklen_t said_name_size, said_peer_size;

    uint64_t received, sent;
    uint32_t received_count, received_most, sent_count, sent_most;
    double received_average, received_deviation, sent_average;
};

enum {
    A_OK, A_ERROR, A_TCP, A_UDP, A_TCP_CLOSED, A_TCP_ERROR, A_UDP_ERROR, A_TCP_PASSIVE, A_UDP_PASSIVE, A_HTTP, A_ASYNC, A_REPLY, A_EMPTY, A_DATA, A_LOCAL,
    A_TOS, A_TCLASS, A_TTL, A_SENDFILE, A_UNSPEC, A_HTTP_ERROR, ATOMS
};
static ERL_NIF_TERM atoms[ATOMS];
static void name_atoms(void)
{
    static const char *const names[ATOMS] = {
        "ok", "error", "tcp", "udp", "tcp_closed", "tcp_error", "udp_error", "tcp_passive", "udp_passive", "http", "inet_async", "inet_reply", "empty_out_q", "data",
        "local", "tos", "tclass", "ttl", "sendfile", "unspec", "http_error"};
    if (!atoms[0]) for (int i = 0; i < ATOMS; i++) atoms[i] = enif_make_atom(NULL, names[i]);
}

/* ---- messages */

static ERL_NIF_TERM tuple(struct enif_environment_t *env, int n, ...)
{
    ERL_NIF_TERM all[8];
    va_list args;
    va_start(args, n);
    for (int i = 0; i < n; i++) all[i] = va_arg(args, ERL_NIF_TERM);
    va_end(args);
    return enif_make_tuple_from_array(env, all, (unsigned)n);
}
static ERL_NIF_TERM number(struct enif_environment_t *env, int64_t n) { return enif_make_int64(env, n); }
/* Uses the environment up. A port that is closing says no more than whether what was sent has arrived. */
static void tell(struct Socket *s, ErlDrvTermData to, struct enif_environment_t *env, ERL_NIF_TERM what)
{
    struct Door *d = door_of(s->port);
    ErlNifPid pid = {to};
    if (d && !d->closing) enif_send(NULL, &pid, env, what);
    enif_free_env(env);
}
static ERL_NIF_TERM failure(struct enif_environment_t *env, int code) { return tuple(env, 2, atoms[A_ERROR], enif_make_atom(env, error_name(code))); }

/* `{inet_async, Port, Id, What}`, and the request is done. */
static void finish(struct Socket *s, struct Request *r, struct enif_environment_t *env, ERL_NIF_TERM what)
{
    struct Request **at = &s->first;
    while (*at != r) at = &(*at)->next;
    *at = r->next;
    if (s->last == &r->next) s->last = at;
    if (r->watched) driver_demonitor_process(s->port, &r->seen);
    /* Those who wait hear it also when the port is closed. */
    enif_send(NULL, &(ErlNifPid){r->from}, env, tuple(env, 4, atoms[A_ASYNC], s->name, number(env, r->id), what));
    enif_free_env(env);
    free(r);
}
static void fail_request(struct Socket *s, struct Request *r, int code)
{
    struct enif_environment_t *env = enif_alloc_env();
    finish(s, r, env, failure(env, code));
}
static void fail_requests(struct Socket *s, int code) { while (s->first) fail_request(s, s->first, code); }

static void set_alarm(struct Socket *s)
{
    int64_t next = s->send_due;
    for (struct Request *r = s->first; r; r = r->next) if (r->due && (!next || r->due < next)) next = r->due;
    if (!next) {
        driver_cancel_timer(s->port);
        return;
    }
    int64_t ns = next - steady_now();
    driver_set_timer(s->port, ns > 0 ? (unsigned long)((ns + 999999) / 1000000) : 0);
}
static int64_t due_in(uint32_t ms) { return ms == UINT32_MAX ? 0 : steady_now() + (int64_t)ms * 1000000; }

static struct Request *add_request(struct Socket *s, uint32_t ms, size_t size, bool watched)
{
    struct Request *r = calloc(1, sizeof *r);
    if (!r) abort();
    r->id = s->ids++ & 0xffff, r->from = driver_caller(s->port), r->size = size, r->due = due_in(ms);
    if (watched) r->watched = driver_monitor_process(s->port, r->from, &r->seen) == 0;
    *s->last = r, s->last = &r->next;
    if (r->due) set_alarm(s);
    return r;
}

/* ---- answers of commands */

struct Bytes { char *at; size_t used, room; };
static void put(struct Bytes *b, const void *from, size_t n)
{
    if (b->used + n > b->room) {
        b->room = 2 * (b->used + n) + 64;
        b->at = realloc(b->at, b->room);
        if (!b->at) abort();
    }
    if (n) memcpy(b->at + b->used, from, n);
    b->used += n;
}
static void put1(struct Bytes *b, unsigned n) { put(b, &(char){(char)n}, 1); }
static void put2(struct Bytes *b, unsigned n) { put(b, (char[]){(char)(n >> 8), (char)n}, 2); }
static void put4(struct Bytes *b, uint32_t n) { put(b, (char[]){(char)(n >> 24), (char)(n >> 16), (char)(n >> 8), (char)n}, 4); }

static ssize_t say_ok(struct Bytes *b, char **to, size_t room)
{
    size_t n = b->used + 1;
    if (n > room) {
        extern void *driver_alloc(size_t);
        *to = driver_alloc(n);
        if (!*to) abort();
    }
    (*to)[0] = SAYS_OK;
    if (b->used) memcpy(*to + 1, b->at, b->used);
    free(b->at);
    return (ssize_t)n;
}
static ssize_t done(char **to)
{
    (*to)[0] = SAYS_OK;
    return 1;
}
static ssize_t refuse(int code, char **to)
{
    const char *why = error_name(code);
    size_t n = strlen(why);
    (*to)[0] = SAYS_ERROR;
    memcpy(*to + 1, why, n);
    return (ssize_t)n + 1;
}

static uint32_t get4(const unsigned char *b) { return (uint32_t)b[0] << 24 | (uint32_t)b[1] << 16 | (uint32_t)b[2] << 8 | b[3]; }
static unsigned get2(const unsigned char *b) { return (unsigned)b[0] << 8 | b[1]; }
static int64_t get8(const unsigned char *b) { return (int64_t)((uint64_t)get4(b) << 32 | get4(b + 4)); }
/* What a command says, from here to there. */
struct Input { const unsigned char *at, *end; };
static size_t left_in(const struct Input *in) { return (size_t)(in->end - in->at); }

/* ---- addresses */

/* The address of a command. 0, or an error. Whether it is one for this socket the operating system knows. */
static int take_address(struct Socket *s, struct Input *in, struct sockaddr_storage *to, socklen_t *size)
{
    memset(to, 0, sizeof *to);
    if (!left_in(in)) return EINVAL;
    int kind = *in->at++;
    struct sockaddr_in *four = (struct sockaddr_in *)to;
    struct sockaddr_in6 *six = (struct sockaddr_in6 *)to;
    struct sockaddr_un *local = (struct sockaddr_un *)to;
    if (kind == ANY || kind == LOOPBACK) {
        if (left_in(in) < 2) return EINVAL;
        unsigned port = get2(in->at);
        in->at += 2;
        if (s->family == AF_INET) {
            four->sin_family = AF_INET, four->sin_port = htons((uint16_t)port);
            four->sin_addr.s_addr = htonl(kind == ANY ? INADDR_ANY : INADDR_LOOPBACK);
            *size = sizeof *four;
        } else if (s->family == AF_INET6) {
            six->sin6_family = AF_INET6, six->sin6_port = htons((uint16_t)port);
            six->sin6_addr = kind == ANY ? in6addr_any : in6addr_loopback;
            *size = sizeof *six;
        } else return EINVAL;
    } else if (kind == INET) {
        if (left_in(in) < 6) return EINVAL;
        four->sin_family = AF_INET;
        memcpy(&four->sin_port, in->at, 2), memcpy(&four->sin_addr, in->at + 2, 4);
        in->at += 6;
        *size = sizeof *four;
    } else if (kind == INET6) {
        if (left_in(in) < 26) return EINVAL;
        six->sin6_family = AF_INET6;
        memcpy(&six->sin6_port, in->at, 2), memcpy(&six->sin6_addr, in->at + 2, 16);
        six->sin6_flowinfo = get4(in->at + 18), six->sin6_scope_id = get4(in->at + 22);
        in->at += 26;
        *size = sizeof *six;
    } else if (kind == LOCAL) {
        if (!left_in(in)) return EINVAL;
        size_t n = *in->at++;
        if (left_in(in) < n || n >= sizeof local->sun_path) return EINVAL;
        local->sun_family = AF_UNIX;
        memcpy(local->sun_path, in->at, n);
        in->at += n;
        *size = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + n + (n && local->sun_path[0] ? 1 : 0));
#ifdef __APPLE__
        local->sun_len = (unsigned char)*size;
#endif
    } else return EINVAL;
    return 0;
}

static size_t local_length(const struct sockaddr_un *a, socklen_t size)
{
    size_t most = size > offsetof(struct sockaddr_un, sun_path) ? size - offsetof(struct sockaddr_un, sun_path) : 0;
    if (most > sizeof a->sun_path) most = sizeof a->sun_path;
    /* On Linux a name may begin with a 0, and then it has any bytes. */
    if (most && !a->sun_path[0]) {
#ifdef __APPLE__
        return 0;
#else
        return most;
#endif
    }
    return strnlen(a->sun_path, most);
}
static void put_address(struct Bytes *b, const struct sockaddr_storage *a, socklen_t size)
{
    if (a->ss_family == AF_INET && size >= sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *four = (const struct sockaddr_in *)a;
        put1(b, INET), put(b, &four->sin_port, 2), put(b, &four->sin_addr, 4);
    } else if (a->ss_family == AF_INET6 && size >= sizeof(struct sockaddr_in6)) {
        const struct sockaddr_in6 *six = (const struct sockaddr_in6 *)a;
        put1(b, INET6), put(b, &six->sin6_port, 2), put(b, &six->sin6_addr, 16);
    } else if (a->ss_family == AF_UNIX) {
        const struct sockaddr_un *local = (const struct sockaddr_un *)a;
        size_t n = local_length(local, size);
        put1(b, LOCAL), put1(b, (unsigned)n), put(b, local->sun_path, n);
    } else put1(b, a->ss_family == AF_UNSPEC ? UNSPECIFIED : UNKNOWN_FAMILY);
}

/* ---- options of the operating system */

/* `only` is the family that has the option, if not all have it. Then OTP also says whether it could be set. */
struct Option { unsigned char code; int level, name; bool truth; int only; };
static const struct Option options[] = {
    {0, SOL_SOCKET, SO_REUSEADDR, true}, {1, SOL_SOCKET, SO_KEEPALIVE, true}, {2, SOL_SOCKET, SO_DONTROUTE, true}, {4, SOL_SOCKET, SO_BROADCAST, true},
    {6, SOL_SOCKET, SO_SNDBUF, false}, {7, SOL_SOCKET, SO_RCVBUF, false},
#ifdef SO_PRIORITY
    {8, SOL_SOCKET, SO_PRIORITY, false},
#endif
    {9, IPPROTO_IP, IP_TOS, false, AF_INET}, {10, IPPROTO_TCP, TCP_NODELAY, true}, {16, IPPROTO_IPV6, IPV6_V6ONLY, true, AF_INET6},
#ifdef SO_REUSEPORT
    {17, SOL_SOCKET, SO_REUSEPORT, true},
#endif
#ifdef __linux__
    {18, SOL_SOCKET, SO_REUSEPORT, true},
    {48, IPPROTO_TCP, TCP_CORK, true},
#endif
    {41, IPPROTO_IPV6, IPV6_TCLASS, false, AF_INET6}, {43, IPPROTO_IP, IP_RECVTOS, true, AF_INET}, {44, IPPROTO_IPV6, IPV6_RECVTCLASS, true, AF_INET6},
    {46, IPPROTO_IP, IP_TTL, false, AF_INET}, {47, IPPROTO_IP, IP_RECVTTL, true, AF_INET},
#ifdef TCP_KEEPCNT
    {51, IPPROTO_TCP, TCP_KEEPCNT, false},
#endif
#ifdef TCP_KEEPIDLE
    {52, IPPROTO_TCP, TCP_KEEPIDLE, false},
#endif
#ifdef TCP_KEEPINTVL
    {53, IPPROTO_TCP, TCP_KEEPINTVL, false},
#endif
#ifdef TCP_USER_TIMEOUT
    {54, IPPROTO_TCP, TCP_USER_TIMEOUT, false},
#endif
};
static const struct Option *option(unsigned code)
{
    for (size_t i = 0; i < sizeof options / sizeof *options; i++) if (options[i].code == code) return &options[i];
    return NULL;
}
enum {
    O_LINGER = 3, O_OOBINLINE = 5, O_RECBUF = 7, O_PRIORITY, O_NODELAY = 10, O_MULTICAST_IF, O_MULTICAST_TTL, O_MULTICAST_LOOP, O_ADD_MEMBERSHIP, O_DROP_MEMBERSHIP, O_REUSEPORT_LB = 18, O_EXCLUSIVE, O_BUFFER, O_HEADER,
    O_ACTIVE, O_PACKET, O_MODE, O_DELIVER, O_EXIT_ON_CLOSE, O_HIGH, O_LOW, O_SEND_TIMEOUT = 30, O_DELAY_SEND, O_PACKET_SIZE, O_READ_PACKETS, O_RAW,
    O_SEND_TIMEOUT_CLOSE, O_MSGQ_HIGH, O_MSGQ_LOW, O_NETNS, O_SHOW_RESET, O_DELIMITER, O_DEVICE = 42, O_RECVTOS, O_RECVTCLASS, O_PKTOPTIONS, O_TTL, O_RECVTTL,
    O_NOPUSH, O_READ_AHEAD, O_NON_BLOCK, O_KEEPCNT, O_KEEPIDLE, O_KEEPINTVL, O_USER_TIMEOUT, O_DEBUG = 99
};

/* ---- waiting */

static void await(struct Socket *s, int ways, bool on)
{
    int change = on ? ways & ~s->selected : ways & s->selected;
    if (!change || s->fd < 0) return;
    driver_select(s->port, (ErlDrvEvent)(intptr_t)s->fd, change | (on ? ERL_DRV_USE : 0), on);
    s->selected = on ? s->selected | change : s->selected & ~change;
}
static void close_file(struct Socket *s)
{
    if (s->fd < 0) return;
    int fd = s->fd;
    /* The file is closed by `let_go`, once nobody waits for it any more. */
    driver_select(s->port, (ErlDrvEvent)(intptr_t)fd, ERL_DRV_READ | ERL_DRV_WRITE | (s->foreign ? ERL_DRV_USE_NO_CALLBACK : ERL_DRV_USE), 0);
    s->selected = 0, s->fd = -1, s->state = 0;
}
static void let_go(ErlDrvEvent file, void *reserved)
{
    (void)reserved;
    close((int)(intptr_t)file);
}

/* ---- the beginning and the end */

static struct Socket *new_socket(bool datagrams)
{
    struct Socket *s = calloc(1, sizeof *s);
    if (!s) abort();
    name_atoms();
    s->datagrams = datagrams;
    s->fd = s->file = -1, s->family = AF_INET, s->type = datagrams ? SOCK_DGRAM : SOCK_STREAM;
    s->last = &s->first;
    s->mode = AS_LIST, s->deliver = AS_TERM, s->buffer = 9216;
    s->why = HAS_CLOSED, s->exits = s->reads_ahead = true, s->delimiter = 10, s->read_packets = 5;
    s->low = 4096, s->high = 8192, s->send_timeout = -1;
    return s;
}
static void join(struct Socket *s, ErlDrvPort port) { s->port = port, s->name = driver_mk_port(port); }
static ErlDrvData start_tcp(ErlDrvPort port, char *name)
{
    (void)name;
    struct Socket *s = new_socket(false);
    join(s, port);
    return (ErlDrvData)s;
}
static ErlDrvData start_udp(ErlDrvPort port, char *name)
{
    (void)name;
    struct Socket *s = new_socket(true);
    join(s, port);
    return (ErlDrvData)s;
}

static void drop_token(struct Token *t)
{
    free(t->at);
    *t = (struct Token){0};
}
static void stop(ErlDrvData data)
{
    struct Socket *s = (struct Socket *)data;
    close_file(s);
    fail_requests(s, HAS_CLOSED);
    for (struct Listener *l = s->listeners, *next; l; l = next) next = l->next, free(l);
    drop_token(&s->token);
    if (s->file >= 0) close(s->file);
    free(s->in);
    free(s);
}

static void set_nonblocking(int fd)
{
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    fcntl(fd, F_SETFD, FD_CLOEXEC);
#ifdef SO_NOSIGPIPE
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &(int){1}, sizeof(int));
#endif
}
static int native_family(int f) { return f == INET ? AF_INET : f == INET6 ? AF_INET6 : f == LOCAL ? AF_UNIX : -1; }
static int native_type(int t) { return t == STREAM ? SOCK_STREAM : t == DATAGRAM ? SOCK_DGRAM : t == SEQUENCED ? SOCK_SEQPACKET : -1; }

/* ---- numbers about the traffic */

static void count_received(struct Socket *s, size_t n)
{
    s->received += n;
    if (n > s->received_most) s->received_most = (uint32_t)n;
    if (!++s->received_count) s->received_count = 1;
    s->received_average += ((double)n - s->received_average) / s->received_count;
    /* As OTP computes it: what is above and what is below the average cancel each other. */
    s->received_deviation += ((double)n - s->received_average - s->received_deviation) / s->received_count;
}
static void count_sent(struct Socket *s, size_t n)
{
    s->sent += n;
    if (n > s->sent_most) s->sent_most = (uint32_t)n;
    if (!++s->sent_count) s->sent_count = 1;
    s->sent_average += ((double)n - s->sent_average) / s->sent_count;
}

/* ---- packets */

struct Found { enum { MORE, WHOLE, INVALID } what; size_t size; ERL_NIF_TERM term; };

/* What `erlang:decode_packet/3` says, for those kinds that are not simple. */
static struct Found ask_packet(struct Socket *s, struct enif_environment_t *env, const char *at, size_t n)
{
    static const char *const names[] = {[ASN1] = "asn1", [RECORD] = "sunrm", [CDR] = "cdr", [FCGI] = "fcgi", [TPKT] = "tpkt", [HTTP] = "http",
        [HTTP_HEADERS] = "httph", [TLS] = "ssl_tls", [HTTP_BINARY] = "http_bin", [HTTP_HEADERS_BINARY] = "httph_bin"};
    int cut = s->cut;
    if (s->in_headers) cut = cut == HTTP ? HTTP_HEADERS : cut == HTTP_BINARY ? HTTP_HEADERS_BINARY : cut;
    struct Question q = {.what = ASK_PACKET, .env = env, .a = {(Word)at, n, (Word)names[cut], strlen(names[cut]), s->packet_size, s->buffer}};
    ask(&q);
    struct Found found = {q.a[0] == 0 ? MORE : q.a[0] == 1 ? WHOLE : INVALID, q.a[1], 0};
    if (q.a[2]) found.term = outer(env, q.a[2]);
    return found;
}
static bool has_term(int cut) { return cut >= HTTP; }

/* The size of the next packet with everything that belongs to it, as far as it is known. */
static struct Found next_packet(struct Socket *s, size_t wanted, struct enif_environment_t *env)
{
    const unsigned char *at = (const unsigned char *)s->in + s->from;
    size_t n = s->to - s->from, most = s->packet_size;
    struct Found f = {MORE, 0, 0};
    switch (s->cut) {
    case PLAIN:
        f.size = wanted ? wanted : n;
        if (n && n >= f.size) f.what = WHOLE;
        return f;
    case SIZE1: case SIZE2: case SIZE4: {
        size_t head = s->cut == SIZE4 ? 4 : (size_t)s->cut;
        if (n < head) return f;
        f.size = head == 1 ? at[0] : head == 2 ? get2(at) : get4(at);
        if ((most && f.size > most) || f.size > INT32_MAX - head) { f.what = INVALID; return f; }
        f.size += head;
        break;
    }
    case LINE: {
        const unsigned char *end = n ? memchr(at, s->delimiter, n) : NULL;
        size_t size = end ? (size_t)(end - at) + 1 : n, longest = s->buffer;
        if (most && size > most) { f.what = INVALID; return f; }
        if (size > longest || (!end && size == longest)) f.size = longest; else if (end) f.size = size; else return f;
        break;
    }
    default:
        if (!n) return f;
        f = ask_packet(s, env, (const char *)at, n);
        if (f.what != WHOLE) return f;
    }
    f.what = f.size && f.size <= n ? WHOLE : MORE;
    return f;
}

/* Bytes as the options want them: a list, or a binary, perhaps with the first few in a list. */
static ERL_NIF_TERM data_term(struct Socket *s, struct enif_environment_t *env, const char *at, size_t n)
{
    if (s->mode == AS_LIST) return enif_make_string_len(env, at, n, ERL_NIF_LATIN1);
    size_t head = (size_t)s->header < n ? (size_t)s->header : n;
    if (s->header && head == n && n < (size_t)s->header) return enif_make_string_len(env, at, n, ERL_NIF_LATIN1);
    ERL_NIF_TERM t;
    unsigned char *to = enif_make_new_binary(env, n - head, &t);
    if (n > head) memcpy(to, at + head, n - head);
    while (head--) t = enif_make_list_cell(env, small((unsigned char)at[head]) ^ FACE, t);
    return t;
}

/* After a message with data: whether there may be another one. */
static void count_message(struct Socket *s)
{
    if (s->active == ONCE) s->active = PASSIVE;
    else if (s->active == COUNTED && --s->left == 0) {
        s->active = PASSIVE;
        struct enif_environment_t *env = enif_alloc_env();
        tell(s, driver_connected(s->port), env, tuple(env, 2, atoms[s->datagrams ? A_UDP_PASSIVE : A_TCP_PASSIVE], s->name));
    }
}

static bool wants(const struct Socket *s) { return s->active != PASSIVE || s->first; }

/* Whether lines with headers follow after this one. After a mistake whatever was expected before is still. */
static bool goes_on(struct enif_environment_t *env, ERL_NIF_TERM line, bool in_headers)
{
    int size;
    const ERL_NIF_TERM *parts;
    return enif_get_tuple(env, line, &size, &parts) && (in_headers || parts[0] != atoms[A_HTTP_ERROR]);
}
static void deliver(struct Socket *s, struct Found f, struct enif_environment_t *env)
{
    const char *at = s->in + s->from;
    size_t skip = s->cut == SIZE1 ? 1 : s->cut == SIZE2 ? 2 : s->cut == SIZE4 ? 4 : 0, n = f.size;
    ERL_NIF_TERM data = f.term;
    /* As the port has it, it is always bytes, and each line of HTTP is like the first one. */
    if (s->active != PASSIVE && s->deliver == AS_PORT) data = 0;
    if (data && (s->cut == HTTP || s->cut == HTTP_BINARY)) s->in_headers = goes_on(env, data, s->in_headers);
    if (s->cut == FCGI) n -= (unsigned char)at[6];
    if (!data) data = data_term(s, env, at + skip, n - skip);
    else if (s->cut == TLS) {
        /* `{ssl_tls, [], Type, Version, Data}`: here it is known which port it came from. */
        int size;
        const ERL_NIF_TERM *parts;
        if (enif_get_tuple(env, data, &size, &parts) && size == 5) data = tuple(env, 5, parts[0], s->name, parts[2], parts[3], parts[4]);
    }
    count_received(s, f.size);
    s->from += f.size, s->needs = 0;
    if (s->from == s->to) s->from = s->to = 0;
    if (s->active == PASSIVE) return finish(s, s->first, env, tuple(env, 2, atoms[A_OK], data));
    ERL_NIF_TERM what;
    if (s->deliver == AS_PORT) what = tuple(env, 2, s->name, tuple(env, 2, atoms[A_DATA], data));
    else if (s->cut == TLS) what = data;
    else if (has_term(s->cut)) what = tuple(env, 3, atoms[A_HTTP], s->name, data);
    else what = tuple(env, 3, atoms[A_TCP], s->name, data);
    tell(s, driver_connected(s->port), env, what);
    count_message(s);
}

static void clear_output(struct Socket *s)
{
    size_t n = driver_sizeq(s->port);
    if (n) driver_deq(s->port, n);
}
static void answer_sender(struct Socket *s, ErlDrvTermData to, struct Token *t, int code)
{
    struct enif_environment_t *env = enif_alloc_env();
    ERL_NIF_TERM token = NIL ^ FACE, what = code ? failure(env, code) : atoms[A_OK];
    if (t->size) read_term(env, t->at, t->size, &token, false, true);
    tell(s, to, env, tuple(env, 4, atoms[A_REPLY], s->name, what, token));
}
/* The one that was made to wait goes on. */
static void release_sender(struct Socket *s, int code)
{
    if (!(s->state & BUSY)) return;
    s->state &= ~(unsigned)BUSY;
    s->send_due = 0;
    set_alarm(s);
    answer_sender(s, s->sender, &s->token, code);
    drop_token(&s->token);
    set_busy_port(s->port, 0);
}
static void tell_listeners(struct Socket *s)
{
    while (s->listeners) {
        struct Listener *l = s->listeners;
        s->listeners = l->next;
        struct enif_environment_t *env = enif_alloc_env();
        tell(s, l->pid, env, tuple(env, 2, atoms[A_EMPTY], s->name));
        free(l);
    }
}

/* Every error is told, but that it is over only once: the port may stay open. */
static void tell_owner(struct Socket *s, int code)
{
    ErlDrvTermData to = driver_connected(s->port);
    if (code != HAS_CLOSED) {
        struct enif_environment_t *env = enif_alloc_env();
        tell(s, to, env, tuple(env, 3, atoms[A_TCP_ERROR], s->name, enif_make_atom(env, error_name(code))));
    }
    if (s->told_owner) return;
    s->told_owner = true;
    struct enif_environment_t *env = enif_alloc_env();
    tell(s, to, env, tuple(env, 2, atoms[A_TCP_CLOSED], s->name));
}

/* The connection is over, for the reason `code`, or 0 if the other side has just closed it. */
static void connection_over(struct Socket *s, int code)
{
    if (!code) code = HAS_CLOSED;
    if (code == ECONNRESET && !s->tells_reset) code = HAS_CLOSED;
    if (code == HAS_CLOSED && s->state & IS_CONNECTED) s->tells_sender = true;
    s->from = s->to = s->needs = 0;
    await(s, ERL_DRV_READ, false);
    if (s->active == PASSIVE) {
        if (s->exits) {
            s->over = true;
            clear_output(s);
            release_sender(s, HAS_CLOSED);
            tell_listeners(s);
            close_file(s);
        }
        fail_requests(s, code);
        return;
    }
    tell_owner(s, code);
    if (s->exits) {
        clear_output(s);
        release_sender(s, HAS_CLOSED);
        close_file(s);
        driver_exit(s->port, 0);
    }
}

/* Delivers what is there to those who want it. False if the socket is gone. */
static bool take_packets(struct Socket *s)
{
    while (s->fd >= 0 && wants(s)) {
        if (s->from == s->to) break;
        if (s->needs > s->to - s->from) break;
        struct enif_environment_t *env = enif_alloc_env();
        struct Found f = next_packet(s, s->active == PASSIVE ? s->first->size : 0, env);
        if (f.what == WHOLE) {
            deliver(s, f, env);
            continue;
        }
        enif_free_env(env);
        if (f.what == INVALID) {
            connection_over(s, EMSGSIZE);
            return false;
        }
        s->needs = s->cut == PLAIN ? 0 : f.size;
        break;
    }
    return s->fd >= 0;
}

/* How many bytes the head of a packet has, for those who must not read further than that. */
static size_t head_size(int cut)
{
    static const unsigned char sizes[] = {[SIZE1] = 1, [SIZE2] = 2, [SIZE4] = 4, [RECORD] = 4, [CDR] = 12, [FCGI] = 8, [TPKT] = 4, [TLS] = 5};
    return cut < (int)sizeof sizes && sizes[cut] ? sizes[cut] : 1;
}
static void make_room(struct Socket *s, size_t n)
{
    if (s->room - s->to >= n) return;
    size_t there = s->to - s->from;
    if (s->from && there) memmove(s->in, s->in + s->from, there);
    s->from = 0, s->to = there;
    if (s->room - there >= n) return;
    s->room = there + n;
    s->in = realloc(s->in, s->room);
    if (!s->in) abort();
}

/* If much is there at once it goes to where it stays. */
enum { NOTHING_READ, READ, READ_ALL };
static int read_much(struct Socket *s, size_t most, bool all)
{
    int there = 0;
    if (s->came < 4096 || s->mode == AS_LIST || s->header || (s->active != PASSIVE && s->deliver == AS_PORT)) return NOTHING_READ;
    if (ioctl(s->fd, FIONREAD, &there) || there < 4096 || (all && (size_t)there < most)) return NOTHING_READ;
    size_t n = (size_t)there < most ? (size_t)there : most;
    struct enif_environment_t *env = enif_alloc_env();
    ERL_NIF_TERM data;
    unsigned char *to = enif_make_new_binary(env, n, &data);
    ssize_t got = recv(s->fd, to, n, 0);
    if (got != (ssize_t)n) {
        /* Somebody else has read from it. */
        make_room(s, n);
        if (got > 0) memcpy(s->in + s->to, to, (size_t)got), s->to += (size_t)got;
        enif_free_env(env);
        return NOTHING_READ;
    }
    s->came = n, s->to += n;
    deliver(s, (struct Found){.what = WHOLE, .size = n, .term = data}, env);
    return n < most ? READ_ALL : READ;
}

static void read_stream(struct Socket *s)
{
    for (int round = 0; round < 16; round++) {
        if (s->fd < 0) return;
        if (!wants(s)) break;
        size_t there = s->to - s->from, n = s->buffer;
        if (s->cut == PLAIN) {
            size_t wanted = s->active == PASSIVE ? s->first->size : 0;
            int much = there ? NOTHING_READ : read_much(s, wanted ? wanted : n, wanted);
            if (much == READ) continue;
            if (much == READ_ALL) break;
            there = s->to - s->from;
            if (wanted) n = wanted - there;
        } else if (s->needs) n = s->needs - there > n || !s->reads_ahead ? s->needs - there : n;
        else if (!s->reads_ahead) n = there < head_size(s->cut) ? head_size(s->cut) - there : 1;
        make_room(s, n);
        ssize_t got = recv(s->fd, s->in + s->to, n, 0);
        if (got < 0) {
            if (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) return connection_over(s, errno);
            break;
        }
        if (!got) return connection_over(s, 0);
        s->to += (size_t)got, s->came = (size_t)got;
        if (!take_packets(s)) return;
        if ((size_t)got < n) break;
    }
    /* A large packet needs its room only once. */
    if (s->fd >= 0 && s->from == s->to && s->room > 65536 && s->room > 2 * s->buffer) free(s->in), s->in = NULL, s->room = s->from = s->to = 0;
    await(s, ERL_DRV_READ, wants(s));
}
/* Something has changed that may make a difference to what is read. */
static void look_for_data(struct Socket *s)
{
    if (!(s->state & IS_CONNECTED)) return;
    if (take_packets(s)) await(s, ERL_DRV_READ, wants(s));
}

/* ---- datagrams */

static ERL_NIF_TERM address_term(struct enif_environment_t *env, const struct sockaddr_storage *a, socklen_t size, int64_t *port)
{
    ERL_NIF_TERM all[8];
    *port = 0;
    if (a->ss_family == AF_INET && size >= sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *four = (const struct sockaddr_in *)a;
        const unsigned char *b = (const unsigned char *)&four->sin_addr;
        for (int i = 0; i < 4; i++) all[i] = number(env, b[i]);
        *port = ntohs(four->sin_port);
        return enif_make_tuple_from_array(env, all, 4);
    }
    if (a->ss_family == AF_INET6 && size >= sizeof(struct sockaddr_in6)) {
        const struct sockaddr_in6 *six = (const struct sockaddr_in6 *)a;
        const unsigned char *b = (const unsigned char *)&six->sin6_addr;
        for (int i = 0; i < 8; i++) all[i] = number(env, get2(b + 2 * i));
        *port = ntohs(six->sin6_port);
        return enif_make_tuple_from_array(env, all, 8);
    }
    size_t n = a->ss_family == AF_UNIX ? local_length((const struct sockaddr_un *)a, size) : 0;
    ERL_NIF_TERM name;
    unsigned char *to = enif_make_new_binary(env, n, &name);
    if (n) memcpy(to, ((const struct sockaddr_un *)a)->sun_path, n);
    return tuple(env, 2, atoms[a->ss_family == AF_UNIX ? A_LOCAL : A_UNSPEC], name);
}

/* What came with the packet, in a list. */
static ERL_NIF_TERM extra_term(struct enif_environment_t *env, struct msghdr *m)
{
    ERL_NIF_TERM list = NIL ^ FACE, all[8];
    int n = 0;
    for (struct cmsghdr *c = CMSG_FIRSTHDR(m); c && n < 8; c = CMSG_NXTHDR(m, c)) {
        int value = 0, which = -1;
        size_t size = c->cmsg_len - CMSG_LEN(0);
        if (size >= sizeof value) memcpy(&value, CMSG_DATA(c), sizeof value); else if (size) value = *(unsigned char *)CMSG_DATA(c);
        if (c->cmsg_level == IPPROTO_IP) {
            if (c->cmsg_type == IP_TOS || c->cmsg_type == IP_RECVTOS) which = A_TOS, value &= 255;
            else if (c->cmsg_type == IP_TTL || c->cmsg_type == IP_RECVTTL) which = A_TTL;
        } else if (c->cmsg_level == IPPROTO_IPV6 && (c->cmsg_type == IPV6_TCLASS || c->cmsg_type == IPV6_RECVTCLASS)) which = A_TCLASS;
        if (which >= 0) all[n++] = tuple(env, 2, atoms[which], number(env, value));
    }
    while (n--) list = enif_make_list_cell(env, all[n], list);
    return list;
}

static void datagram_error(struct Socket *s, int code)
{
    struct enif_environment_t *env = enif_alloc_env();
    if (s->active == PASSIVE) finish(s, s->first, env, failure(env, code));
    else tell(s, driver_connected(s->port), env, tuple(env, 3, atoms[A_UDP_ERROR], s->name, enif_make_atom(env, error_name(code))));
}

static void read_datagrams(struct Socket *s)
{
    for (int round = 0; round < s->read_packets && s->fd >= 0 && wants(s); round++) {
        size_t most = s->buffer;
        make_room(s, most);
        struct sockaddr_storage from;
        memset(&from, 0, sizeof from);
        char extra[256];
        struct iovec place = {s->in, most};
        struct msghdr m = {.msg_name = &from, .msg_namelen = sizeof from, .msg_iov = &place, .msg_iovlen = 1, .msg_control = extra, .msg_controllen = sizeof extra};
        ssize_t n = recvmsg(s->fd, &m, 0);
        if (n < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) break;
            datagram_error(s, errno);
            continue;
        }
        count_received(s, (size_t)n);
        struct enif_environment_t *env = enif_alloc_env();
        bool more = s->wants_tos || s->wants_class || s->wants_ttl;
        ERL_NIF_TERM all = more ? extra_term(env, &m) : 0, data;
        if (s->active != PASSIVE && s->deliver == AS_PORT) {
            /* The address comes first. */
            struct Bytes b = {0};
            put_address(&b, &from, m.msg_namelen), put(&b, s->in, (size_t)n);
            data = data_term(s, env, b.at, b.used);
            free(b.at);
        } else data = data_term(s, env, s->in, (size_t)n);
        if (s->active == PASSIVE) {
            struct Bytes b = {0};
            put_address(&b, &from, m.msg_namelen);
            for (size_t i = b.used; i--;) data = enif_make_list_cell(env, small((unsigned char)b.at[i]) ^ FACE, data);
            free(b.at);
            finish(s, s->first, env, tuple(env, 2, atoms[A_OK], more ? tuple(env, 2, data, all) : data));
            continue;
        }
        int64_t port;
        ERL_NIF_TERM address = address_term(env, &from, m.msg_namelen, &port), what;
        if (s->deliver == AS_PORT) what = tuple(env, 2, s->name, tuple(env, 2, atoms[A_DATA], data));
        else if (more) what = tuple(env, 6, atoms[A_UDP], s->name, address, number(env, port), all, data);
        else what = tuple(env, 5, atoms[A_UDP], s->name, address, number(env, port), data);
        tell(s, driver_connected(s->port), env, what);
        count_message(s);
    }
    await(s, ERL_DRV_READ, wants(s));
}

/* ---- connections that come */

static void accept_all(struct Socket *s)
{
    while (s->first) {
        struct sockaddr_storage from;
        socklen_t size = sizeof from;
        int fd = accept(s->fd, (struct sockaddr *)&from, &size);
        if (fd < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR || errno == ECONNABORTED) break;
            fail_request(s, s->first, errno);
            continue;
        }
        set_nonblocking(fd);
        struct Request *r = s->first;
        struct Socket *new = new_socket(false);
        new->fd = fd, new->family = s->family, new->type = s->type, new->protocol = s->protocol;
        new->state = IS_OPEN | IS_BOUND | IS_CONNECTED;
        new->active = PASSIVE, new->mode = s->mode, new->deliver = s->deliver, new->cut = s->cut, new->header = s->header;
        new->packet_size = s->packet_size, new->buffer = s->buffer, new->buffer_said = s->buffer_said, new->delimiter = s->delimiter;
        new->exits = s->exits, new->tells_reset = s->tells_reset, new->delays = s->delays, new->reads_ahead = s->reads_ahead;
        new->times_out_for_good = s->times_out_for_good, new->send_timeout = s->send_timeout, new->low = s->low, new->high = s->high;
        ErlDrvPort port = driver_create_port(s->port, r->from, "tcp_inet", (ErlDrvData)new);
        if (port == NO_PORT) {
            close(fd), free(new);
            fail_request(s, r, NO_MORE_PORTS);
            continue;
        }
        join(new, port);
        size_t low = 0, high = 0;
        erl_drv_busy_msgq_limits(s->port, &low, &high);
        erl_drv_busy_msgq_limits(port, &low, &high);
        struct enif_environment_t *env = enif_alloc_env();
        finish(s, r, env, tuple(env, 2, atoms[A_OK], new->name));
    }
    if (s->first) s->state |= ACCEPTS; else s->state &= ~(unsigned)ACCEPTS;
    await(s, ERL_DRV_READ, s->first);
}

/* ---- sending */

/* That nobody is there any more to hear it is the same as a reset, but no news for those who could not even close their side. */
static int shown_error(struct Socket *s, int code)
{
    if (code == EPIPE) code = ECONNRESET;
    return code == ECONNRESET && (!s->tells_reset || s->knows) ? HAS_CLOSED : code;
}
static void send_error(struct Socket *s, int code)
{
    code = shown_error(s, code);
    clear_output(s);
    await(s, ERL_DRV_WRITE, false);
    release_sender(s, code);
    tell_listeners(s);
    if (s->active != PASSIVE) {
        if (s->exits) return connection_over(s, code == HAS_CLOSED ? 0 : code);
        tell_owner(s, code);
        return close_file(s);
    }
    s->over = s->tells_receiver = true, s->why = code;
    close_file(s);
    fail_requests(s, code);
}

/* The next part of a file. False if there is no room for more. */
static void end_file(struct Socket *s, int code)
{
    struct enif_environment_t *env = enif_alloc_env();
    ERL_NIF_TERM said = code ? failure(env, code) : tuple(env, 3, atoms[A_OK], number(env, s->file_sent & 0xffffffff), number(env, s->file_sent >> 32));
    close(s->file);
    s->file = -1;
    tell(s, s->file_for, env, tuple(env, 3, atoms[A_SENDFILE], s->name, said));
}
static void send_file(struct Socket *s)
{
    for (int round = 0; round < 16; round++) {
        int64_t left = s->file_end - s->file_at;
        if (left > 1 << 20) left = 1 << 20;
#ifdef __APPLE__
        off_t did = left;
        int code = sendfile(s->file, s->fd, s->file_at, &did, NULL, 0) ? errno : 0;
#else
        off_t at = s->file_at;
        ssize_t did = sendfile(s->fd, s->file, &at, (size_t)left);
        int code = did < 0 ? errno : 0;
        if (did < 0) did = 0;
#endif
        s->file_at += did, s->file_sent += did;
        if (code == EAGAIN || code == EWOULDBLOCK || code == EINTR) return await(s, ERL_DRV_WRITE, true);
        if (code) {
            bool over = code == EPIPE || code == ECONNRESET || code == ENOTCONN;
            end_file(s, over ? HAS_CLOSED : code);
            if (over) send_error(s, HAS_CLOSED);
            else await(s, ERL_DRV_WRITE, driver_sizeq(s->port) > 0);
            return;
        }
        if (!did || s->file_at == s->file_end) {
            end_file(s, 0);
            /* What was sent in the meantime, or that nothing was. */
            return await(s, ERL_DRV_WRITE, true);
        }
    }
    await(s, ERL_DRV_WRITE, true);
}
static ssize_t start_file(struct Socket *s, struct Input in, char **to)
{
    if (left_in(&in) != sizeof(int) + 16) return refuse(EINVAL, to);
    if (!(s->state & IS_CONNECTED)) return refuse(ENOTCONN, to);
    if (s->file >= 0) return refuse(EALREADY, to);
    int fd;
    memcpy(&fd, in.at, sizeof fd);
    s->file_at = get8(in.at + sizeof fd);
    int64_t n = get8(in.at + sizeof fd + 8);
    s->file_end = n > INT64_MAX - s->file_at ? INT64_MAX : s->file_at + n, s->file_sent = 0;
    s->file = dup(fd), s->file_for = driver_caller(s->port);
    if (s->file < 0) return refuse(errno, to);
    s->before_file = driver_sizeq(s->port);
    if (s->before_file) await(s, ERL_DRV_WRITE, true); else send_file(s);
    return done(to);
}

static void all_written(struct Socket *s)
{
    await(s, ERL_DRV_WRITE, false);
    tell_listeners(s);
    if (s->shuts && !s->has_shut) s->has_shut = true, shutdown(s->fd, s->shuts == 1 ? SHUT_WR : SHUT_RDWR);
}
static void write_queue(struct Socket *s)
{
    for (int round = 0; round < 16; round++) {
        if (s->file >= 0 && !s->before_file) return send_file(s);
        int n;
        SysIOVec *v = driver_peekq(s->port, &n);
        if (!v || !n) return all_written(s);
        struct iovec few[16];
        if (n > 16) n = 16;
        memcpy(few, v, (size_t)n * sizeof *few);
        if (s->file >= 0) {
            size_t most = s->before_file;
            for (int i = 0; i < n; i++) {
                if (few[i].iov_len > most) few[i].iov_len = most;
                most -= few[i].iov_len;
            }
        }
        ssize_t done = writev(s->fd, few, n);
        if (done < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) return;
            /* Those who sent it have gone on, so the next one hears of it. */
            if (s->active == PASSIVE && !(s->state & BUSY)) s->tells_sender = true;
            /* With this the socket may be gone. */
            return send_error(s, errno);
        }
        driver_deq(s->port, (size_t)done);
        if (s->file >= 0) s->before_file -= (size_t)done;
        size_t left = driver_sizeq(s->port);
        if (left <= s->low) release_sender(s, 0);
        if (!left && s->file < 0) return all_written(s);
    }
}

/* The first two bytes of what is sent say how long the term is that follows, which comes back with the answer. */
static size_t take_token(ErlIOVec *v, struct Token *t)
{
    unsigned char head[2];
    if (v->size < 2 || driver_vec_to_buf(v, (char *)head, 2) < 2) return 0;
    size_t n = get2(head), whole = n + 2;
    char *all = malloc(whole);
    if (!all) abort();
    if (driver_vec_to_buf(v, all, whole) < whole) { free(all); return 0; }
    memmove(all, all + 2, n);
    *t = (struct Token){n, all};
    return whole;
}

static void send_stream(ErlDrvData data, ErlIOVec *v)
{
    struct Socket *s = (struct Socket *)data;
    ErlDrvTermData from = driver_caller(s->port);
    struct Token token = {0};
    size_t skip = take_token(v, &token), size = v->size - skip;
    if (!skip) {
        driver_failure_posix(s->port, EINVAL);
        return;
    }
    int code = 0;
    if (!(s->state & IS_CONNECTED)) code = s->tells_sender ? s->why : ENOTCONN, s->tells_sender = false;
    unsigned char head[4];
    size_t n = s->cut == SIZE1 ? 1 : s->cut == SIZE2 ? 2 : s->cut == SIZE4 ? 4 : 0;
    if (!code && ((n == 1 && size > 0xff) || (n == 2 && size > 0xffff) || (n == 4 && size > 0xffffffff))) code = EINVAL;
    if (code) {
        answer_sender(s, from, &token, code);
        return drop_token(&token);
    }
    if (s->shuts) {
        /* This side is to be closed when all is written. Whoever sends more than that loses what is left. */
        answer_sender(s, from, &token, HAS_CLOSED);
        drop_token(&token);
        s->tells_sender = false;
        return send_error(s, HAS_CLOSED);
    }
    for (size_t i = 0; i < n; i++) head[i] = (unsigned char)(size >> 8 * (n - 1 - i));
    count_sent(s, n + size);
    size_t written = 0, whole = n + size, before = driver_sizeq(s->port);
    if (!s->delays && !before && s->file < 0) {
        struct iovec few[17];
        while (written < whole) {
            int k = 0;
            size_t pass = written < n ? 0 : written - n + skip;
            if (written < n) few[k++] = (struct iovec){head + written, n - written}, pass = skip;
            for (int i = 0; i < v->vsize && k < 17; i++) {
                size_t there = v->iov[i].iov_len;
                if (there <= pass) { pass -= there; continue; }
                few[k++] = (struct iovec){(char *)v->iov[i].iov_base + pass, there - pass};
                pass = 0;
            }
            ssize_t did = writev(s->fd, few, k);
            if (did < 0) {
                if (errno == EINTR) continue;
                if (errno == EAGAIN || errno == EWOULDBLOCK || errno == ENOBUFS) break;
                code = errno;
                break;
            }
            written += (size_t)did;
        }
    }
    if (code) {
        answer_sender(s, from, &token, shown_error(s, code));
        drop_token(&token);
        return send_error(s, code);
    }
    if (written < whole) {
        if (written < n) driver_enq(s->port, (char *)head + written, n - written), written = n;
        driver_enqv(s->port, v, written - n + skip);
        await(s, ERL_DRV_WRITE, true);
        /* Whoever is the first to leave something does not wait, however much it is. */
        if (before && driver_sizeq(s->port) >= s->high) {
            s->state |= BUSY;
            s->sender = from;
            drop_token(&s->token);
            s->token = token;
            set_busy_port(s->port, 1);
            if (s->send_timeout >= 0) s->send_due = due_in((uint32_t)s->send_timeout), set_alarm(s);
            return;
        }
    }
    answer_sender(s, from, &token, 0);
    drop_token(&token);
}

/* Options that count for one packet only. */
static int extra_for(struct Input in, struct msghdr *m, char *room, size_t most)
{
    size_t used = 0;
    while (left_in(&in)) {
        if (left_in(&in) < 5) return EINVAL;
        int code = in.at[0], value = (int)get4(in.at + 1), level, kind;
        in.at += 5;
        if (code == 9) level = IPPROTO_IP, kind = IP_TOS;
        else if (code == O_TTL) level = IPPROTO_IP, kind = IP_TTL;
        else if (code == 41) level = IPPROTO_IPV6, kind = IPV6_TCLASS;
        else return EINVAL;
        if (used + CMSG_SPACE(sizeof value) > most) return EINVAL;
        struct cmsghdr *c = (struct cmsghdr *)(room + used);
        c->cmsg_level = level, c->cmsg_type = kind, c->cmsg_len = CMSG_LEN(sizeof value);
        memcpy(CMSG_DATA(c), &value, sizeof value);
        used += CMSG_SPACE(sizeof value);
    }
    if (used) m->msg_control = room, m->msg_controllen = (socklen_t)used;
    return 0;
}
static void send_datagram(ErlDrvData data, ErlIOVec *v)
{
    struct Socket *s = (struct Socket *)data;
    ErlDrvTermData from = driver_caller(s->port);
    struct Token token = {0};
    size_t skip = take_token(v, &token);
    if (!skip) {
        driver_failure_posix(s->port, EINVAL);
        return;
    }
    char *all = malloc(v->size + 1);
    if (!all) abort();
    driver_vec_to_buf(v, all, v->size);
    struct Input in = {(unsigned char *)all + skip, (unsigned char *)all + v->size};
    struct sockaddr_storage to;
    socklen_t size = 0;
    char room[128] __attribute__((aligned(8))) = {0};
    struct msghdr m = {0};
    int code = s->fd < 0 ? NO_SOCKET : take_address(s, &in, &to, &size);
    if (!code) {
        size_t n = left_in(&in) >= 4 ? get4(in.at) : SIZE_MAX;
        if (n > left_in(&in) - 4) code = EINVAL;
        else {
            code = extra_for((struct Input){in.at + 4, in.at + 4 + n}, &m, room, sizeof room);
            in.at += 4 + n;
        }
    }
    if (!code) {
        struct iovec place = {(void *)in.at, left_in(&in)};
        m.msg_iov = &place, m.msg_iovlen = 1;
        if (!(s->state & IS_CONNECTED)) m.msg_name = &to, m.msg_namelen = size;
        count_sent(s, place.iov_len);
        while (sendmsg(s->fd, &m, 0) < 0) if (errno != EINTR) { code = errno; break; }
    }
    free(all);
    answer_sender(s, from, &token, code);
    drop_token(&token);
}

/* ---- commands */

static ssize_t do_open(struct Socket *s, struct Input in, char **to)
{
    if (s->state & IS_OPEN) return refuse(NO_SOCKET, to);
    if (left_in(&in) < 3) return refuse(EINVAL, to);
    s->family = native_family(in.at[0]), s->type = native_type(in.at[1]);
    static const int protocols[] = {0, IPPROTO_TCP, IPPROTO_UDP, 132, 262};
    s->protocol = in.at[2] < 5 && s->family != AF_UNIX ? protocols[in.at[2]] : 0;
    int fd = socket(s->family, s->type, s->protocol);
    if (fd < 0) return refuse(errno, to);
    set_nonblocking(fd);
    s->fd = fd, s->state = IS_OPEN;
    return done(to);
}
static ssize_t do_adopt(struct Socket *s, struct Input in, char **to)
{
    if (left_in(&in) < 10) return refuse(EINVAL, to);
    if (s->state & IS_OPEN) return refuse(NO_SOCKET, to);
    int fd = (int)get4(in.at + 2), kind;
    socklen_t size = sizeof kind;
    s->family = native_family(in.at[0]), s->type = native_type(in.at[1]);
    if (getsockopt(fd, SOL_SOCKET, SO_TYPE, &kind, &size)) return refuse(errno, to);
    struct sockaddr_storage a;
    size = sizeof a;
    if (getsockname(fd, (struct sockaddr *)&a, &size)) return refuse(errno, to);
    if (a.ss_family != s->family) return refuse(EINVAL, to);
    set_nonblocking(fd);
    s->fd = fd, s->state = IS_OPEN;
    if (get4(in.at + 6)) s->state |= IS_BOUND;
    size = sizeof a;
    // Of a socket for datagrams it is not asked whether it has been connected already, so that one has to be connected again.
    if (!s->datagrams && !getpeername(fd, (struct sockaddr *)&a, &size)) s->state |= IS_CONNECTED;
    if (s->datagrams || s->state & IS_CONNECTED) await(s, ERL_DRV_READ, wants(s));
    return done(to);
}

static ssize_t do_bind(struct Socket *s, struct Input in, char **to)
{
    if ((s->state & ~(unsigned)IS_BOUND) != IS_OPEN) return refuse(NO_SOCKET, to);
    struct sockaddr_storage a;
    socklen_t size;
    int code = take_address(s, &in, &a, &size);
    if (code) return refuse(code, to);
    if (bind(s->fd, (struct sockaddr *)&a, size)) return refuse(errno, to);
    s->state |= IS_BOUND;
    if (s->datagrams) await(s, ERL_DRV_READ, wants(s));
    size = sizeof a;
    unsigned port = 0;
    if (!getsockname(s->fd, (struct sockaddr *)&a, &size)) {
        if (a.ss_family == AF_INET) port = ntohs(((struct sockaddr_in *)&a)->sin_port);
        else if (a.ss_family == AF_INET6) port = ntohs(((struct sockaddr_in6 *)&a)->sin6_port);
    }
    struct Bytes b = {0};
    put2(&b, port);
    return say_ok(&b, to, 64);
}

/* After the last request is gone. */
static void nobody_waits(struct Socket *s)
{
    if (s->first) return;
    /* Whoever comes next begins with a new one. */
    if (s->state & CONNECTS) await(s, ERL_DRV_WRITE, false);
    s->state &= ~(unsigned)(CONNECTS | ACCEPTS);
    if (s->active == PASSIVE) await(s, ERL_DRV_READ, false);
}
static ssize_t say_id(unsigned id, char **to)
{
    (*to)[0] = SAYS_OK, (*to)[1] = (char)(id >> 8), (*to)[2] = (char)id;
    return 3;
}
static void connected(struct Socket *s)
{
    s->state = IS_OPEN | IS_BOUND | IS_CONNECTED;
    struct enif_environment_t *env = enif_alloc_env();
    await(s, ERL_DRV_WRITE, false);
    finish(s, s->first, env, atoms[A_OK]);
    look_for_data(s);
}
static ssize_t do_connect(struct Socket *s, struct Input in, char **to)
{
    if (!(s->state & IS_OPEN)) return refuse(NO_SOCKET, to);
    if (left_in(&in) < 4) return refuse(EINVAL, to);
    uint32_t ms = get4(in.at);
    in.at += 4;
    struct sockaddr_storage a;
    socklen_t size;
    int code = take_address(s, &in, &a, &size);
    if (s->datagrams) {
        /* It only says where the packets go. */
        if (code) return refuse(code, to);
        if (s->state & IS_CONNECTED) connect(s->fd, &(struct sockaddr){.sa_family = AF_UNSPEC}, sizeof(struct sockaddr)), s->state &= ~(unsigned)IS_CONNECTED;
        if (connect(s->fd, (struct sockaddr *)&a, size) && errno != EINPROGRESS) return refuse(errno, to);
        s->state |= IS_CONNECTED;
        struct Request *r = add_request(s, UINT32_MAX, 0, false);
        unsigned id = r->id;
        struct enif_environment_t *env = enif_alloc_env();
        finish(s, r, env, atoms[A_OK]);
        return say_id(id, to);
    }
    if (s->state & IS_CONNECTED) return refuse(EISCONN, to);
    if (s->state & CONNECTS) return refuse(EINVAL, to);
    if (code) return refuse(code, to);
    s->from = s->to = s->needs = 0, s->in_headers = false;
    int did;
    do did = connect(s->fd, (struct sockaddr *)&a, size); while (did && errno == EINTR);
    if (did && errno != EINPROGRESS) return refuse(errno, to);
    struct Request *r = add_request(s, did ? ms : UINT32_MAX, 0, false);
    unsigned id = r->id;
    if (did) s->state |= CONNECTS, await(s, ERL_DRV_WRITE, true);
    else connected(s);
    return say_id(id, to);
}

static ssize_t do_listen(struct Socket *s, struct Input in, char **to)
{
    if (!(s->state & IS_OPEN)) return refuse(NO_SOCKET, to);
    if (left_in(&in) < 2) return refuse(EINVAL, to);
    if (listen(s->fd, (int)get2(in.at))) return refuse(errno, to);
    s->state = IS_OPEN | IS_BOUND | LISTENS;
    return done(to);
}
/* Who does not want to wait at all. */
static void late_at_once(struct Socket *s, unsigned id, uint32_t ms)
{
    if (ms) return;
    for (struct Request *r = s->first; r; r = r->next) if (r->id == id) { fail_request(s, r, TOO_LATE); break; }
    nobody_waits(s);
    set_alarm(s);
}
static ssize_t do_accept(struct Socket *s, struct Input in, char **to)
{
    if (!(s->state & LISTENS)) return refuse(EINVAL, to);
    if (left_in(&in) < 4) return refuse(EINVAL, to);
    struct Request *r = add_request(s, get4(in.at), 0, true);
    unsigned id = r->id;
    accept_all(s);
    late_at_once(s, id, get4(in.at));
    return say_id(id, to);
}

static ssize_t do_receive(struct Socket *s, struct Input in, char **to)
{
    if (!(s->state & IS_CONNECTED)) {
        int code = s->tells_receiver ? s->why : ENOTCONN;
        if (s->tells_receiver) s->tells_receiver = s->tells_sender = false, s->why = HAS_CLOSED;
        return refuse(code, to);
    }
    if (s->active != PASSIVE || left_in(&in) < 8) return refuse(EINVAL, to);
    uint32_t size = get4(in.at + 4);
    if (size > LARGEST) return refuse(ENOMEM, to);
    if (size && s->cut != PLAIN) return refuse(EINVAL, to);
    if (s->first) return refuse(EALREADY, to);
    struct Request *r = add_request(s, get4(in.at), size, false);
    unsigned id = r->id;
    if (take_packets(s) && s->first) read_stream(s);
    late_at_once(s, id, get4(in.at));
    return say_id(id, to);
}
static ssize_t do_receive_packet(struct Socket *s, struct Input in, char **to)
{
    if (!(s->state & IS_OPEN)) return refuse(NO_SOCKET, to);
    if (!(s->state & IS_BOUND) || s->active != PASSIVE || left_in(&in) < 8) return refuse(EINVAL, to);
    struct Request *r = add_request(s, get4(in.at), get4(in.at + 4), false);
    unsigned id = r->id;
    if (r == s->first) read_datagrams(s);
    late_at_once(s, id, get4(in.at));
    return say_id(id, to);
}

static ssize_t shut_down(struct Socket *s, struct Input in, char **to)
{
    if (!(s->state & IS_CONNECTED)) return refuse(ENOTCONN, to);
    if (left_in(&in) != 1) return refuse(EINVAL, to);
    int how = in.at[0];
    if (how != 0 && (driver_sizeq(s->port) || s->file >= 0)) {
        /* If both were asked for, it is only this side. */
        if (s->shuts != 1) s->shuts = how;
        return done(to);
    }
    if (shutdown(s->fd, how == 0 ? SHUT_RD : how == 1 ? SHUT_WR : SHUT_RDWR)) {
        int code = errno;
        if (how) s->knows = true;
        return refuse(code, to);
    }
    return done(to);
}

static ssize_t get_name(struct Socket *s, bool peer, char **to)
{
    if (peer && !(s->state & IS_CONNECTED)) return refuse(ENOTCONN, to);
    struct sockaddr_storage a = peer ? s->said_peer : s->said_name;
    socklen_t size = peer ? s->said_peer_size : s->said_name_size;
    if (!size) {
        memset(&a, 0, sizeof a);
        size = sizeof a;
        if (peer ? getpeername(s->fd, (struct sockaddr *)&a, &size) : getsockname(s->fd, (struct sockaddr *)&a, &size)) return refuse(errno, to);
#ifdef __APPLE__
        /* The other end of a local connection has no name. */
        if (!size || (s->family == AF_UNIX && a.ss_family == AF_UNSPEC)) a.ss_family = AF_UNIX, size = offsetof(struct sockaddr_un, sun_path);
#endif
    }
    struct Bytes b = {0};
    put_address(&b, &a, size);
    return say_ok(&b, to, 64);
}
/* All of them in one list. Only SCTP has more than one. */
static ssize_t get_names(struct Socket *s, bool peer, char **to)
{
    if (!(s->state & IS_OPEN)) return refuse(NO_SOCKET, to);
    struct sockaddr_storage a = {0};
    socklen_t size = sizeof a;
    if (peer ? getpeername(s->fd, (struct sockaddr *)&a, &size) : getsockname(s->fd, (struct sockaddr *)&a, &size)) return refuse(errno, to);
    struct Bytes b = {0};
    put_address(&b, &a, size);
    return say_ok(&b, to, 64);
}
static ssize_t set_name(struct Socket *s, struct Input in, bool peer, char **to)
{
    socklen_t *size = peer ? &s->said_peer_size : &s->said_name_size;
    if (!left_in(&in)) *size = 0;
    else {
        int code = take_address(s, &in, peer ? &s->said_peer : &s->said_name, size);
        if (code) return refuse(code, to);
    }
    return done(to);
}

static ssize_t get_statistics(struct Socket *s, struct Input in, char **to)
{
    struct Bytes b = {0};
    for (; left_in(&in); in.at++) {
        uint32_t n;
        uint64_t whole;
        switch (*in.at) {
        case 1: n = s->received_count; break;
        case 2: n = s->received_most; break;
        case 3: n = (uint32_t)s->received_average; break;
        case 4: n = (uint32_t)(s->received_deviation < 0 ? -s->received_deviation : s->received_deviation); break;
        case 5: n = s->sent_count; break;
        case 6: n = s->sent_most; break;
        case 7: n = (uint32_t)s->sent_average; break;
        case 8: n = (uint32_t)driver_sizeq(s->port); break;
        case 9: case 10:
            whole = *in.at == 9 ? s->received : s->sent;
            put1(&b, *in.at), put4(&b, (uint32_t)(whole >> 32)), put4(&b, (uint32_t)whole);
            continue;
        default: free(b.at); return -1;
        }
        put1(&b, *in.at), put4(&b, n);
    }
    return say_ok(&b, to, 64);
}
static ssize_t do_subscribe(struct Socket *s, struct Input in, char **to)
{
    struct Bytes b = {0};
    for (; left_in(&in); in.at++) {
        if (*in.at != 1) { free(b.at); return -1; }
        size_t n = driver_sizeq(s->port);
        put1(&b, 1), put4(&b, (uint32_t)n);
        if (!n) continue;
        struct Listener *l = malloc(sizeof *l);
        if (!l) abort();
        *l = (struct Listener){s->listeners, driver_caller(s->port)};
        s->listeners = l;
    }
    return say_ok(&b, to, 64);
}

static ssize_t find_service(struct Input in, bool by_name, char **to)
{
    char name[256], protocol[256];
    struct Bytes b = {0};
    unsigned port = 0;
    if (by_name) {
        size_t n = left_in(&in) ? in.at[0] : 256;
        if (n + 1 > left_in(&in)) return refuse(EINVAL, to);
        memcpy(name, in.at + 1, n), name[n] = 0;
        in.at += n + 1;
    } else {
        if (left_in(&in) < 2) return refuse(EINVAL, to);
        port = get2(in.at);
        in.at += 2;
    }
    size_t n = left_in(&in) ? in.at[0] : 256;
    if (n + 1 > left_in(&in)) return refuse(EINVAL, to);
    memcpy(protocol, in.at + 1, n), protocol[n] = 0;
    struct servent *found = by_name ? getservbyname(name, protocol) : getservbyport((int)htons((uint16_t)port), protocol);
    if (!found) return refuse(EINVAL, to);
    if (by_name) put2(&b, ntohs((uint16_t)found->s_port)); else put(&b, found->s_name, strlen(found->s_name));
    return say_ok(&b, to, 64);
}

/* ---- options */

static int set_number(struct Socket *s, int level, int name, int value) { return setsockopt(s->fd, level, name, &value, sizeof value) ? errno : 0; }

/* That the operating system refuses is not said: OTP does not either. */
static int change_membership(struct Socket *s, struct Input *in, bool join)
{
    if (s->family == AF_UNIX) return EINVAL;
    if (left_in(in) < 8) return EINVAL;
    uint32_t family = get4(in->at), interface = get4(in->at + 4);
    in->at += 8;
    if (family == INET6 ? s->family != AF_INET6 : s->family != AF_INET) return EINVAL;
    if (family == INET) {
        if (left_in(in) < 8) return EINVAL;
        struct ip_mreqn m = {.imr_ifindex = (int)interface};
        memcpy(&m.imr_multiaddr, in->at, 4), memcpy(&m.imr_address, in->at + 4, 4);
        in->at += 8;
        setsockopt(s->fd, IPPROTO_IP, join ? IP_ADD_MEMBERSHIP : IP_DROP_MEMBERSHIP, &m, sizeof m);
        return 0;
    }
    if (family != INET6 || left_in(in) < 16) return EINVAL;
    struct ipv6_mreq m = {.ipv6mr_interface = interface};
    memcpy(&m.ipv6mr_multiaddr, in->at, 16);
    in->at += 16;
    setsockopt(s->fd, IPPROTO_IPV6, join ? IPV6_JOIN_GROUP : IPV6_LEAVE_GROUP, &m, sizeof m);
    return 0;
}

/* What the socket is bound to, by its name. */
static int set_device(struct Socket *s, const unsigned char *name, size_t n)
{
    char text[IFNAMSIZ] = {0};
    if (s->family == AF_UNIX || n >= sizeof text) return EINVAL;
    memcpy(text, name, n);
#ifdef __APPLE__
    unsigned index = n ? if_nametoindex(text) : 0;
    if (n && !index) return EINVAL;
    bool six = s->family == AF_INET6;
    return setsockopt(s->fd, six ? IPPROTO_IPV6 : IPPROTO_IP, six ? IPV6_BOUND_IF : IP_BOUND_IF, &index, sizeof index) ? errno : 0;
#else
    return setsockopt(s->fd, SOL_SOCKET, SO_BINDTODEVICE, text, (socklen_t)n) ? errno : 0;
#endif
}
static bool get_device(struct Socket *s, char text[IFNAMSIZ])
{
    memset(text, 0, IFNAMSIZ);
    if (s->family == AF_UNIX) return false;
#ifdef __APPLE__
    unsigned index = 0;
    socklen_t size = sizeof index;
    bool six = s->family == AF_INET6;
    if (getsockopt(s->fd, six ? IPPROTO_IPV6 : IPPROTO_IP, six ? IPV6_BOUND_IF : IP_BOUND_IF, &index, &size)) return false;
    return !index || if_indextoname(index, text);
#else
    socklen_t size = IFNAMSIZ;
    return !getsockopt(s->fd, SOL_SOCKET, SO_BINDTODEVICE, text, &size);
#endif
}

static ssize_t set_options(struct Socket *s, struct Input in, char **to)
{
    bool look = false;
    int was = s->active;
    while (left_in(&in)) {
        unsigned code = *in.at++;
        if (code == O_ADD_MEMBERSHIP || code == O_DROP_MEMBERSHIP) {
            int error = change_membership(s, &in, code == O_ADD_MEMBERSHIP);
            if (error) return refuse(error, to);
            continue;
        }
        if (left_in(&in) < 4) return refuse(EINVAL, to);
        uint32_t n = get4(in.at);
        in.at += 4;
        switch (code) {
        case O_LINGER: {
            if (left_in(&in) < 4) return refuse(EINVAL, to);
            struct linger l = {(int)n, (int)get4(in.at)};
            in.at += 4;
            /* On macOS these are hundredths of a second, there and in the BEAM. */
            if (s->fd >= 0) setsockopt(s->fd, SOL_SOCKET, SO_LINGER, &l, sizeof l);
            continue;
        }
        case O_MULTICAST_IF:
            if (s->family == AF_UNIX) return refuse(EINVAL, to);
            if (s->family == AF_INET6) set_number(s, IPPROTO_IPV6, IPV6_MULTICAST_IF, (int)n);
            else setsockopt(s->fd, IPPROTO_IP, IP_MULTICAST_IF, &(struct in_addr){htonl(n)}, sizeof(struct in_addr));
            continue;
        case O_MULTICAST_TTL: case O_MULTICAST_LOOP: {
            bool ttl = code == O_MULTICAST_TTL;
            if (s->family == AF_INET6) set_number(s, IPPROTO_IPV6, ttl ? IPV6_MULTICAST_HOPS : IPV6_MULTICAST_LOOP, (int)n);
            else set_number(s, IPPROTO_IP, ttl ? IP_MULTICAST_TTL : IP_MULTICAST_LOOP, (int)n);
            continue;
        }
        case O_RAW: {
            if (left_in(&in) < 8) return refuse(EINVAL, to);
            uint32_t name = get4(in.at), size = get4(in.at + 4);
            in.at += 8;
            if (left_in(&in) < size) return refuse(EINVAL, to);
            setsockopt(s->fd, (int)n, (int)name, in.at, size);
            in.at += size;
            continue;
        }
        case O_DEVICE: {
            if (left_in(&in) < n) return refuse(EINVAL, to);
            int error = set_device(s, in.at, n);
            if (error) return refuse(error, to);
            in.at += n;
            continue;
        }
        case O_NETNS: case O_PKTOPTIONS: return refuse(EINVAL, to);
        case O_PRIORITY: case O_REUSEPORT_LB: case O_NOPUSH: case O_EXCLUSIVE: case O_NON_BLOCK: case O_OOBINLINE: break;
        case O_DEBUG: s->debugs = n; continue;
        case O_BUFFER:
            s->buffer = (int32_t)n < 1 ? 1 : n, s->buffer_said = true;
            continue;
        case O_HEADER: s->header = (int)n; continue;
        case O_ACTIVE:
            if (n == COUNTED) {
                if (left_in(&in) < 2) return refuse(EINVAL, to);
                int more = (int16_t)get2(in.at), all = (s->active == COUNTED ? s->left : 0) + more;
                in.at += 2;
                if (all > INT16_MAX || all < INT16_MIN) return refuse(EINVAL, to);
                if (all <= 0) {
                    s->left = 1, s->active = COUNTED;
                    count_message(s);
                } else s->left = all, s->active = COUNTED;
            } else s->active = (int)n;
            look = true;
            continue;
        case O_PACKET: s->cut = (int)n, s->in_headers = false, s->needs = 0, look = true; continue;
        case O_MODE: s->mode = (int)n; continue;
        case O_DELIVER: s->deliver = (int)n; continue;
        case O_EXIT_ON_CLOSE: s->exits = n; continue;
        case O_HIGH: if (!s->datagrams) s->high = (int32_t)n < 0 ? 0 : n; continue;
        case O_LOW: if (!s->datagrams) s->low = (int32_t)n < 0 ? 0 : n; continue;
        case O_MSGQ_HIGH: case O_MSGQ_LOW: {
            size_t limit = n > INT32_MAX ? INT32_MAX : n, none = 0;
            if (!n || n == UINT32_MAX) return refuse(EINVAL, to);
            if (code == O_MSGQ_HIGH) erl_drv_busy_msgq_limits(s->port, &none, &limit); else erl_drv_busy_msgq_limits(s->port, &limit, &none);
            continue;
        }
        case O_SEND_TIMEOUT: s->send_timeout = (int32_t)n; continue;
        case O_SEND_TIMEOUT_CLOSE: s->times_out_for_good = n; continue;
        case O_DELAY_SEND: s->delays = n; continue;
        case O_PACKET_SIZE: s->packet_size = n; continue;
        case O_READ_PACKETS:
            if (s->datagrams && (int32_t)n < 1) return refuse(EINVAL, to);
            s->read_packets = (int)n;
            continue;
        case O_SHOW_RESET: s->tells_reset = n; continue;
        case O_DELIMITER: s->delimiter = (int)(n & 255); continue;
        case O_READ_AHEAD: s->reads_ahead = n; continue;
        case O_RECVTOS: s->wants_tos = n; break;
        case O_RECVTCLASS: s->wants_class = n; break;
        case O_RECVTTL: s->wants_ttl = n; break;
        }
        const struct Option *o = option(code);
        if (!o) {
            if (code == O_KEEPCNT || code == O_KEEPIDLE || code == O_KEEPINTVL || code == O_USER_TIMEOUT || code > O_USER_TIMEOUT) return refuse(EINVAL, to);
            continue;
        }
        if (o->only && o->only != s->family) return refuse(EINVAL, to);
        int error = set_number(s, o->level, o->name, (int)n);
        if (error && o->only) return refuse(error, to);
        if (code == O_RECBUF && (int32_t)n > 0 && s->buffer < n && !s->buffer_said) s->buffer = s->datagrams && n > 65536 ? 65536 : n;
    }
    if (!look || (was != PASSIVE && s->active != PASSIVE && s->from == s->to)) return done(to);
    if (s->over && s->active != PASSIVE) {
        /* Whoever is active now has to hear that it is over. */
        int why = s->why;
        s->over = false, s->why = HAS_CLOSED;
        connection_over(s, why);
    } else if (s->datagrams) { if (s->state & IS_BOUND) await(s, ERL_DRV_READ, wants(s)); }
    else look_for_data(s);
    return done(to);
}

static ssize_t get_options(struct Socket *s, struct Input in, char **to)
{
    struct Bytes b = {0};
    while (left_in(&in)) {
        unsigned code = *in.at++;
        int64_t n;
        switch (code) {
        case O_LINGER: {
            struct linger l;
            socklen_t size = sizeof l;
            if (getsockopt(s->fd, SOL_SOCKET, SO_LINGER, &l, &size)) continue;
            put1(&b, code), put4(&b, (uint32_t)l.l_onoff), put4(&b, (uint32_t)l.l_linger);
            continue;
        }
        case O_MULTICAST_IF: {
            if (s->family == AF_UNIX) { free(b.at); return refuse(EINVAL, to); }
            if (s->family == AF_INET6) {
                int index = 0;
                getsockopt(s->fd, IPPROTO_IPV6, IPV6_MULTICAST_IF, &index, &(socklen_t){sizeof index});
                put1(&b, code), put4(&b, (uint32_t)index), put4(&b, INET6);
            } else {
                struct in_addr a = {0};
                getsockopt(s->fd, IPPROTO_IP, IP_MULTICAST_IF, &a, &(socklen_t){sizeof a});
                put1(&b, code), put(&b, &a, 4), put4(&b, INET);
            }
            continue;
        }
        case O_MULTICAST_TTL: case O_MULTICAST_LOOP: {
            bool ttl = code == O_MULTICAST_TTL;
            int value = 0;
            unsigned char one = 0;
            socklen_t size = s->family == AF_INET6 ? sizeof value : sizeof one;
            if (s->family == AF_INET6 ? getsockopt(s->fd, IPPROTO_IPV6, ttl ? IPV6_MULTICAST_HOPS : IPV6_MULTICAST_LOOP, &value, &size)
                                      : getsockopt(s->fd, IPPROTO_IP, ttl ? IP_MULTICAST_TTL : IP_MULTICAST_LOOP, &one, &size)) continue;
            put1(&b, code), put4(&b, s->family == AF_INET6 ? (uint32_t)value : one);
            continue;
        }
        case O_RAW: {
            if (left_in(&in) < 13) { free(b.at); return refuse(EINVAL, to); }
            uint32_t level = get4(in.at), name = get4(in.at + 4), size = get4(in.at + 9);
            bool given = in.at[8];
            in.at += 13;
            /* All answers together may have so much, with a byte before them. */
            if (b.used + 14 + size > 1 << 16) { free(b.at); return refuse(EINVAL, to); }
            char *value = calloc(1, (size_t)size + 1);
            if (!value) abort();
            if (given) {
                if (left_in(&in) < size) { free(value), free(b.at); return refuse(EINVAL, to); }
                memcpy(value, in.at, size);
                in.at += size;
            }
            socklen_t got = size;
            if (!getsockopt(s->fd, (int)level, (int)name, value, &got)) put1(&b, code), put4(&b, level), put4(&b, name), put4(&b, got), put(&b, value, got);
            free(value);
            continue;
        }
        case O_BUFFER: n = (int64_t)s->buffer; break;
        case O_HEADER: n = s->header; break;
        case O_ACTIVE:
            put1(&b, code), put4(&b, (uint32_t)s->active);
            if (s->active == COUNTED) put2(&b, (unsigned)s->left);
            continue;
        case O_PACKET: n = s->cut; break;
        case O_MODE: n = s->mode; break;
        case O_DELIVER: n = s->deliver; break;
        case O_EXIT_ON_CLOSE: n = s->exits; break;
        case O_HIGH: if (s->datagrams) continue; n = (int64_t)s->high; break;
        case O_LOW: if (s->datagrams) continue; n = (int64_t)s->low; break;
        case O_MSGQ_HIGH: case O_MSGQ_LOW: {
            size_t low = 0, high = 0;
            erl_drv_busy_msgq_limits(s->port, &low, &high);
            n = (int64_t)(code == O_MSGQ_HIGH ? high : low);
            break;
        }
        case O_SEND_TIMEOUT: if (s->datagrams) continue; n = s->send_timeout; break;
        case O_SEND_TIMEOUT_CLOSE: if (s->datagrams) continue; n = s->times_out_for_good; break;
        case O_DELAY_SEND: if (s->datagrams) continue; n = s->delays; break;
        case O_PACKET_SIZE: n = (int64_t)s->packet_size; break;
        case O_READ_PACKETS: if (!s->datagrams) continue; n = s->read_packets; break;
        case O_SHOW_RESET: if (s->datagrams) continue; n = s->tells_reset; break;
        case O_DEBUG: n = s->debugs; break;
        case O_PKTOPTIONS:
            /* What came with the last packet nobody asks a stream for. */
            if (s->family != AF_INET6) { free(b.at); return refuse(EINVAL, to); }
            n = 0;
            break;
        case O_DEVICE: {
            char name[IFNAMSIZ];
            if (get_device(s, name)) put1(&b, code), put4(&b, (uint32_t)strlen(name)), put(&b, name, strlen(name));
            continue;
        }
        case O_READ_AHEAD: if (s->datagrams) continue; n = s->reads_ahead; break;
        default: {
            const struct Option *o = option(code);
            int value = 0;
            socklen_t size = sizeof value;
            if (!o) {
                /* What this operating system does not have is off. The rest nobody can ask for. */
                if (code != O_PRIORITY && code != O_REUSEPORT_LB && code != O_EXCLUSIVE && code != O_NOPUSH && code != O_NON_BLOCK) {
                    free(b.at);
                    return refuse(EINVAL, to);
                }
                n = 0;
                break;
            }
            if ((o->only && o->only != s->family) || getsockopt(s->fd, o->level, o->name, &value, &size)) continue;
            n = o->truth ? value != 0 : value;
        }
        }
        put1(&b, code), put4(&b, (uint32_t)n);
    }
    return say_ok(&b, to, 64);
}

/* ---- interfaces */

enum { I_ADDRESS = 1, I_BROADCAST, I_DESTINATION, I_MTU, I_NETMASK, I_FLAGS, I_HARDWARE };
#define GOES_DOWN 0x100u
static uint32_t interface_flags(unsigned f)
{
    return (f & IFF_UP ? 1u : 0) | (f & IFF_BROADCAST ? 2u : 0) | (f & IFF_LOOPBACK ? 4u : 0) | (f & IFF_POINTOPOINT ? 8u : 0) | (f & IFF_RUNNING ? 16u : 0)
        | (f & IFF_MULTICAST ? 32u : 0);
}
static void put_interface_address(struct Bytes *b, int code, const struct sockaddr *a)
{
    if (!a) return;
    if (a->sa_family == AF_INET) put1(b, (unsigned)code), put1(b, INET), put(b, &((const struct sockaddr_in *)a)->sin_addr, 4);
    else if (a->sa_family == AF_INET6) put1(b, (unsigned)code), put1(b, INET6), put(b, &((const struct sockaddr_in6 *)a)->sin6_addr, 16);
#ifdef __APPLE__
    else if (a->sa_family == AF_LINK) {
        const struct sockaddr_dl *l = (const struct sockaddr_dl *)a;
        if (l->sdl_alen) put1(b, I_HARDWARE), put2(b, l->sdl_alen), put(b, LLADDR(l), l->sdl_alen);
    }
#else
    else if (a->sa_family == AF_PACKET) {
        const struct sockaddr_ll *l = (const struct sockaddr_ll *)a;
        if (l->sll_halen) put1(b, I_HARDWARE), put2(b, l->sll_halen), put(b, l->sll_addr, l->sll_halen);
    }
#endif
}
static ssize_t all_interfaces(char **to)
{
    struct ifaddrs *all;
    if (getifaddrs(&all)) return refuse(errno, to);
    struct Bytes b = {0};
    for (struct ifaddrs *i = all; i; i = i->ifa_next) {
        put(&b, i->ifa_name, strlen(i->ifa_name) + 1);
        put1(&b, I_FLAGS), put4(&b, interface_flags(i->ifa_flags));
        put_interface_address(&b, I_ADDRESS, i->ifa_addr);
        if (i->ifa_addr && (i->ifa_addr->sa_family == AF_INET || i->ifa_addr->sa_family == AF_INET6)) {
            struct sockaddr_storage mask = {0};
            /* The system may leave out what is 0, also the family. */
            if (i->ifa_netmask) {
                memcpy(&mask, i->ifa_netmask, i->ifa_addr->sa_family == AF_INET ? sizeof(struct sockaddr_in) : sizeof(struct sockaddr_in6));
                mask.ss_family = i->ifa_addr->sa_family;
                put_interface_address(&b, I_NETMASK, (struct sockaddr *)&mask);
            }
            if (i->ifa_dstaddr && i->ifa_flags & IFF_POINTOPOINT) put_interface_address(&b, I_DESTINATION, i->ifa_dstaddr);
            else if (i->ifa_dstaddr && i->ifa_flags & IFF_BROADCAST) put_interface_address(&b, I_BROADCAST, i->ifa_dstaddr);
        }
        put1(&b, 0);
    }
    freeifaddrs(all);
    return say_ok(&b, to, 64);
}
static ssize_t list_interfaces(char **to)
{
    struct ifaddrs *all;
    if (getifaddrs(&all)) return refuse(errno, to);
    struct Bytes b = {0};
    /* Those that have an address, each once. */
    for (struct ifaddrs *i = all; i; i = i->ifa_next) {
        size_t n = strlen(i->ifa_name) + 1;
        bool there = !i->ifa_addr || (i->ifa_addr->sa_family != AF_INET && i->ifa_addr->sa_family != AF_INET6);
        for (size_t at = 0; at < b.used && !there; at += strlen(b.at + at) + 1) there = !strcmp(b.at + at, i->ifa_name);
        if (!there) put(&b, i->ifa_name, n);
    }
    freeifaddrs(all);
    return say_ok(&b, to, 64);
}
/* The name of an interface. What is too long is the name of none, but of no use to the system either. */
static bool take_interface(struct Input *in, struct ifreq *about)
{
    if (!left_in(in) || left_in(in) < (size_t)in->at[0] + 1) return false;
    size_t n = in->at[0];
    memcpy(about->ifr_name, in->at + 1, n < IFNAMSIZ ? n : IFNAMSIZ - 1);
    in->at += n + 1;
    return true;
}
/* Whatever the system refuses is left as it was, and nobody hears of it. */
static ssize_t set_interface(struct Socket *s, struct Input in, char **to)
{
    static const unsigned long sets[] = {[I_ADDRESS] = SIOCSIFADDR, [I_BROADCAST] = SIOCSIFBRDADDR, [I_DESTINATION] = SIOCSIFDSTADDR, [I_NETMASK] = SIOCSIFNETMASK};
    struct ifreq about = {0};
    if (!take_interface(&in, &about)) return refuse(EINVAL, to);
    while (left_in(&in)) {
        int code = *in.at++;
        struct ifreq r = about;
        size_t n = 4;
        switch (code) {
        case I_ADDRESS: case I_BROADCAST: case I_DESTINATION: case I_NETMASK: {
            if (left_in(&in) < 5) return refuse(EINVAL, to);
            bool six = *in.at++ == INET6;
            if (six) n = 16;
            if (left_in(&in) < n) return refuse(EINVAL, to);
            struct sockaddr_in *a = (struct sockaddr_in *)&r.ifr_addr;
            a->sin_family = AF_INET;
            memcpy(&a->sin_addr, in.at, 4);
            if (!six) (void)ioctl(s->fd, sets[code], &r);
            break;
        }
        case I_MTU:
            if (left_in(&in) < n) return refuse(EINVAL, to);
            r.ifr_mtu = (int)get4(in.at);
            (void)ioctl(s->fd, SIOCSIFMTU, &r);
            break;
        case I_FLAGS: {
            if (left_in(&in) < n) return refuse(EINVAL, to);
            uint32_t flags = get4(in.at);
            if (ioctl(s->fd, SIOCGIFFLAGS, &r)) break;
            if (flags & GOES_DOWN) r.ifr_flags &= (short)~IFF_UP; else if (flags & 1) r.ifr_flags |= IFF_UP;
            (void)ioctl(s->fd, SIOCSIFFLAGS, &r);
            break;
        }
        case I_HARDWARE:
            if (left_in(&in) < 2 || left_in(&in) < 2 + (size_t)get2(in.at)) return refuse(EINVAL, to);
            /* macOS has no call for that which OTP would use. */
            n = 2 + (size_t)get2(in.at);
            break;
        default: return refuse(EINVAL, to);
        }
        in.at += n;
    }
    return done(to);
}
static ssize_t get_interface(struct Socket *s, struct Input in, char **to)
{
    struct ifreq about = {0};
    if (!take_interface(&in, &about)) return refuse(EINVAL, to);
    struct Bytes b = {0};
    for (; left_in(&in); in.at++) {
        static const unsigned long asks[] = {[I_ADDRESS] = SIOCGIFADDR, [I_BROADCAST] = SIOCGIFBRDADDR, [I_DESTINATION] = SIOCGIFDSTADDR, [I_NETMASK] = SIOCGIFNETMASK};
        int code = *in.at;
        struct ifreq r = about;
        switch (code) {
        case I_ADDRESS: case I_BROADCAST: case I_DESTINATION: case I_NETMASK:
            if (ioctl(s->fd, asks[code], &r)) continue;
            put1(&b, (unsigned)code), put1(&b, INET), put(&b, &((struct sockaddr_in *)&r.ifr_addr)->sin_addr, 4);
            continue;
        case I_MTU:
            if (!ioctl(s->fd, SIOCGIFMTU, &r)) put1(&b, I_MTU), put4(&b, (uint32_t)r.ifr_mtu);
            continue;
        case I_FLAGS:
            put1(&b, I_FLAGS);
            if (ioctl(s->fd, SIOCGIFFLAGS, &r)) put4(&b, 0);
            else put4(&b, interface_flags((unsigned short)r.ifr_flags) | (r.ifr_flags & IFF_UP ? 0 : GOES_DOWN));
            continue;
        case I_HARDWARE: {
            struct ifaddrs *all;
            size_t before = b.used;
            if (getifaddrs(&all)) continue;
            for (struct ifaddrs *i = all; i; i = i->ifa_next) {
                if (strcmp(i->ifa_name, r.ifr_name) || !i->ifa_addr) continue;
                if (i->ifa_addr->sa_family != AF_INET && i->ifa_addr->sa_family != AF_INET6) { put_interface_address(&b, I_HARDWARE, i->ifa_addr); break; }
            }
            freeifaddrs(all);
            if (b.used == before) put1(&b, I_HARDWARE), put2(&b, 0);
            continue;
        }
        default: free(b.at); return refuse(EINVAL, to);
        }
    }
    return say_ok(&b, to, 64);
}

/* ---- the driver */

static ssize_t control(ErlDrvData data, unsigned command, char *from, size_t size, char **to, size_t room)
{
    struct Socket *s = (struct Socket *)data;
    struct Input in = {(unsigned char *)from, (unsigned char *)from + size};
    struct Bytes b = {0};
    (void)room;
    switch (command - FIRST_COMMAND) {
    case DO_OPEN: return do_open(s, in, to);
    case DO_ADOPT: return do_adopt(s, in, to);
    case DO_BIND: return do_bind(s, in, to);
    case DO_CONNECT: return do_connect(s, in, to);
    case DO_LISTEN: if (s->datagrams) break; return do_listen(s, in, to);
    case DO_ACCEPT: if (s->datagrams) break; return do_accept(s, in, to);
    case DO_RECEIVE: if (s->datagrams) break; return do_receive(s, in, to);
    case RECEIVE_PACKET: if (!s->datagrams) break; return do_receive_packet(s, in, to);
    case PUT_BACK:
        if (s->datagrams) break;
        if (!(s->state & IS_CONNECTED)) return refuse(ENOTCONN, to);
        if (size) {
            s->over = false;
            size_t there = s->to - s->from;
            char *all = malloc(there + size);
            if (!all) abort();
            memcpy(all, from, size);
            if (there) memcpy(all + size, s->in + s->from, there);
            free(s->in);
            s->in = all, s->from = s->needs = 0, s->to = s->room = there + size;
            look_for_data(s);
        }
        return done(to);
    case SHUT_DOWN: if (s->datagrams) break; return shut_down(s, in, to);
    case GET_PEER: return get_name(s, true, to);
    case GET_NAME: return get_name(s, false, to);
    case GET_PEERS: return get_names(s, true, to);
    case GET_NAMES: return get_names(s, false, to);
    case SEND_FILE: if (s->datagrams) break; return start_file(s, in, to);
    case SET_PEER: return set_name(s, in, true, to);
    case SET_NAME: return set_name(s, in, false, to);
    case SET_OPTIONS: return set_options(s, in, to);
    case GET_OPTIONS: return get_options(s, in, to);
    case GET_STATISTICS: return get_statistics(s, in, to);
    case DO_SUBSCRIBE: return do_subscribe(s, in, to);
    case GET_HOST: {
        char name[256];
        if (gethostname(name, sizeof name)) return refuse(errno, to);
        put(&b, name, strlen(name));
        return say_ok(&b, to, 64);
    }
    case GET_FILE:
        if (!(s->state & IS_OPEN)) return refuse(EINVAL, to);
        put4(&b, (uint32_t)s->fd);
        return say_ok(&b, to, 64);
    case GET_KIND:
        put4(&b, s->family == AF_INET ? INET : s->family == AF_INET6 ? INET6 : LOCAL), put4(&b, s->type == SOCK_STREAM ? STREAM : s->type == SOCK_DGRAM ? DATAGRAM : SEQUENCED);
        return say_ok(&b, to, 64);
    case GET_STATUS:
        put4(&b, s->state & ~(unsigned)IS_BOUND);
        return say_ok(&b, to, 64);
    case IGNORE_FILE:
        if (size != 1) return refuse(EINVAL, to);
        if (!(s->state & IS_CONNECTED)) return refuse(ENOTCONN, to);
        if (s->datagrams) return refuse(EINVAL, to);
        s->foreign = in.at[0];
        return done(to);
    case SERVICE_NAMED: return find_service(in, true, to);
    case SERVICE_AT: return find_service(in, false, to);
    case ALL_INTERFACES: return all_interfaces(to);
    case LIST_INTERFACES: return list_interfaces(to);
    case GET_INTERFACE: return get_interface(s, in, to);
    case SET_INTERFACE: return set_interface(s, in, to);
    }
    return refuse(NO_SOCKET, to);
}

static void ready_input(ErlDrvData data, ErlDrvEvent file)
{
    struct Socket *s = (struct Socket *)data;
    if ((int)(intptr_t)file != s->fd) return;
    if (s->datagrams) read_datagrams(s);
    else if (s->state & LISTENS) accept_all(s);
    else if (s->state & IS_CONNECTED) read_stream(s);
}
static void ready_output(ErlDrvData data, ErlDrvEvent file)
{
    struct Socket *s = (struct Socket *)data;
    if ((int)(intptr_t)file != s->fd) return;
    if (!(s->state & CONNECTS)) return write_queue(s);
    int code = 0;
    socklen_t size = sizeof code;
    if (getsockopt(s->fd, SOL_SOCKET, SO_ERROR, &code, &size)) code = errno;
    if (!code) return connected(s);
    s->state &= ~(unsigned)CONNECTS;
    await(s, ERL_DRV_WRITE, false);
    fail_requests(s, code);
}

static void timeout(ErlDrvData data)
{
    struct Socket *s = (struct Socket *)data;
    int64_t now = steady_now();
    if (s->send_due && s->send_due <= now) {
        s->send_due = 0;
        release_sender(s, TOO_LATE);
        if (s->times_out_for_good) {
            bool stays = s->active == PASSIVE;
            send_error(s, EPIPE);
            if (stays) s->tells_receiver = false;
            return;
        }
    }
    for (struct Request *r = s->first, *next; r; r = next) {
        next = r->next;
        if (r->due && r->due <= now) fail_request(s, r, TOO_LATE);
    }
    nobody_waits(s);
    set_alarm(s);
}

static void process_exit(ErlDrvData data, ErlDrvMonitor *seen)
{
    struct Socket *s = (struct Socket *)data;
    for (struct Request **at = &s->first; *at; at = &(*at)->next) {
        struct Request *r = *at;
        if (!r->watched || driver_compare_monitors(&r->seen, seen)) continue;
        *at = r->next;
        if (s->last == &r->next) s->last = at;
        free(r);
        break;
    }
    if (!s->first && s->state & ACCEPTS) s->state &= ~(unsigned)ACCEPTS, await(s, ERL_DRV_READ, false);
    set_alarm(s);
}
/* The port has been closed, and what is in the queue has yet to be written. */
static void flush(ErlDrvData data)
{
    struct Socket *s = (struct Socket *)data;
    struct linger l = {0, 0};
    socklen_t size = sizeof l;
    /* To linger for no time at all means that what is left is lost. */
    bool drops = s->fd >= 0 && !getsockopt(s->fd, SOL_SOCKET, SO_LINGER, &l, &size) && l.l_onoff && !l.l_linger;
    if (drops || !(s->selected & ERL_DRV_WRITE)) clear_output(s);
}

static ErlDrvEntry streams = {
    .start = start_tcp, .stop = stop, .ready_input = ready_input, .ready_output = ready_output, .driver_name = "tcp_inet", .control = control, .timeout = timeout,
    .outputv = send_stream, .flush = flush, .extended_marker = EXTENDED_MARKER, .major_version = DRIVER_MAJOR, .minor_version = DRIVER_MINOR,
    .driver_flags = ERL_DRV_FLAG_USE_PORT_LOCKING | ERL_DRV_FLAG_SOFT_BUSY, .process_exit = process_exit, .stop_select = let_go,
};
static ErlDrvEntry datagrams = {
    .start = start_udp, .stop = stop, .ready_input = ready_input, .driver_name = "udp_inet", .control = control, .timeout = timeout, .outputv = send_datagram,
    .extended_marker = EXTENDED_MARKER, .major_version = DRIVER_MAJOR, .minor_version = DRIVER_MINOR, .driver_flags = ERL_DRV_FLAG_USE_PORT_LOCKING,
    .stop_select = let_go,
};
const struct OwnDriver own_streams = {&streams, NULL}, own_datagrams = {&datagrams, NULL};
