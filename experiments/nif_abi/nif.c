#include <erl_nif.h>

static ERL_NIF_TERM add(ErlNifEnv* env, int argc, const ERL_NIF_TERM argv[])
{
    long a, b;
    if (!enif_get_long(env, argv[0], &a) || !enif_get_long(env, argv[1], &b))
        return enif_make_badarg(env);
    return enif_make_long(env, a + b);
}

static ERL_NIF_TERM pair(ErlNifEnv* env, int argc, const ERL_NIF_TERM argv[])
{
    return enif_make_tuple2(env, argv[1], argv[0]);
}

static ErlNifFunc funcs[] = {{"add", 2, add}, {"pair", 2, pair}};

ERL_NIF_INIT(module, funcs, NULL, NULL, NULL, NULL)
