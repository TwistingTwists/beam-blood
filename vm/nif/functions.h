/* Those functions of `erl_nif` that our own libraries use. They see the runtime system as any library does. */
#ifndef VM_NIF_FUNCTIONS_H
#define VM_NIF_FUNCTIONS_H

#include "library.h"

int enif_get_resource(ErlNifEnv *, ERL_NIF_TERM, ErlNifResourceType *, void **);
void *enif_alloc_resource(ErlNifResourceType *, size_t);
void enif_release_resource(void *);
void enif_keep_resource(void *);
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
int enif_get_uint(ErlNifEnv *, ERL_NIF_TERM, unsigned *);
int enif_get_int64(ErlNifEnv *, ERL_NIF_TERM, int64_t *);
int enif_get_string(ErlNifEnv *, ERL_NIF_TERM, char *, unsigned, int);
int enif_get_string_length(ErlNifEnv *, ERL_NIF_TERM, unsigned *, int);
int enif_get_tuple(ErlNifEnv *, ERL_NIF_TERM, int *, const ERL_NIF_TERM **);
int enif_get_list_cell(ErlNifEnv *, ERL_NIF_TERM, ERL_NIF_TERM *, ERL_NIF_TERM *);
int enif_get_list_length(ErlNifEnv *, ERL_NIF_TERM, unsigned *);
int enif_get_map_size(ErlNifEnv *, ERL_NIF_TERM, size_t *);
int enif_get_map_value(ErlNifEnv *, ERL_NIF_TERM, ERL_NIF_TERM, ERL_NIF_TERM *);
int enif_get_local_pid(ErlNifEnv *, ERL_NIF_TERM, ErlNifPid *);
int enif_is_number(ErlNifEnv *, ERL_NIF_TERM);
int enif_is_map(ErlNifEnv *, ERL_NIF_TERM);
int enif_is_list(ErlNifEnv *, ERL_NIF_TERM);
int enif_is_empty_list(ErlNifEnv *, ERL_NIF_TERM);
int enif_is_identical(ERL_NIF_TERM, ERL_NIF_TERM);
ERL_NIF_TERM enif_make_int64(ErlNifEnv *, int64_t);
ERL_NIF_TERM enif_make_string_len(ErlNifEnv *, const char *, size_t, int);
ERL_NIF_TERM enif_make_string(ErlNifEnv *, const char *, int);
ERL_NIF_TERM enif_make_ref(ErlNifEnv *);
int enif_inspect_iovec(ErlNifEnv *, size_t, ERL_NIF_TERM, ERL_NIF_TERM *, ErlNifIOVec **);
ErlNifResourceType *enif_open_resource_type_x(ErlNifEnv *, const char *, const ErlNifResourceTypeInit *, int, int *);
int enif_monitor_process(ErlNifEnv *, void *, const ErlNifPid *, ErlNifMonitor *);
int enif_demonitor_process(ErlNifEnv *, void *, const ErlNifMonitor *);
int enif_compare_monitors(const ErlNifMonitor *, const ErlNifMonitor *);
int enif_select(ErlNifEnv *, ErlNifEvent, int, void *, const ErlNifPid *, ERL_NIF_TERM);
int enif_select_x(ErlNifEnv *, ErlNifEvent, int, void *, const ErlNifPid *, ERL_NIF_TERM, ErlNifEnv *);
ErlNifMutex *enif_mutex_create(char *);
void enif_mutex_destroy(ErlNifMutex *);
void enif_mutex_lock(ErlNifMutex *);
void enif_mutex_unlock(ErlNifMutex *);

ERL_NIF_TERM enif_make_atom_len(ErlNifEnv *, const char *, size_t);
void enif_set_pid_undefined(ErlNifPid *);
ERL_NIF_TERM enif_make_list_from_array(ErlNifEnv *, const ERL_NIF_TERM[], unsigned);
ERL_NIF_TERM enif_make_list_cell(ErlNifEnv *, ERL_NIF_TERM, ERL_NIF_TERM);

/* The number of the open file that a handle of `prim_file` stands for, -1 if it is closed, or -2 for anything else. No other library can ask for that. */
int file_behind(ErlNifEnv *env, ERL_NIF_TERM t);

static inline ERL_NIF_TERM name(ErlNifEnv *env, const char *text) { return enif_make_atom(env, text); }
static inline ERL_NIF_TERM pair(ErlNifEnv *env, ERL_NIF_TERM a, ERL_NIF_TERM b) { return enif_make_tuple_from_array(env, (ERL_NIF_TERM[]){a, b}, 2); }
#define ENTRY(f) static ERL_NIF_TERM f(ErlNifEnv *env, int count, const ERL_NIF_TERM a[])

#endif
