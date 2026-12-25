/* The native half of OTP's module `zstd`. The BEAM has it built in, so OTP's libraries expect it to be there. It is a library like
 * any other, and needs nothing of the runtime system but `erl_nif`. The compression itself is that of the system's libzstd, which
 * is looked for when the module is loaded: without one it cannot be, and says so. What each function answers was found out by
 * asking OTP. */
#include "library.h"
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

int enif_get_resource(ErlNifEnv *, ERL_NIF_TERM, ErlNifResourceType *, void **);
void *enif_alloc_resource(ErlNifResourceType *, size_t);
void enif_release_resource(void *);
int enif_keep_resource(void *);
ErlNifResourceType *enif_open_resource_type(ErlNifEnv *, const char *, const char *, ErlNifResourceDtor *, int, int *);
int enif_inspect_binary(ErlNifEnv *, ERL_NIF_TERM, ErlNifBinary *);
int enif_inspect_iolist_as_binary(ErlNifEnv *, ERL_NIF_TERM, ErlNifBinary *);
int enif_alloc_binary(size_t, ErlNifBinary *);
int enif_realloc_binary(ErlNifBinary *, size_t);
void enif_release_binary(ErlNifBinary *);
int enif_get_int(ErlNifEnv *, ERL_NIF_TERM, int *);
int enif_get_uint64(ErlNifEnv *, ERL_NIF_TERM, uint64_t *);
ERL_NIF_TERM enif_make_int(ErlNifEnv *, int);
ERL_NIF_TERM enif_make_uint(ErlNifEnv *, unsigned);
ERL_NIF_TERM enif_make_uint64(ErlNifEnv *, uint64_t);
int enif_make_map_from_arrays(ErlNifEnv *, ERL_NIF_TERM[], ERL_NIF_TERM[], size_t, ERL_NIF_TERM *);

/* ---- libzstd: the parts of its interface that have kept their form since 1.4, and are described in its zstd.h */

typedef struct { const void *src; size_t size, pos; } Input;
typedef struct { void *dst; size_t size, pos; } Output;
typedef struct {
    unsigned long long content, window;
    unsigned block, kind, head, dictionary, checksum, spare[2];
} FrameHeader;
typedef struct { size_t error; int low, high; } Bounds;
enum { CONTINUE, FLUSH, END };
enum { SESSION_ONLY = 1 };
#define UNKNOWN_SIZE (~0ull)

#define FUNCTIONS(F) \
    F(unsigned, isError, (size_t)) \
    F(const char *, getErrorName, (size_t)) \
    F(void *, createCCtx, (void)) \
    F(size_t, freeCCtx, (void *)) \
    F(size_t, CCtx_setParameter, (void *, int, int)) \
    F(size_t, CCtx_getParameter, (const void *, int, int *)) \
    F(size_t, CCtx_setPledgedSrcSize, (void *, unsigned long long)) \
    F(size_t, CCtx_loadDictionary, (void *, const void *, size_t)) \
    F(size_t, CCtx_refCDict, (void *, const void *)) \
    F(size_t, CCtx_reset, (void *, int)) \
    F(size_t, compressStream2, (void *, Output *, Input *, int)) \
    F(size_t, CStreamOutSize, (void)) \
    F(void *, createCDict, (const void *, size_t, int)) \
    F(size_t, freeCDict, (void *)) \
    F(unsigned, getDictID_fromCDict, (const void *)) \
    F(void *, createDCtx, (void)) \
    F(size_t, freeDCtx, (void *)) \
    F(size_t, DCtx_setParameter, (void *, int, int)) \
    F(size_t, DCtx_getParameter, (void *, int, int *)) \
    F(size_t, DCtx_loadDictionary, (void *, const void *, size_t)) \
    F(size_t, DCtx_refDDict, (void *, const void *)) \
    F(size_t, DCtx_reset, (void *, int)) \
    F(size_t, decompressStream, (void *, Output *, Input *)) \
    F(size_t, DStreamOutSize, (void)) \
    F(void *, createDDict, (const void *, size_t)) \
    F(size_t, freeDDict, (void *)) \
    F(unsigned, getDictID_fromDDict, (const void *)) \
    F(unsigned, getDictID_fromDict, (const void *, size_t)) \
    F(unsigned, getDictID_fromFrame, (const void *, size_t)) \
    F(size_t, getFrameHeader, (FrameHeader *, const void *, size_t))

static struct {
#define FIELD(result, name, arguments) result(*name) arguments;
    FUNCTIONS(FIELD)
} z;

static const char *const places[] = {
#ifdef __APPLE__
    "libzstd.1.dylib", "/opt/homebrew/lib/libzstd.1.dylib", "/opt/local/lib/libzstd.1.dylib",
#else
    "libzstd.so.1",
#endif
};

/* Opens libzstd. It stays open. */
static bool find(void)
{
    static void *handle;
    for (size_t i = 0; !handle && i < sizeof places / sizeof *places; i++) handle = dlopen(places[i], RTLD_NOW | RTLD_LOCAL);
    if (!handle) return false;
#define FETCH(result, name, arguments) \
    if (!(z.name = (result(*) arguments)dlsym(handle, "ZSTD_" #name))) return false;
    FUNCTIONS(FETCH)
    return true;
}

/* ---- parameters. The numbers are those of zstd.h. */

enum Kind { NUMBER, FLAG, STRATEGY };
struct Parameter { const char *name; int number; enum Kind kind; };
static const struct Parameter parameters[] = {
    {"compressionLevel", 100, NUMBER}, {"windowLog", 101, NUMBER}, {"hashLog", 102, NUMBER}, {"chainLog", 103, NUMBER}, {"searchLog", 104, NUMBER},
    {"minMatch", 105, NUMBER}, {"targetLength", 106, NUMBER}, {"strategy", 107, STRATEGY}, {"targetCBlockSize", 130, NUMBER},
    {"enableLongDistanceMatching", 160, FLAG}, {"ldmHashLog", 161, NUMBER}, {"ldmMinMatch", 162, NUMBER}, {"ldmBucketSizeLog", 163, NUMBER},
    {"ldmHashRateLog", 164, NUMBER}, {"contentSizeFlag", 200, FLAG}, {"checksumFlag", 201, FLAG}, {"dictIDFlag", 202, FLAG},
};
static const char *const strategies[] = {"default", "fast", "dfast", "greedy", "lazy", "lazy2", "btlazy2", "btopt", "btultra", "btultra2"};
enum { PARAMETERS = sizeof parameters / sizeof *parameters, STRATEGIES = sizeof strategies / sizeof *strategies, WINDOW_LOG_MAX = 100 };

/* ---- what programs hold */

struct Dictionary { void *at; };
struct Stream {
    void *at;
    ErlNifPid owner;
    struct Dictionary *dictionary;
    /* Nothing has come yet, or not since the beginning of a new frame after `reset` or an error. */
    bool fresh;
};
static ErlNifResourceType *compressing, *decompressing, *to_compress, *to_decompress;

static void forget_dictionary(struct Stream *s)
{
    if (s->dictionary) enif_release_resource(s->dictionary);
    s->dictionary = NULL;
}
static void end_stream(struct Stream *s, size_t (*free_it)(void *))
{
    if (s->at) free_it(s->at);
    s->at = NULL;
    forget_dictionary(s);
}
static void drop_compressing(ErlNifEnv *env, void *at) { (void)env, end_stream(at, z.freeCCtx); }
static void drop_decompressing(ErlNifEnv *env, void *at) { (void)env, end_stream(at, z.freeDCtx); }
static void drop_to_compress(ErlNifEnv *env, void *at) { (void)env, z.freeCDict(((struct Dictionary *)at)->at); }
static void drop_to_decompress(ErlNifEnv *env, void *at) { (void)env, z.freeDDict(((struct Dictionary *)at)->at); }

static ERL_NIF_TERM name(ErlNifEnv *env, const char *text) { return enif_make_atom(env, text); }
static ERL_NIF_TERM pair(ErlNifEnv *env, ERL_NIF_TERM a, ERL_NIF_TERM b) { return enif_make_tuple_from_array(env, (ERL_NIF_TERM[]){a, b}, 2); }
static ERL_NIF_TERM wrong(ErlNifEnv *env, const char *what, ERL_NIF_TERM t)
{
    return enif_raise_exception(env, pair(env, name(env, "badarg"), pair(env, name(env, what), t)));
}
static ERL_NIF_TERM failed(ErlNifEnv *env, size_t code)
{
    const char *text = z.getErrorName(code);
    size_t n = strlen(text);
    ERL_NIF_TERM t;
    memcpy(enif_make_new_binary(env, n, &t), text, n);
    return enif_raise_exception(env, pair(env, name(env, "zstd_error"), t));
}
static ERL_NIF_TERM ok_or(ErlNifEnv *env, size_t code) { return z.isError(code) ? failed(env, code) : name(env, "ok"); }

static ERL_NIF_TERM begin_stream(ErlNifEnv *env, ErlNifResourceType *type, void *at)
{
    if (!at) return badarg(env);
    struct Stream *s = enif_alloc_resource(type, sizeof *s);
    *s = (struct Stream){.at = at, .fresh = true};
    enif_self(env, &s->owner);
    ERL_NIF_TERM t = enif_make_resource(env, s);
    enif_release_resource(s);
    return t;
}
/* The caller's stream. Without one `*why` is the failure. */
static struct Stream *stream(ErlNifEnv *env, ERL_NIF_TERM t, ErlNifResourceType *type, ERL_NIF_TERM *why)
{
    struct Stream *s;
    ErlNifPid self;
    if (!enif_get_resource(env, t, type, (void **)&s) || !s->at) return *why = badarg(env), NULL;
    if (enif_self(env, &self)->pid != s->owner.pid) return *why = enif_raise_exception(env, name(env, "not_on_controlling_process")), NULL;
    return s;
}
#define ENTRY(f) static ERL_NIF_TERM f(ErlNifEnv *env, int count, const ERL_NIF_TERM a[])
#define STREAM(type) \
    ERL_NIF_TERM why; \
    (void)count; \
    struct Stream *s = stream(env, a[0], type, &why); \
    if (!s) return why

/* What to do with the data that comes: OTP 28 says whether it is the last, OTP 29 a number of zstd.h. */
static bool direction(ErlNifEnv *env, ERL_NIF_TERM t, int *what)
{
    if (interface_minor() >= 18) return enif_get_int(env, t, what);
    *what = t == name(env, "true") ? END : CONTINUE;
    return true;
}

/* After a failure, also of the caller, a stream begins anew. */
static ERL_NIF_TERM again_from_start(ErlNifEnv *env, struct Stream *s, size_t (*reset)(void *, int), size_t code)
{
    reset(s->at, SESSION_ONLY);
    s->fresh = true;
    return code ? failed(env, code) : badarg(env);
}
/* What to answer after a step. `more`: whether it wants to be asked again without new data. */
static ERL_NIF_TERM stepped(ErlNifEnv *env, ERL_NIF_TERM data, const Input *in, ErlNifBinary *out, size_t made, int what, bool more)
{
    if (!enif_realloc_binary(out, made)) abort();
    ERL_NIF_TERM t = enif_make_binary(env, out);
    if (in->pos < in->size) {
        ERL_NIF_TERM all[] = {name(env, "continue"), enif_make_sub_binary(env, data, in->pos, in->size - in->pos), t};
        return enif_make_tuple_from_array(env, all, 3);
    }
    return pair(env, name(env, what == CONTINUE ? "continue" : more ? "flush" : "done"), t);
}

/* ---- compressing */

ENTRY(init_compress) { (void)count, (void)a; return begin_stream(env, compressing, z.createCCtx()); }

ENTRY(compress_stream)
{
    STREAM(compressing);
    ErlNifBinary data, made;
    int what;
    if (!enif_inspect_binary(env, a[1], &data) || !direction(env, a[2], &what)) return again_from_start(env, s, z.CCtx_reset, 0);
    if (!enif_alloc_binary(z.CStreamOutSize(), &made)) abort();
    Input in = {data.data, data.size, 0};
    Output out = {made.data, made.size, 0};
    size_t left = z.compressStream2(s->at, &out, &in, what);
    if (z.isError(left)) {
        enif_release_binary(&made);
        return again_from_start(env, s, z.CCtx_reset, left);
    }
    return stepped(env, a[1], &in, &made, out.pos, what, left > 0);
}

ENTRY(compress_reset) { STREAM(compressing); return ok_or(env, z.CCtx_reset(s->at, SESSION_ONLY)); }
ENTRY(compress_close)
{
    STREAM(compressing);
    end_stream(s, z.freeCCtx);
    return name(env, "ok");
}

static const struct Parameter *parameter(ErlNifEnv *env, ERL_NIF_TERM key)
{
    if (!enif_is_atom(env, key)) return NULL;
    for (int i = 0; i < PARAMETERS; i++)
        if (key == name(env, parameters[i].name)) return &parameters[i];
    return NULL;
}
ENTRY(set_compress_parameter)
{
    STREAM(compressing);
    const struct Parameter *p = parameter(env, a[1]);
    if (!p) return wrong(env, "invalid_key", a[1]);
    int value = -1;
    switch (p->kind) {
    case NUMBER:
        if (!enif_get_int(env, a[2], &value)) return wrong(env, "invalid_value", a[2]);
        break;
    case FLAG: value = a[2] == name(env, "true") ? 1 : a[2] == name(env, "false") ? 0 : -1; break;
    case STRATEGY:
        for (int i = 0; i < STRATEGIES; i++)
            if (a[2] == name(env, strategies[i])) value = i;
    }
    if (p->kind != NUMBER && value < 0) return wrong(env, "invalid_value", a[2]);
    return ok_or(env, z.CCtx_setParameter(s->at, p->number, value));
}
ENTRY(get_compress_parameter)
{
    STREAM(compressing);
    const struct Parameter *p = parameter(env, a[1]);
    if (!p) return wrong(env, "invalid_key", a[1]);
    int value = 0;
    size_t code = z.CCtx_getParameter(s->at, p->number, &value);
    if (z.isError(code)) return failed(env, code);
    switch (p->kind) {
    case NUMBER: return enif_make_int(env, value);
    case STRATEGY: return name(env, strategies[value >= 0 && value < STRATEGIES ? value : 0]);
    /* So it is in OTP 28 and 29, whatever the flag is. */
    case FLAG: break;
    }
    return name(env, "false");
}
ENTRY(set_pledged_src_size)
{
    STREAM(compressing);
    uint64_t size;
    if (!enif_get_uint64(env, a[1], &size)) return badarg(env);
    return ok_or(env, z.CCtx_setPledgedSrcSize(s->at, size));
}

/* ---- decompressing */

ENTRY(init_decompress) { (void)count, (void)a; return begin_stream(env, decompressing, z.createDCtx()); }

ENTRY(decompress_stream)
{
    STREAM(decompressing);
    ErlNifBinary data, made;
    int what;
    if (!enif_inspect_binary(env, a[1], &data) || !direction(env, a[2], &what)) return again_from_start(env, s, z.DCtx_reset, 0);
    if (!enif_alloc_binary(z.DStreamOutSize(), &made)) abort();
    Input in = {data.data, data.size, 0};
    Output out = {made.data, made.size, 0};
    /* A step ends with its frame, and there may be more of them. */
    do {
        size_t left = z.decompressStream(s->at, &out, &in);
        if (z.isError(left)) {
            enif_release_binary(&made);
            return again_from_start(env, s, z.DCtx_reset, left);
        }
    } while (in.pos < in.size && out.pos < out.size);
    /* OTP 29 wants to be asked twice whether nothing at all is nothing. */
    bool again = s->fresh && !data.size && interface_minor() >= 18;
    s->fresh = false;
    return stepped(env, a[1], &in, &made, out.pos, what, again || out.pos == out.size);
}

ENTRY(decompress_reset)
{
    STREAM(decompressing);
    s->fresh = true;
    return ok_or(env, z.DCtx_reset(s->at, SESSION_ONLY));
}
ENTRY(decompress_close)
{
    STREAM(decompressing);
    end_stream(s, z.freeDCtx);
    return name(env, "ok");
}
ENTRY(set_decompress_parameter)
{
    STREAM(decompressing);
    int value;
    if (!enif_get_int(env, a[2], &value)) return badarg(env);
    if (a[1] != name(env, "windowLogMax")) return wrong(env, "invalid_key", a[1]);
    return ok_or(env, z.DCtx_setParameter(s->at, WINDOW_LOG_MAX, value));
}
ENTRY(get_decompress_parameter)
{
    STREAM(decompressing);
    int value = 0;
    if (a[1] != name(env, "windowLogMax")) return wrong(env, "invalid_key", a[1]);
    size_t code = z.DCtx_getParameter(s->at, WINDOW_LOG_MAX, &value);
    return z.isError(code) ? failed(env, code) : enif_make_int(env, value);
}

/* ---- dictionaries */

typedef size_t Load(void *, const void *, size_t);
typedef size_t Refer(void *, const void *);

/* A stream copies the bytes of such a dictionary. */
static ERL_NIF_TERM load_dictionary(ErlNifEnv *env, struct Stream *s, ERL_NIF_TERM t, Load *load)
{
    ErlNifBinary bytes;
    if (!enif_inspect_iolist_as_binary(env, t, &bytes)) return badarg(env);
    size_t code = load(s->at, bytes.data, bytes.size);
    if (z.isError(code)) return failed(env, code);
    forget_dictionary(s);
    return name(env, "ok");
}
/* It only refers to one that is ready, which has to stay for as long. */
static ERL_NIF_TERM refer_dictionary(ErlNifEnv *env, struct Stream *s, ERL_NIF_TERM t, ErlNifResourceType *type, Refer *refer)
{
    struct Dictionary *d;
    if (!enif_get_resource(env, t, type, (void **)&d)) return badarg(env);
    size_t code = refer(s->at, d->at);
    if (z.isError(code)) return failed(env, code);
    enif_keep_resource(d);
    forget_dictionary(s);
    s->dictionary = d;
    return name(env, "ok");
}
ENTRY(load_compress_dictionary) { STREAM(compressing); return load_dictionary(env, s, a[1], z.CCtx_loadDictionary); }
ENTRY(load_decompress_dictionary) { STREAM(decompressing); return load_dictionary(env, s, a[1], z.DCtx_loadDictionary); }
ENTRY(ref_compress_dictionary) { STREAM(compressing); return refer_dictionary(env, s, a[1], to_compress, z.CCtx_refCDict); }
ENTRY(ref_decompress_dictionary) { STREAM(decompressing); return refer_dictionary(env, s, a[1], to_decompress, z.DCtx_refDDict); }

static ERL_NIF_TERM new_dictionary(ErlNifEnv *env, ErlNifResourceType *type, void *at, const char *otherwise)
{
    /* It is an answer and no failure. */
    if (!at) return pair(env, name(env, "error"), name(env, otherwise));
    struct Dictionary *d = enif_alloc_resource(type, sizeof *d);
    d->at = at;
    ERL_NIF_TERM t = enif_make_resource(env, d);
    enif_release_resource(d);
    return t;
}
ENTRY(create_cdict)
{
    (void)count;
    ErlNifBinary bytes;
    int level;
    if (!enif_inspect_binary(env, a[0], &bytes) || !enif_get_int(env, a[1], &level)) return badarg(env);
    return new_dictionary(env, to_compress, z.createCDict(bytes.data, bytes.size, level), "invalid_compress_dict");
}
ENTRY(create_ddict)
{
    (void)count;
    ErlNifBinary bytes;
    if (!enif_inspect_binary(env, a[0], &bytes)) return badarg(env);
    return new_dictionary(env, to_decompress, z.createDDict(bytes.data, bytes.size), "invalid_decompress_dict");
}
static ERL_NIF_TERM number_of(ErlNifEnv *env, ERL_NIF_TERM t, ErlNifResourceType *type, unsigned (*number)(const void *))
{
    struct Dictionary *d;
    return enif_get_resource(env, t, type, (void **)&d) ? enif_make_uint(env, number(d->at)) : badarg(env);
}
static ERL_NIF_TERM number_in(ErlNifEnv *env, ERL_NIF_TERM t, unsigned (*number)(const void *, size_t))
{
    ErlNifBinary bytes;
    return enif_inspect_iolist_as_binary(env, t, &bytes) ? enif_make_uint(env, number(bytes.data, bytes.size)) : badarg(env);
}
ENTRY(id_of_cdict) { (void)count; return number_of(env, a[0], to_compress, z.getDictID_fromCDict); }
ENTRY(id_of_ddict) { (void)count; return number_of(env, a[0], to_decompress, z.getDictID_fromDDict); }
ENTRY(id_of_dictionary) { (void)count; return number_in(env, a[0], z.getDictID_fromDict); }
ENTRY(id_of_frame) { (void)count; return number_in(env, a[0], z.getDictID_fromFrame); }

/* ---- the head of a frame */

ENTRY(get_frame_header)
{
    (void)count;
    ErlNifBinary bytes;
    if (!enif_inspect_iolist_as_binary(env, a[0], &bytes)) return badarg(env);
    /* If the head is not whole, OTP answers with what happens to be in memory. Here that is always 0. */
    FrameHeader h = {0};
    size_t code = z.getFrameHeader(&h, bytes.data, bytes.size);
    if (z.isError(code)) return failed(env, code);
    ERL_NIF_TERM keys[] = {
        name(env, "frameContentSize"), name(env, "windowSize"), name(env, "blockSizeMax"), name(env, "frameType"), name(env, "headerSize"),
        name(env, "dictID"), name(env, "checksumFlag"),
    };
    ERL_NIF_TERM values[] = {
        h.content == UNKNOWN_SIZE ? name(env, "undefined") : enif_make_uint64(env, h.content), enif_make_uint64(env, h.window),
        enif_make_uint(env, h.block), name(env, h.kind ? "ZSTD_skippableFrame" : "ZSTD_frame"), enif_make_uint(env, h.head),
        enif_make_uint(env, h.dictionary), name(env, h.checksum ? "true" : "false"),
    };
    ERL_NIF_TERM map;
    enif_make_map_from_arrays(env, keys, values, sizeof keys / sizeof *keys, &map);
    return pair(env, name(env, "ok"), map);
}

/* ---- the library */

static bool open_types(ErlNifEnv *env)
{
    int flags = ERL_NIF_RT_CREATE | ERL_NIF_RT_TAKEOVER;
    return (compressing = enif_open_resource_type(env, NULL, "compress", drop_compressing, flags, NULL)) &&
           (decompressing = enif_open_resource_type(env, NULL, "decompress", drop_decompressing, flags, NULL)) &&
           (to_compress = enif_open_resource_type(env, NULL, "cdict", drop_to_compress, flags, NULL)) &&
           (to_decompress = enif_open_resource_type(env, NULL, "ddict", drop_to_decompress, flags, NULL));
}
static int load(ErlNifEnv *env, void **data, ERL_NIF_TERM info) { (void)data, (void)info; return open_types(env) ? 0 : 1; }
static int upgrade(ErlNifEnv *env, void **data, void **old, ERL_NIF_TERM info) { (void)data, (void)old, (void)info; return open_types(env) ? 0 : 1; }

static ErlNifFunc functions[] = {
    {"init_compress_nif", 0, init_compress, 0},
    {"load_compress_dictionary_nif", 2, load_compress_dictionary, 0},
    {"ref_compress_dictionary_nif", 2, ref_compress_dictionary, 0},
    {"set_compress_parameter_nif", 3, set_compress_parameter, 0},
    {"get_compress_parameter_nif", 2, get_compress_parameter, 0},
    {"set_pledged_src_size_nif", 2, set_pledged_src_size, 0},
    {"compress_stream_nif", 3, compress_stream, 0},
    {"compress_reset_nif", 1, compress_reset, 0},
    {"compress_close_nif", 1, compress_close, 0},
    {"init_decompress_nif", 0, init_decompress, 0},
    {"load_decompress_dictionary_nif", 2, load_decompress_dictionary, 0},
    {"ref_decompress_dictionary_nif", 2, ref_decompress_dictionary, 0},
    {"set_decompress_parameter_nif", 3, set_decompress_parameter, 0},
    {"get_decompress_parameter_nif", 2, get_decompress_parameter, 0},
    {"decompress_stream_nif", 3, decompress_stream, 0},
    {"decompress_reset_nif", 1, decompress_reset, 0},
    {"decompress_close_nif", 1, decompress_close, 0},
    {"create_cdict_nif", 2, create_cdict, 0},
    {"create_ddict_nif", 1, create_ddict, 0},
    {"getDictId_fromCDict_nif", 1, id_of_cdict, 0},
    {"getDictId_fromDDict_nif", 1, id_of_ddict, 0},
    {"getDictId_fromDict_nif", 1, id_of_dictionary, 0},
    {"getDictId_fromFrame_nif", 1, id_of_frame, 0},
    {"get_frame_header_nif", 1, get_frame_header, 0},
};
static ErlNifEntry entry = {
    .major = 2, .minor = 17, .name = "zstd", .num_of_funcs = sizeof functions / sizeof *functions, .funcs = functions, .load = load, .upgrade = upgrade,
    .vm_variant = "beam.vanilla", .options = 1, .sizeof_ErlNifResourceTypeInit = sizeof(ErlNifResourceTypeInit), .min_erts = "erts-14.0",
};
ErlNifEntry *own_zstd(void) { return find() ? &entry : NULL; }
