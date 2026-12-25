/* A library that writes down what happens to it, for library_life.erl. It is compiled in several ways:
 * -DWITHOUT_UPGRADE, -DMORE (a function that the module does not have), -DOTHER_VERSION, -DFAILS (the call for loading fails). */
#include <erl_nif.h>
#include <stdarg.h>
#include <string.h>
#include <unistd.h>

typedef struct { int number; } Thing;
static ErlNifResourceType *things;
static char events[2000];
static void happened(const char *what) { strncat(events, what, sizeof events - strlen(events) - 1); }

static ERL_NIF_TERM who(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) { return (void)argc, (void)argv, enif_make_atom(env, "c"); }
static ERL_NIF_TERM events_so_far(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) { return (void)argc, (void)argv, enif_make_string(env, events, ERL_NIF_LATIN1); }
static ERL_NIF_TERM make(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[])
{
    (void)argc;
    Thing *t = enif_alloc_resource(things, sizeof *t);
    if (!enif_get_int(env, argv[0], &t->number)) t->number = -1;
    ERL_NIF_TERM made = enif_make_resource(env, t);
    enif_release_resource(t);
    return made;
}
static ERL_NIF_TERM get(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[])
{
    (void)argc;
    void *t;
    return enif_get_resource(env, argv[0], things, &t) ? enif_make_int(env, ((Thing *)t)->number) : enif_make_badarg(env);
}

static int formatted(char *to, size_t room, const char *how, ...)
{
    va_list all;
    va_start(all, how);
    int n = enif_vsnprintf(to, room, how, all);
    va_end(all);
    return n;
}
static int to_file(FILE *to, const char *how, ...)
{
    va_list all;
    va_start(all, how);
    int n = enif_vfprintf(to, how, all);
    va_end(all);
    return n;
}
struct Pair { ErlNifMutex *lock; ErlNifCond *moved; int turn; };
static void *other_side(void *at)
{
    struct Pair *p = at;
    enif_mutex_lock(p->lock);
    p->turn = 1;
    enif_cond_signal(p->moved);
    while (p->turn != 2) enif_cond_wait(p->moved, p->lock);
    enif_mutex_unlock(p->lock);
    return NULL;
}
/* What native.c has no use for. */
static ERL_NIF_TERM rest(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[])
{
    (void)argc;
    char text[200];
    int n = formatted(text, sizeof text, "%T|%d|%s", argv[0], 5, "x");
    ERL_NIF_TERM shown = enif_make_string(env, text, ERL_NIF_LATIN1);
    FILE *file = tmpfile();
    int printed = enif_fprintf(file, "%T %s\n", argv[0], "printed"), again = to_file(file, "%T %x\n", argv[0], 255);
    rewind(file);
    size_t size = fread(text, 1, sizeof text, file);
    fclose(file);
    ERL_NIF_TERM read = enif_make_string_len(env, text, size, ERL_NIF_LATIN1);
    struct Pair p = {enif_mutex_create("a"), enif_cond_create("b"), 0};
    ErlNifTid other;
    enif_thread_create("other", &other, other_side, &p, NULL);
    enif_mutex_lock(p.lock);
    while (p.turn != 1) enif_cond_wait(p.moved, p.lock);
    p.turn = 2;
    enif_cond_signal(p.moved);
    enif_mutex_unlock(p.lock);
    enif_thread_join(other, NULL);
    enif_cond_destroy(p.moved), enif_mutex_destroy(p.lock);
    return enif_make_tuple(env, 7, read, enif_make_int(env, n), shown, enif_make_int(env, printed), enif_make_int(env, again), enif_make_tuple(env, 0), enif_make_list(env, 3, argv[0], argv[0], enif_make_list(env, 0)));
}
static void at_the_end(void *data) { (void)data, (void)!write(1, "halting\n", 8); }
static ERL_NIF_TERM at_halt(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[])
{
    (void)argc, (void)argv;
    /* Only allowed while it is loaded. */
    return enif_make_int(env, enif_set_option(env, ERL_NIF_OPT_ON_HALT, at_the_end));
}

static ErlNifFunc functions[] = {{"who", 0, who, 0}, {"events", 0, events_so_far, 0}, {"make", 1, make, 0}, {"get", 1, get, 0}, {"rest", 1, rest, 0}, {"at_halt", 0, at_halt, 0},
#ifdef MORE
    {"more", 3, who, 0},
#endif
};

static void ends(ErlNifEnv *env, void *t) { (void)env, (void)t, happened("e"); }
static int begin(ErlNifEnv *env, ERL_NIF_TERM info)
{
    ErlNifResourceTypeInit does = {.dtor = ends};
    ErlNifResourceFlags tried;
    int code = 0;
    things = enif_open_resource_type_x(env, "thing", &does, ERL_NIF_RT_CREATE | ERL_NIF_RT_TAKEOVER, &tried);
    happened(tried == ERL_NIF_RT_CREATE ? "+" : "=");
    if (enif_is_atom(env, info)) happened(enif_set_option(env, ERL_NIF_OPT_ON_HALT, at_the_end) || enif_set_option(env, ERL_NIF_OPT_DELAY_HALT) ? "!" : "h");
    return enif_get_int(env, info, &code) ? code : 0;
}
static int load(ErlNifEnv *env, void **data, ERL_NIF_TERM info)
{
    static int own;
    happened("L");
    *data = &own;
#ifdef FAILS
    return 7;
#endif
    return begin(env, info);
}
static int upgrade(ErlNifEnv *env, void **data, void **old, ERL_NIF_TERM info)
{
    happened("U");
    *data = *old;
    return begin(env, info);
}
static void unload(ErlNifEnv *env, void *data) { (void)env, (void)data, happened("X"); }
#ifdef OTHER_VERSION
#undef ERL_NIF_MINOR_VERSION
#define ERL_NIF_MINOR_VERSION 99
#endif
#ifdef WITHOUT_UPGRADE
ERL_NIF_INIT(renewed, functions, load, NULL, NULL, unload)
#else
ERL_NIF_INIT(renewed, functions, load, NULL, upgrade, unload)
#endif
