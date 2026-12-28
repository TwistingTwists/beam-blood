/* Linux half of prim_socket, included by socket_module.c after the resource helpers.
 * No link dependency on lksctp. OTP 29 uses its multi-address and peeloff API. */
#include <dlfcn.h>

static struct {
    __typeof__(&sctp_bindx) bindx;
    __typeof__(&sctp_connectx) connectx;
    __typeof__(&sctp_peeloff) peeloff;
    __typeof__(&sctp_getladdrs) getladdrs;
    __typeof__(&sctp_getpaddrs) getpaddrs;
    __typeof__(&sctp_freeladdrs) freeladdrs;
    __typeof__(&sctp_freepaddrs) freepaddrs;
} sctp;

/* The library supplies the multi-address API, not kernel SCTP itself.
 * Report a failed load at prim_socket initialization, before guest output. */
static void sctp_load_warning(const char *library)
{
    struct timespec now;
    struct tm local;
    char stamp[64];
    if (clock_gettime(CLOCK_REALTIME, &now) || !localtime_r(&now.tv_sec, &local)
        || !strftime(stamp, sizeof stamp, "%d-%b-%Y::%T", &local)) return;
    fprintf(stdout, "=ESOCK WARNING MSG==== %s.%06ld ===\r\r\n[UNIX-ESSIO] Failed open sctp dynamic library: %s\r\r\n",
            stamp, now.tv_nsec / 1000, library);
    fflush(stdout);
}

static bool load_sctp(void)
{
    int fd = socket(AF_INET, SOCK_SEQPACKET | SOCK_CLOEXEC, IPPROTO_SCTP);
    if (fd < 0) return false;
    close(fd);
    if (interface_minor() < 18) return true;
    static void *handle;
    const char *library = "libsctp.so.1";
    if (!handle) handle = dlopen(library, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        if (sctp_build < 0) return false;
        sctp_load_warning(library);
        return true;
    }
#define LOAD_SCTP(f) if (!(sctp.f = dlsym(handle, "sctp_" #f))) return false
    LOAD_SCTP(bindx);
    LOAD_SCTP(connectx);
    LOAD_SCTP(peeloff);
    LOAD_SCTP(getladdrs);
    LOAD_SCTP(getpaddrs);
    LOAD_SCTP(freeladdrs);
    LOAD_SCTP(freepaddrs);
#undef LOAD_SCTP
    return true;
}

static ERL_NIF_TERM sctp_backend(ErlNifEnv *env)
{
    static const char *const keys[] = {"bindx", "connectx", "peeloff", "getladdrs", "freeladdrs", "getpaddrs", "freepaddrs"};
    ERL_NIF_TERM values[COUNT(keys)];
    for (size_t i = 0; i < COUNT(keys); i++) values[i] = truth(env, sctp.bindx != NULL);
    return MAP(env, keys, values);
}

static bool sctp_address(ErlNifEnv *env, ERL_NIF_TERM t, struct Address *addr)
{
    return read_address(env, t, addr) && ((addr->at.any.sa_family == AF_INET && addr->size == sizeof(struct sockaddr_in))
        || (addr->at.any.sa_family == AF_INET6 && addr->size == sizeof(struct sockaddr_in6)));
}

/* lksctp takes consecutive sockaddr_in and sockaddr_in6, with no intervening padding. */
static ERL_NIF_TERM sctp_addresses(ErlNifEnv *env, ERL_NIF_TERM list, struct sockaddr **addresses, int *length, bool bind)
{
    unsigned n;
    if (!enif_get_list_length(env, list, &n) || n > INT_MAX / sizeof(struct sockaddr_in6)) return badarg(env);
    if (!n) return invalid(env, "sockaddr");
    char *data = calloc(n, sizeof(struct sockaddr_in6));
    if (!data) return posix(env, ENOMEM);
    size_t used = 0;
    for (unsigned i = 0; i < n; i++) {
        ERL_NIF_TERM t;
        struct Address addr = {0};
        if (!enif_get_list_cell(env, list, &t, &list) || !sctp_address(env, t, &addr)) {
            free(data);
            return bind ? pair(env, name(env, "invalid"), pair(env, name(env, "sockaddr"), enif_make_uint(env, i + 1))) : invalid(env, "sockaddr");
        }
        memcpy(data + used, &addr.at, addr.size);
        used += addr.size;
    }
    *addresses = (struct sockaddr *)data;
    *length = (int)n;
    return NOTHING;
}

ENTRY(bind_many)
{
    if (!have_sctp || (!sctp.bindx && !enif_is_empty_list(env, a[1]))) return enif_raise_exception(env, name(env, "notsup"));
    int mode = a[2] == name(env, "add") ? SCTP_BINDX_ADD_ADDR : a[2] == name(env, "remove") ? SCTP_BINDX_REM_ADDR : 0;
    if (!mode) return invalid(env, "action");
    OPEN(s);
    struct sockaddr *addresses = NULL;
    int n;
    ERL_NIF_TERM why = sctp_addresses(env, a[1], &addresses, &n, true);
    if (!addresses) return unlock(s, why);
    int code = sctp.bindx(s->fd, addresses, n, mode) ? errno : 0;
    free(addresses);
    if (!code) s->reading |= BOUND;
    return unlock(s, done(env, code));
}

static ERL_NIF_TERM sctp_names(ErlNifEnv *env, const ERL_NIF_TERM a[], bool peer)
{
    if (!have_sctp || !sctp.getladdrs) return enif_raise_exception(env, name(env, "notsup"));
    int count = 2, id;
    ERL_NIF_TERM why;
    if (!read_int(env, a[1], &id, &why)) return why;
    SOCKET(s);
    if (s->reading & CLOSING) return unlock(s, posix(env, EBADF));
    struct sockaddr *first = NULL;
    int n = (peer ? sctp.getpaddrs : sctp.getladdrs)(s->fd, id, &first);
    if (n < 0) return unlock(s, posix(env, errno));
    ERL_NIF_TERM list = enif_make_list_from_array(env, NULL, 0);
    struct sockaddr *at = first;
    for (int i = 0; i < n; i++) {
        size_t size = at->sa_family == AF_INET ? sizeof(struct sockaddr_in) : sizeof(struct sockaddr_in6);
        list = enif_make_list_cell(env, write_address(env, at, size), list);
        at = (struct sockaddr *)((char *)at + size);
    }
    if (first) (peer ? sctp.freepaddrs : sctp.freeladdrs)(first);
    return unlock(s, ok(env, list_back(env, list)));
}

ENTRY(local_names) { (void)count; return sctp_names(env, a, false); }
ENTRY(peer_names) { (void)count; return sctp_names(env, a, true); }

ENTRY(peel)
{
    if (!have_sctp || !sctp.peeloff) return enif_raise_exception(env, name(env, "notsup"));
    int id;
    ERL_NIF_TERM why;
    if (!read_int(env, a[1], &id, &why)) return why;
    OPEN(s);
    if (s->protocol != IPPROTO_SCTP) return unlock(s, badarg(env));
    int fd = sctp.peeloff(s->fd, id);
    if (fd < 0) return unlock(s, posix(env, errno));
    struct Socket child = fresh(env, fd, s->domain, SOCK_STREAM, s->protocol, NOTHING);
    child.reading = child.writing = CONNECTED;
    return unlock(s, new_socket(env, child));
}

/* An option with no implementation is still in the release's name table.
 * Linux SCTP_RTOINFO is zero. OTP publishes that number but rejects it on
 * the named option path. Native requests still go straight to the kernel. */
static const struct {
    const char *old_name, *new_name;
    int old_number, new_number;
} sctp_options[] = {
    {"adaption_layer", "adaptation_layer", -1, SCTP_ADAPTATION_LAYER},
    {"associnfo", "associnfo", SCTP_ASSOCINFO, SCTP_ASSOCINFO},
    {"auth_active_key", "auth_active_key", -1, -1}, {"auth_chunk", "auth_chunk", -1, -1},
    {"auth_delete_key", "auth_delete_key", -1, -1}, {"auth_key", "auth_key", -1, -1},
    {"autoclose", "autoclose", SCTP_AUTOCLOSE, SCTP_AUTOCLOSE}, {"context", "context", -1, -1},
    {"default_send_params", "default_send_param", -1, SCTP_DEFAULT_SEND_PARAM},
    {"delayed_ack_time", "delayed_ack_time", -1, -1},
    {"disable_fragments", "disable_fragments", SCTP_DISABLE_FRAGMENTS, SCTP_DISABLE_FRAGMENTS},
    {"events", "events", SCTP_EVENTS, SCTP_EVENTS}, {"explicit_eor", "explicit_eor", -1, -1},
    {"fragment_interleave", "fragment_interleave", -1, -1}, {NULL, "get_assoc_stats", -1, SCTP_GET_ASSOC_STATS},
    {"get_peer_addr_info", "get_peer_addr_info", -1, SCTP_GET_PEER_ADDR_INFO}, {"hmac_ident", "hmac_ident", -1, -1},
    {"i_want_mapped_v4_addr", "i_want_mapped_v4_addr", -1, SCTP_I_WANT_MAPPED_V4_ADDR},
    {"initmsg", "initmsg", SCTP_INITMSG, SCTP_INITMSG}, {"local_auth_chunks", "local_auth_chunks", -1, -1},
    {"maxburst", "maxburst", -1, -1}, {"maxseg", "maxseg", SCTP_MAXSEG, SCTP_MAXSEG},
    {"nodelay", "nodelay", SCTP_NODELAY, SCTP_NODELAY}, {"partial_delivery_point", "partial_delivery", -1, -1},
    {"peer_addr_params", "peer_addr_params", -1, -1}, {"peer_auth_chunks", "peer_auth_chunks", -1, -1},
    {"primary_addr", "primary_addr", -1, SCTP_PRIMARY_ADDR}, {"reset_streams", "reset_streams", -1, -1},
    {"rtoinfo", "rtoinfo", SCTP_RTOINFO, SCTP_RTOINFO}, {"set_peer_primary_addr", "set_peer_primary_addr", -1, SCTP_SET_PEER_PRIMARY_ADDR},
    {"status", "status", -1, SCTP_STATUS}, {"use_ext_recvinfo", "use_ext_recvinfo", -1, -1},
};

static int sctp_number(size_t i) { return interface_minor() < 18 ? sctp_options[i].old_number : sctp_options[i].new_number; }
static bool known_sctp(int number)
{
    if (number > 0)
        for (size_t i = 0; i < COUNT(sctp_options); i++) if (sctp_number(i) == number) return true;
    return false;
}

static ERL_NIF_TERM write_sctp_options(ErlNifEnv *env)
{
    ERL_NIF_TERM list = enif_make_list_from_array(env, NULL, 0);
    for (size_t i = COUNT(sctp_options); i-- > 0;) {
        const char *key = interface_minor() < 18 ? sctp_options[i].old_name : sctp_options[i].new_name;
        if (!key) continue;
        int number = sctp_number(i);
        ERL_NIF_TERM t = name(env, key);
        list = enif_make_list_cell(env, number < 0 ? t : pair(env, t, enif_make_int(env, number)), list);
    }
    ERL_NIF_TERM three[] = {name(env, "sctp"), enif_make_int(env, IPPROTO_SCTP), list};
    return enif_make_tuple_from_array(env, three, 3);
}

static const struct Flag sctp_flags[] = {
    {"unordered", SCTP_UNORDERED}, {"addr_over", SCTP_ADDR_OVER}, {"abort", SCTP_ABORT}, {"eof", SCTP_EOF},
};

static bool sctp_uint(ErlNifEnv *env, ERL_NIF_TERM map, const char *key, unsigned *out, bool optional)
{
    ERL_NIF_TERM t;
    if (!map_part(env, map, key, &t)) return optional;
    return enif_get_uint(env, t, out);
}

static bool sctp_id(ErlNifEnv *env, ERL_NIF_TERM map, sctp_assoc_t *id)
{
    ERL_NIF_TERM t;
    return map_part(env, map, "assoc_id", &t) && enif_get_int(env, t, id);
}

/* A sendmsg control and the default send option have different mandatory
 * fields. Only the control converts the protocol identifier to network order. */
static bool read_sndrcv(ErlNifEnv *env, ERL_NIF_TERM map, struct sctp_sndrcvinfo *v, bool control)
{
    unsigned stream;
    ERL_NIF_TERM flags, flag;
    if (!sctp_uint(env, map, "stream", &stream, false) || !sctp_uint(env, map, "ppid", &v->sinfo_ppid, control)
        || !sctp_uint(env, map, "context", &v->sinfo_context, control) || !sctp_uint(env, map, "time_to_live", &v->sinfo_timetolive, control)) return false;
    v->sinfo_stream = (uint16_t)stream;
    if (control) {
        if (!sctp_id(env, map, &v->sinfo_assoc_id)) return false;
        v->sinfo_ppid = htonl(v->sinfo_ppid);
    } else if (map_part(env, map, "assoc_id", &flag) && !enif_get_int(env, flag, &v->sinfo_assoc_id)) return false;
    if (!map_part(env, map, "flags", &flags)) return control;
    while (enif_get_list_cell(env, flags, &flag, &flags)) {
        size_t i = 0;
        while (i < COUNT(sctp_flags) && flag != name(env, sctp_flags[i].name)) i++;
        if (i == COUNT(sctp_flags)) {
            if (control) continue;
            return false;
        }
        v->sinfo_flags |= (uint16_t)sctp_flags[i].number;
    }
    return enif_is_empty_list(env, flags);
}

static ERL_NIF_TERM write_sndrcv(ErlNifEnv *env, const struct sctp_sndrcvinfo *v, bool control)
{
    /* OTP 29 leaves the unordered bit in the raw ancillary data only. */
    unsigned flags = control ? v->sinfo_flags & ~(unsigned)SCTP_UNORDERED : v->sinfo_flags;
    static const char *const keys[] = {"stream", "ssn", "flags", "ppid", "context", "time_to_live", "tsn", "cum_tsn", "assoc_id", "$esock_name"};
    ERL_NIF_TERM values[] = {
        enif_make_uint(env, v->sinfo_stream), enif_make_uint(env, v->sinfo_ssn),
        write_flags(env, sctp_flags, COUNT(sctp_flags), flags, false),
        enif_make_uint(env, v->sinfo_ppid), enif_make_uint(env, v->sinfo_context), enif_make_uint(env, v->sinfo_timetolive),
        enif_make_uint(env, v->sinfo_tsn), enif_make_uint(env, v->sinfo_cumtsn), enif_make_int(env, v->sinfo_assoc_id),
        name(env, control ? "sctp_sndrcvinfo" : "sctp_send_recv_info"),
    };
    return MAP(env, keys, values);
}

static bool sctp_events(ErlNifEnv *env, ERL_NIF_TERM map, struct sctp_event_subscribe *e)
{
    if (!enif_is_map(env, map)) return false;
    static const char *const keys[] = {"data_io", "association", "address", "send_failure", "peer_error", "shutdown", "partial_delivery",
        "adaptation_layer", "authentication", "sender_dry", "stream_reset", "assoc_reset", "stream_change"};
    unsigned char *fields[] = {
        &e->sctp_data_io_event, &e->sctp_association_event, &e->sctp_address_event, &e->sctp_send_failure_event,
        &e->sctp_peer_error_event, &e->sctp_shutdown_event, &e->sctp_partial_delivery_event, &e->sctp_adaptation_layer_event,
        &e->sctp_authentication_event, &e->sctp_sender_dry_event, &e->sctp_stream_reset_event, &e->sctp_assoc_reset_event, &e->sctp_stream_change_event,
    };
    bool old = interface_minor() < 18;
    for (size_t i = 0; i < (old ? 10 : COUNT(keys)); i++) {
        ERL_NIF_TERM t;
        bool on = i < 7;
        if (map_part(env, map, keys[i], &t) ? !read_truth(env, t, &on) : old) return false;
        *fields[i] = on;
    }
    return true;
}

static ERL_NIF_TERM set_sctp(ErlNifEnv *env, struct Socket *s, int number, ERL_NIF_TERM t)
{
    if (!known_sctp(number)) return invalid(env, "socket_option");
    bool b;
    int n;
    unsigned x, y, z, w;
    switch (number) {
    case SCTP_NODELAY: case SCTP_DISABLE_FRAGMENTS: case SCTP_I_WANT_MAPPED_V4_ADDR:
        if (!read_truth(env, t, &b)) break;
        n = b;
        return set(env, s, IPPROTO_SCTP, number, &n, sizeof n);
    case SCTP_AUTOCLOSE: case SCTP_MAXSEG:
        if (!enif_get_int(env, t, &n)) break;
        return set(env, s, IPPROTO_SCTP, number, &n, sizeof n);
    case SCTP_INITMSG: {
        if (!sctp_uint(env, t, "num_outstreams", &x, false) || !sctp_uint(env, t, "max_instreams", &y, false)
            || !sctp_uint(env, t, "max_attempts", &z, false) || !sctp_uint(env, t, "max_init_timeo", &w, false)) break;
        struct sctp_initmsg v = {(uint16_t)x, (uint16_t)y, (uint16_t)z, (uint16_t)w};
        return set(env, s, IPPROTO_SCTP, number, &v, sizeof v);
    }
    case SCTP_ASSOCINFO: {
        struct sctp_assocparams v = {0};
        if (!sctp_id(env, t, &v.sasoc_assoc_id) || !sctp_uint(env, t, "asocmaxrxt", &x, false)
            || !sctp_uint(env, t, "number_peer_destinations", &y, false) || !sctp_uint(env, t, "local_rwnd", &v.sasoc_local_rwnd, false)
            || !sctp_uint(env, t, "peer_rwnd", &v.sasoc_peer_rwnd, false) || !sctp_uint(env, t, "cookie_life", &v.sasoc_cookie_life, false)) break;
        v.sasoc_asocmaxrxt = (uint16_t)x;
        v.sasoc_number_peer_destinations = (uint16_t)y;
        return set(env, s, IPPROTO_SCTP, number, &v, sizeof v);
    }
    case SCTP_EVENTS: {
        struct sctp_event_subscribe v = {0};
        if (!sctp_events(env, t, &v)) break;
        return set(env, s, IPPROTO_SCTP, number, &v, sizeof v);
    }
    case SCTP_ADAPTATION_LAYER: {
        struct sctp_setadaptation v = {0};
        if (!sctp_uint(env, t, "indication", &v.ssb_adaptation_ind, false)) break;
        return set(env, s, IPPROTO_SCTP, number, &v, sizeof v);
    }
    case SCTP_DEFAULT_SEND_PARAM: {
        struct sctp_sndrcvinfo v;
        memset(&v, 0, sizeof v);
        if (!read_sndrcv(env, t, &v, false)) break;
        return set(env, s, IPPROTO_SCTP, number, &v, sizeof v);
    }
    case SCTP_PRIMARY_ADDR: case SCTP_SET_PEER_PRIMARY_ADDR: {
        sctp_assoc_t id;
        struct Address addr;
        ERL_NIF_TERM a;
        if (!sctp_id(env, t, &id) || !map_part(env, t, "addr", &a) || !sctp_address(env, a, &addr)) break;
        if (number == SCTP_PRIMARY_ADDR) {
            struct sctp_prim v = {.ssp_assoc_id = id, .ssp_addr = addr.at.room};
            return set(env, s, IPPROTO_SCTP, number, &v, sizeof v);
        }
        struct sctp_setpeerprim v = {.sspp_assoc_id = id, .sspp_addr = addr.at.room};
        return set(env, s, IPPROTO_SCTP, number, &v, sizeof v);
    }
    default: return invalid(env, "socket_option");
    }
    return invalid(env, "value");
}

static ERL_NIF_TERM sctp_state(ErlNifEnv *env, int state, const char *const *states, size_t n)
{
    return state >= 0 && (size_t)state < n ? name(env, states[state]) : enif_make_int(env, state);
}

static ERL_NIF_TERM sctp_addr(ErlNifEnv *env, struct sockaddr_storage addr)
{
    return write_address(env, (const struct sockaddr *)&addr, addr.ss_family == AF_INET ? sizeof(struct sockaddr_in) : sizeof(struct sockaddr_in6));
}

static ERL_NIF_TERM peer_info(ErlNifEnv *env, const struct sctp_paddrinfo *v)
{
    static const char *const states[] = {"inactive", "potentially_failed", "active", "unconfirmed"};
    static const char *const keys[] = {"assoc_id", "address", "state", "cwnd", "srtt", "rto", "mtu", "$esock_name"};
    ERL_NIF_TERM values[] = {
        enif_make_int(env, v->spinfo_assoc_id), sctp_addr(env, v->spinfo_address),
        v->spinfo_state == SCTP_UNKNOWN ? name(env, "unknown") : sctp_state(env, v->spinfo_state, states, COUNT(states)),
        enif_make_uint(env, v->spinfo_cwnd), enif_make_uint(env, v->spinfo_srtt), enif_make_uint(env, v->spinfo_rto),
        enif_make_uint(env, v->spinfo_mtu), name(env, "sctp_paddrinfo"),
    };
    return MAP(env, keys, values);
}

static ERL_NIF_TERM assoc_stats(ErlNifEnv *env, const struct sctp_assoc_stats *v)
{
    static const char *const keys[] = {"assoc_id", "max_rto_addr", "max_rto", "in_sacks", "out_sacks", "out_packets", "in_packets",
        "rtx_chunks", "out_of_seq_tsns", "in_dup_chunks", "gap_ack_recv", "out_unordered_chunks", "in_unordered_chunks",
        "out_ordered_chunks", "in_ordered_chunks", "out_ctrl_chunks", "in_ctrl_chunks", "$esock_name"};
    ERL_NIF_TERM values[] = {
        enif_make_int(env, v->sas_assoc_id), sctp_addr(env, v->sas_obs_rto_ipaddr), enif_make_uint64(env, v->sas_maxrto),
        enif_make_uint64(env, v->sas_isacks), enif_make_uint64(env, v->sas_osacks), enif_make_uint64(env, v->sas_opackets),
        enif_make_uint64(env, v->sas_ipackets), enif_make_uint64(env, v->sas_rtxchunks), enif_make_uint64(env, v->sas_outofseqtsns),
        enif_make_uint64(env, v->sas_idupchunks), enif_make_uint64(env, v->sas_gapcnt), enif_make_uint64(env, v->sas_ouodchunks),
        enif_make_uint64(env, v->sas_iuodchunks), enif_make_uint64(env, v->sas_oodchunks), enif_make_uint64(env, v->sas_iodchunks),
        enif_make_uint64(env, v->sas_octrlchunks), enif_make_uint64(env, v->sas_ictrlchunks), name(env, "sctp_assoc_stats"),
    };
    return MAP(env, keys, values);
}

static ERL_NIF_TERM get_sctp(ErlNifEnv *env, struct Socket *s, int number, ERL_NIF_TERM input)
{
    if (!known_sctp(number)) return invalid(env, "socket_option");
    union {
        int n;
        struct sctp_initmsg init;
        struct sctp_assocparams assoc;
        struct sctp_setadaptation adaptation;
        struct sctp_sndrcvinfo snd;
        struct sctp_status status;
        struct sctp_paddrinfo peer;
        struct sctp_assoc_stats stats;
    } v;
    memset(&v, 0, sizeof v);
    socklen_t size;
    switch (number) {
    case SCTP_NODELAY: case SCTP_DISABLE_FRAGMENTS: case SCTP_MAXSEG: case SCTP_AUTOCLOSE: size = sizeof v.n; break;
    case SCTP_INITMSG: size = sizeof v.init; break;
    case SCTP_ASSOCINFO: size = sizeof v.assoc; break;
    case SCTP_ADAPTATION_LAYER: size = sizeof v.adaptation; break;
    case SCTP_DEFAULT_SEND_PARAM: size = sizeof v.snd; break;
    case SCTP_GET_ASSOC_STATS: size = sizeof v.stats; break;
    case SCTP_STATUS:
        if (input && !sctp_id(env, input, &v.status.sstat_assoc_id)) return badarg(env);
        size = sizeof v.status;
        break;
    case SCTP_GET_PEER_ADDR_INFO: {
        ERL_NIF_TERM a;
        struct Address addr;
        if (!input || !sctp_id(env, input, &v.peer.spinfo_assoc_id) || !map_part(env, input, "addr", &a) || !sctp_address(env, a, &addr)) return badarg(env);
        v.peer.spinfo_address = addr.at.room;
        size = sizeof v.peer;
        break;
    }
    default: return invalid(env, "socket_option");
    }
    socklen_t length = size;
    if (getsockopt(s->fd, IPPROTO_SCTP, number, &v, &length)) return posix(env, errno);
    if (length != size) return posix(env, EMSGSIZE);
    switch (number) {
    case SCTP_NODELAY: case SCTP_DISABLE_FRAGMENTS: return ok(env, truth(env, v.n));
    case SCTP_MAXSEG: case SCTP_AUTOCLOSE: return ok(env, enif_make_int(env, v.n));
    case SCTP_INITMSG: {
        static const char *const keys[] = {"num_outstreams", "max_instreams", "max_attempts", "max_init_timeo"};
        ERL_NIF_TERM values[] = {enif_make_uint(env, v.init.sinit_num_ostreams), enif_make_uint(env, v.init.sinit_max_instreams),
            enif_make_uint(env, v.init.sinit_max_attempts), enif_make_uint(env, v.init.sinit_max_init_timeo)};
        return ok(env, MAP(env, keys, values));
    }
    case SCTP_ASSOCINFO: {
        static const char *const keys[] = {"assoc_id", "asocmaxrxt", "number_peer_destinations", "peer_rwnd", "local_rwnd", "cookie_life", "$esock_name"};
        ERL_NIF_TERM values[] = {enif_make_int(env, v.assoc.sasoc_assoc_id), enif_make_uint(env, v.assoc.sasoc_asocmaxrxt),
            enif_make_uint(env, v.assoc.sasoc_number_peer_destinations), enif_make_uint(env, v.assoc.sasoc_peer_rwnd),
            enif_make_uint(env, v.assoc.sasoc_local_rwnd), enif_make_uint(env, v.assoc.sasoc_cookie_life), name(env, "sctp_associnfo")};
        return ok(env, make_map(env, keys, values, COUNT(keys) - (interface_minor() < 18)));
    }
    case SCTP_ADAPTATION_LAYER: {
        ERL_NIF_TERM values[] = {enif_make_uint(env, v.adaptation.ssb_adaptation_ind), name(env, "sctp_adaptation_layer")};
        return ok(env, MAP(env, ((const char *const[]){"indication", "$esock_name"}), values));
    }
    case SCTP_DEFAULT_SEND_PARAM: return ok(env, write_sndrcv(env, &v.snd, false));
    case SCTP_GET_PEER_ADDR_INFO: return ok(env, peer_info(env, &v.peer));
    case SCTP_GET_ASSOC_STATS: return ok(env, assoc_stats(env, &v.stats));
    case SCTP_STATUS: {
        static const char *const states[] = {"empty", "closed", "cookie_wait", "cookie_echoed", "established", "shutdown_pending",
            "shutdown_sent", "shutdown_received", "shutdown_ack_sent"};
        static const char *const keys[] = {"assoc_id", "state", "rwnd", "unacked_data", "pending_data", "in_streams", "out_streams",
            "fragmentation_point", "primary", "$esock_name"};
        ERL_NIF_TERM values[] = {enif_make_int(env, v.status.sstat_assoc_id), sctp_state(env, v.status.sstat_state, states, COUNT(states)),
            enif_make_uint(env, v.status.sstat_rwnd), enif_make_uint(env, v.status.sstat_unackdata), enif_make_uint(env, v.status.sstat_penddata),
            enif_make_uint(env, v.status.sstat_instrms), enif_make_uint(env, v.status.sstat_outstrms), enif_make_uint(env, v.status.sstat_fragmentation_point),
            peer_info(env, &v.status.sstat_primary), name(env, "sctp_status")};
        return ok(env, MAP(env, keys, values));
    }
    default: return invalid(env, "socket_option");
    }
}

/* Notifications share the data buffer. Never read past a short receive,
 * even when the header gives the size of the whole event. */
static ERL_NIF_TERM sctp_notification_map(ErlNifEnv *env, const unsigned char *data, size_t size)
{
    union sctp_notification n = {0};
    if (size < sizeof n.sn_header) return NOTHING;
    memcpy(&n, data, size < sizeof n ? size : sizeof n);
    if (n.sn_header.sn_length > size || n.sn_header.sn_length < sizeof n.sn_header) return NOTHING;
    size = n.sn_header.sn_length;
    const char *keys[8] = {"$esock_name", "type", "flags", "assoc_id"};
    ERL_NIF_TERM values[8] = {name(env, "sctp_notification"), enif_make_uint(env, n.sn_header.sn_type), enif_make_uint(env, n.sn_header.sn_flags)};
    size_t used = 3;
#define EVENT(member, type, id) do { \
    if (size < sizeof n.member) return NOTHING; \
    values[1] = name(env, type); values[3] = enif_make_int(env, n.member.id); used = 4; \
} while (0)
#define FIELD(key, value) do { keys[used] = key; values[used++] = (value); } while (0)
    static const struct Flag reset[] = {{"incoming_ssn", SCTP_STREAM_RESET_INCOMING_SSN}, {"outgoing_ssn", SCTP_STREAM_RESET_OUTGOING_SSN},
        {"denied", SCTP_STREAM_RESET_DENIED}, {"failed", SCTP_STREAM_RESET_FAILED}};
    static const struct Flag change[] = {{"denied", SCTP_ASSOC_CHANGE_DENIED}, {"failed", SCTP_ASSOC_CHANGE_FAILED}};
    switch (n.sn_header.sn_type) {
    case SCTP_ASSOC_CHANGE: {
        static const char *const states[] = {"comm_up", "comm_lost", "restart", "shutdown_comp", "cant_str_assoc"};
        EVENT(sn_assoc_change, "assoc_change", sac_assoc_id);
        FIELD("state", sctp_state(env, n.sn_assoc_change.sac_state, states, COUNT(states)));
        FIELD("error", enif_make_uint(env, n.sn_assoc_change.sac_error));
        FIELD("outbound_streams", enif_make_uint(env, n.sn_assoc_change.sac_outbound_streams));
        FIELD("inbound_streams", enif_make_uint(env, n.sn_assoc_change.sac_inbound_streams));
        break;
    }
    case SCTP_PEER_ADDR_CHANGE: {
        static const char *const states[] = {"addr_available", "addr_unreachable", "addr_removed", "addr_added", "addr_made_prim", "addr_confirmed", "addr_potentially_failed"};
        EVENT(sn_paddr_change, "peer_addr_change", spc_assoc_id);
        FIELD("state", sctp_state(env, n.sn_paddr_change.spc_state, states, COUNT(states)));
        FIELD("error", enif_make_int(env, n.sn_paddr_change.spc_error));
        FIELD("addr", sctp_addr(env, n.sn_paddr_change.spc_aaddr));
        break;
    }
    case SCTP_SHUTDOWN_EVENT:
        EVENT(sn_shutdown_event, "shutdown_event", sse_assoc_id);
        break;
    case SCTP_ADAPTATION_INDICATION:
        EVENT(sn_adaptation_event, "adaptation_event", sai_assoc_id);
        FIELD("adaptation_indication", enif_make_uint(env, n.sn_adaptation_event.sai_adaptation_ind));
        break;
    case SCTP_SENDER_DRY_EVENT:
        EVENT(sn_sender_dry_event, "sender_dry", sender_dry_assoc_id);
        break;
    case SCTP_PARTIAL_DELIVERY_EVENT:
        EVENT(sn_pdapi_event, "partial_delivery", pdapi_assoc_id);
        FIELD("indication", enif_make_uint(env, n.sn_pdapi_event.pdapi_indication));
        FIELD("stream", enif_make_uint(env, n.sn_pdapi_event.pdapi_stream));
        FIELD("seq", enif_make_uint(env, n.sn_pdapi_event.pdapi_seq));
        break;
    case SCTP_AUTHENTICATION_EVENT:
        EVENT(sn_authkey_event, "authkey", auth_assoc_id);
        FIELD("indication", enif_make_uint(env, n.sn_authkey_event.auth_indication));
        FIELD("keynumber", enif_make_uint(env, n.sn_authkey_event.auth_keynumber));
        FIELD("altkeynumber", enif_make_uint(env, n.sn_authkey_event.auth_altkeynumber));
        break;
    case SCTP_STREAM_RESET_EVENT: {
        EVENT(sn_strreset_event, "stream_reset", strreset_assoc_id);
        values[2] = write_flags(env, reset, COUNT(reset), n.sn_header.sn_flags, true);
        ERL_NIF_TERM list = enif_make_list_from_array(env, NULL, 0);
        while (size >= sizeof n.sn_strreset_event + sizeof(uint16_t)) {
            uint16_t stream;
            size -= sizeof stream;
            memcpy(&stream, data + size, sizeof stream);
            list = enif_make_list_cell(env, enif_make_uint(env, stream), list);
        }
        FIELD("streams", list);
        break;
    }
    case SCTP_ASSOC_RESET_EVENT:
        EVENT(sn_assocreset_event, "assoc_reset", assocreset_assoc_id);
        values[2] = write_flags(env, change, COUNT(change), n.sn_header.sn_flags, true);
        FIELD("local_tsn", enif_make_uint(env, n.sn_assocreset_event.assocreset_local_tsn));
        FIELD("remote_tsn", enif_make_uint(env, n.sn_assocreset_event.assocreset_remote_tsn));
        break;
    case SCTP_STREAM_CHANGE_EVENT:
        EVENT(sn_strchange_event, "stream_change", strchange_assoc_id);
        values[2] = write_flags(env, change, COUNT(change), n.sn_header.sn_flags, true);
        FIELD("inbound_streams", enif_make_uint(env, n.sn_strchange_event.strchange_instrms));
        FIELD("outbound_streams", enif_make_uint(env, n.sn_strchange_event.strchange_outstrms));
        break;
    case SCTP_REMOTE_ERROR:
        EVENT(sn_remote_error, "remote_error", sre_assoc_id);
        FIELD("error", enif_make_uint(env, ntohs(n.sn_remote_error.sre_error)));
        FIELD("remote_causes", make_bytes(env, data + sizeof n.sn_remote_error, size - sizeof n.sn_remote_error));
        break;
    case SCTP_SEND_FAILED:
        EVENT(sn_send_failed, "send_failed", ssf_assoc_id);
        FIELD("error", enif_make_uint(env, n.sn_send_failed.ssf_error));
        FIELD("info", write_sndrcv(env, &n.sn_send_failed.ssf_info, true));
        FIELD("data", make_bytes(env, data + sizeof n.sn_send_failed, size - sizeof n.sn_send_failed));
        break;
    case SCTP_SEND_FAILED_EVENT: {
        EVENT(sn_send_failed_event, "send_failed_event", ssf_assoc_id);
        const struct sctp_sndinfo *info = &n.sn_send_failed_event.ssfe_info;
        ERL_NIF_TERM parts[] = {enif_make_uint(env, info->snd_sid), enif_make_uint(env, info->snd_flags),
            enif_make_uint(env, info->snd_ppid), enif_make_uint(env, info->snd_context), enif_make_int(env, info->snd_assoc_id)};
        ERL_NIF_TERM flag = name(env, n.sn_header.sn_flags & SCTP_DATA_SENT ? "data_sent" : "data_unsent");
        values[2] = enif_make_list_from_array(env, &flag, 1);
        FIELD("error", enif_make_uint(env, n.sn_send_failed_event.ssf_error));
        FIELD("info", MAP(env, ((const char *const[]){"sid", "flags", "ppid", "context", "assoc_id"}), parts));
        FIELD("data", make_bytes(env, data + sizeof n.sn_send_failed_event, size - sizeof n.sn_send_failed_event));
        break;
    }
    }
#undef EVENT
#undef FIELD
    return make_map(env, keys, values, used);
}
