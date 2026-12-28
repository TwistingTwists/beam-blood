/* Resources: memory of a library that terms lead to. Their types, the processes they watch and the files they wait for. */
#include "functions.h"
#include <errno.h>
#include <stdlib.h>
#include <string.h>

/* ---- types */

static struct enif_resource_type_t *types;
static pthread_mutex_t types_lock = PTHREAD_MUTEX_INITIALIZER;

static void drop_type(struct enif_resource_type_t *t)
{
    for (struct enif_resource_type_t **at = &types; *at; at = &(*at)->next)
        if (*at == t) {
            *at = t->next;
            break;
        }
    struct Library *l = t->holds ? t->library : NULL;
    free(t->name);
    free(t);
    if (l) library_done(l);
}
void end_types(struct Library *l)
{
    for (struct enif_resource_type_t *t = types, *next; t; t = next) {
        next = t->next;
        if (t->library != l) continue;
        /* No later library may take it over. */
        t->module = 0;
        if (!t->users) drop_type(t);
    }
}

struct Opened { struct Opened *next; struct enif_resource_type_t *type; ErlNifResourceTypeInit does; bool created; };

static struct enif_resource_type_t *open_type(struct enif_environment_t *env, const char *name, ErlNifResourceTypeInit does, int flags, int *tried)
{
    struct Library *l = env->library;
    if (!l || !l->begins) return NULL;
    /* OTP looks up a resource type by its Latin-1 atom, even when takeover fails.
       Keep the existing string lookup for names beyond the atom length limit. */
    if (strlen(name) <= 255) (void)enif_make_atom(env, name);
    struct enif_resource_type_t *t = types;
    while (t && (t->module != l->module || strcmp(t->name, name) != 0)) t = t->next;
    int way = t ? ERL_NIF_RT_TAKEOVER : ERL_NIF_RT_CREATE;
    if (tried) *tried = way;
    if (!(flags & way)) return NULL;
    struct Opened *o = calloc(1, sizeof *o);
    if (!o) return NULL;
    o->does = does, o->created = !t, o->next = l->opened, l->opened = o;
    if (!t) {
        t = calloc(1, sizeof *t);
        if (!t) abort();
        t->library = l, t->module = l->module, t->name = strdup(name), t->does = does;
    }
    return o->type = t;
}
void settle_types(struct Library *l, bool worked)
{
    while (l->opened) {
        struct Opened *o = l->opened;
        struct enif_resource_type_t *t = o->type;
        l->opened = o->next;
        if (worked) {
            struct Library *before = t->holds ? t->library : NULL;
            t->library = l, t->does = o->does;
            t->holds = o->does.dtor || o->does.stop || o->does.down || o->does.dyncall;
            if (t->holds) l->users++;
            if (o->created) t->next = types, types = t;
            if (before) library_done(before);
        } else if (o->created) free(t->name), free(t);
        free(o);
    }
}
EXPORT ErlNifResourceType *enif_open_resource_type(ErlNifEnv *env, const char *module, const char *name, ErlNifResourceDtor *dtor, int flags, int *tried)
{
    (void)module;
    return open_type(env, name, (ErlNifResourceTypeInit){.dtor = dtor}, flags, tried);
}
EXPORT ErlNifResourceType *enif_open_resource_type_x(ErlNifEnv *env, const char *name, const ErlNifResourceTypeInit *does, int flags, int *tried)
{
    return open_type(env, name, (ErlNifResourceTypeInit){.dtor = does->dtor, .stop = does->stop, .down = does->down}, flags, tried);
}
EXPORT ErlNifResourceType *enif_init_resource_type(ErlNifEnv *env, const char *name, const ErlNifResourceTypeInit *does, int flags, int *tried)
{
    ErlNifResourceTypeInit all = {0};
    if (does->members >= 1) all.dtor = does->dtor;
    if (does->members >= 2) all.stop = does->stop;
    if (does->members >= 3) all.down = does->down;
    if (does->members >= 4) all.dyncall = does->dyncall;
    return open_type(env, name, all, flags, tried);
}

/* ---- which resource an entry of the engine's table is. The number of the reference tells whether it still is. */

#define PAGE 4096
struct Entry { _Atomic Word number; struct Resource *_Atomic resource; };
static struct Entry *_Atomic entries[PAGE];

static void note_entry(Word index, Word number, struct Resource *r)
{
    if (index / PAGE >= PAGE) abort();
    pthread_mutex_lock(&types_lock);
    if (!entries[index / PAGE]) {
        struct Entry *page = calloc(PAGE, sizeof *page);
        if (!page) abort();
        entries[index / PAGE] = page;
    }
    pthread_mutex_unlock(&types_lock);
    struct Entry *e = &entries[index / PAGE][index % PAGE];
    e->number = 0;
    e->resource = r;
    e->number = number;
}
static struct Resource *resource_at(ERL_NIF_TERM t)
{
    if (is_kind(t, BITS) && !(shown(t) & LITERAL)) {
        /* A binary in the memory of a resource leads there as well, but not a short part of one: OTP copies those. */
        Word start = object(beside(t, object(t)[1]))[1], first = object(t)[2] >> 4, bits = object(t)[3] >> 4;
        if (!(start & OUTSIDE)) return NULL;
        struct Question q = {.what = ASK_BLOB, .env = home(t), .a = {start & ~OUTSIDE}};
        ask(&q);
        return bits > 512 || (!first && bits == 8 * q.a[2]) ? (struct Resource *)q.a[1] : NULL;
    }
    if (!is_kind(t, REFERENCE)) return NULL;
    const Word *o = object(t);
    if (o[0] != header(REFERENCE, 2) || !(o[2] & OUTSIDE)) return NULL;
    Word index = o[2] & ~OUTSIDE;
    if (index / PAGE >= PAGE || !entries[index / PAGE]) return NULL;
    struct Entry *e = &entries[index / PAGE][index % PAGE];
    return e->number == o[1] ? e->resource : NULL;
}

/* ---- resources */

EXPORT void *enif_alloc_resource(ErlNifResourceType *type, size_t size)
{
    struct Resource *r = malloc(sizeof *r + size);
    if (!r) return NULL;
    memset(r, 0, sizeof *r);
    r->type = type;
    r->count = 1;
    r->size = size;
    pthread_mutex_lock(&types_lock);
    type->users++;
    pthread_mutex_unlock(&types_lock);
    return r->bytes;
}
EXPORT size_t enif_sizeof_resource(void *at) { return resource_of(at)->size; }
EXPORT void enif_keep_resource(void *at) { resource_of(at)->count++; }
EXPORT void enif_release_resource(void *at) { release(resource_of(at)); }

EXPORT ERL_NIF_TERM enif_make_resource(ErlNifEnv *env, void *at)
{
    struct Resource *r = resource_of(at);
    struct Question q = {.what = ASK_RESOURCE, .env = env, .a = {(Word)r, r->reference, r->entry}};
    ask(&q);
    r->reference = q.a[1];
    r->entry = q.a[2];
    if (q.a[3]) {
        /* All its terms together count once. */
        r->count++;
        note_entry(r->entry, r->reference, r);
    }
    return outer(env, q.a[0]);
}
EXPORT ERL_NIF_TERM enif_make_resource_binary(ErlNifEnv *env, void *at, const void *data, size_t size)
{
    struct Resource *r = resource_of(at);
    r->count++;
    struct Question q = {.what = ASK_NEW_BLOB, .env = env, .a = {(Word)data, size, (Word)r}};
    ask(&q);
    return outer(env, q.a[0]);
}
EXPORT int enif_get_resource(ErlNifEnv *env, ERL_NIF_TERM t, ErlNifResourceType *type, void **to)
{
    (void)env;
    struct Resource *r = resource_at(t);
    if (!r || r->type != type) return 0;
    *to = r->bytes;
    return 1;
}
EXPORT int enif_dynamic_resource_call(ErlNifEnv *env, ERL_NIF_TERM module, ERL_NIF_TERM name, ERL_NIF_TERM t, void *data)
{
    struct Resource *r = is_kind(t, REFERENCE) ? resource_at(t) : NULL;
    if (!r || !enif_is_atom(env, module) || !enif_is_atom(env, name) || !r->type->does.dyncall) return 1;
    if (r->type->module != shown(module) >> 4 || enif_make_atom(env, r->type->name) != name) return 1;
    r->type->does.dyncall(env, r->bytes, data);
    return 0;
}

/* ---- watching processes */

struct Watch { struct Watch *next, *of_resource; Word number; struct Resource *resource; ERL_NIF_TERM pid; };
#define BUCKETS 1024
static struct Watch *watches[BUCKETS];
static pthread_mutex_t watches_lock = PTHREAD_MUTEX_INITIALIZER;

/* Takes the watch out of both lists, if it is still there. */
static struct Watch *take_watch(Word number)
{
    pthread_mutex_lock(&watches_lock);
    struct Watch **at = &watches[number % BUCKETS];
    while (*at && (*at)->number != number) at = &(*at)->next;
    struct Watch *w = *at;
    if (w) {
        *at = w->next;
        struct Watch **of = &w->resource->watches;
        while (*of != w) of = &(*of)->of_resource;
        *of = w->of_resource;
    }
    pthread_mutex_unlock(&watches_lock);
    return w;
}

static ErlNifMonitor monitor_of(Word number)
{
    ErlNifMonitor m = {{0}};
    memcpy(m.data, &number, sizeof number);
    return m;
}
static Word number_of(const ErlNifMonitor *m)
{
    Word number;
    memcpy(&number, m->data, sizeof number);
    return number;
}

EXPORT int enif_monitor_process(ErlNifEnv *env, void *at, const ErlNifPid *pid, ErlNifMonitor *to)
{
    struct Resource *r = resource_of(at);
    if (!r->type->does.down) return -1;
    Word address;
    if (!address_of(pid->pid, PID, &address)) return 1;
    struct Watch *w = calloc(1, sizeof *w);
    if (!w) abort();
    w->resource = r;
    w->pid = pid->pid;
    w->number = ask4(NULL, ASK_MONITOR, address, 0, 0, 0);
    (void)env;
    if (!w->number) return free(w), 1;
    pthread_mutex_lock(&watches_lock);
    w->next = watches[w->number % BUCKETS];
    watches[w->number % BUCKETS] = w;
    w->of_resource = r->watches;
    r->watches = w;
    pthread_mutex_unlock(&watches_lock);
    if (to) *to = monitor_of(w->number);
    return 0;
}
EXPORT int enif_demonitor_process(ErlNifEnv *env, void *at, const ErlNifMonitor *m)
{
    (void)env, (void)at;
    struct Watch *w = take_watch(number_of(m));
    if (!w) return 1;
    ask4(NULL, ASK_DEMONITOR, w->number, 0, 0, 0);
    free(w);
    return 0;
}
EXPORT int enif_compare_monitors(const ErlNifMonitor *a, const ErlNifMonitor *b) { return memcmp(a, b, sizeof *a); }
EXPORT ERL_NIF_TERM enif_make_monitor_term(ErlNifEnv *env, const ErlNifMonitor *m)
{
    Word offset, *at = add_words(env, 2, &offset);
    at[0] = header(REFERENCE, 1), at[1] = number_of(m);
    return outer(env, offset << 4 | BOXED);
}

/* An environment for a function that no process has called. */
struct enif_environment_t *callback_environment(struct Library *l)
{
    struct enif_environment_t *env = enif_alloc_env();
    env->library = l;
    env->self = 0;
    return env;
}

void watch_ended(Word number, ERL_NIF_TERM pid)
{
    (void)pid;
    struct Watch *w = take_watch(number);
    if (!w) return;
    struct Resource *r = w->resource;
    ErlNifMonitor m = monitor_of(number);
    ErlNifPid who = {w->pid};
    r->count++;
    struct enif_environment_t *env = callback_environment(r->type->library);
    r->type->does.down(env, r->bytes, &who, &m);
    enif_free_env(env);
    free(w);
    release(r);
}

void release(struct Resource *r)
{
    if (--r->count > 0) return;
    r->ending = true;
    while (r->watches) {
        struct Watch *w = take_watch(r->watches->number);
        if (!w) break;
        ask4(NULL, ASK_DEMONITOR, w->number, 0, 0, 0);
        free(w);
    }
    struct enif_resource_type_t *t = r->type;
    if (t->does.dtor) {
        struct enif_environment_t *env = callback_environment(t->library);
        t->does.dtor(env, r->bytes);
        enif_free_env(env);
    }
    free(r);
    pthread_mutex_lock(&types_lock);
    bool last = --t->users == 0 && t->module == 0;
    pthread_mutex_unlock(&types_lock);
    if (last) drop_type(t);
}

int file_behind(ErlNifEnv *env, ERL_NIF_TERM t) { return (int)ask4(env, ASK_FILE, inner(env, t), 0, 0, 0) - 2; }
