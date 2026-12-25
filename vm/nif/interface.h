/* The types that native libraries share with the runtime system. Their layout is fixed by OTP's documentation of
 * `erl_nif` and by the libraries that are already compiled. compat/otp/layout.c compares it with OTP's own header. */
#ifndef VM_NIF_INTERFACE_H
#define VM_NIF_INTERFACE_H

#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/uio.h>

typedef uint64_t ERL_NIF_TERM;
typedef struct enif_environment_t ErlNifEnv;
typedef int ErlNifEvent;
typedef int64_t ErlNifTime;

typedef struct {
    const char *name;
    unsigned arity;
    ERL_NIF_TERM (*fptr)(ErlNifEnv *, int, const ERL_NIF_TERM[]);
    unsigned flags;
} ErlNifFunc;

typedef struct {
    int major, minor;
    const char *name;
    int num_of_funcs;
    ErlNifFunc *funcs;
    int (*load)(ErlNifEnv *, void **, ERL_NIF_TERM);
    int (*reload)(ErlNifEnv *, void **, ERL_NIF_TERM);
    int (*upgrade)(ErlNifEnv *, void **, void **, ERL_NIF_TERM);
    void (*unload)(ErlNifEnv *, void *);
    const char *vm_variant;
    unsigned options;                      /* since 2.7 */
    size_t sizeof_ErlNifResourceTypeInit;  /* since 2.12 */
    const char *min_erts;                  /* since 2.14 */
} ErlNifEntry;

typedef struct {
    size_t size;
    unsigned char *data;
    void *ref_bin;
    void *spare[2];
} ErlNifBinary;

typedef struct { ERL_NIF_TERM pid; } ErlNifPid;
typedef struct { ERL_NIF_TERM port_id; } ErlNifPort;
typedef struct { unsigned char data[sizeof(void *) * 4]; } ErlNifMonitor;

enum { ERL_NIF_LATIN1 = 1, ERL_NIF_UTF8 = 2 };
enum { ERL_NIF_RT_CREATE = 1, ERL_NIF_RT_TAKEOVER = 2 };
enum { ERL_NIF_SEC, ERL_NIF_MSEC, ERL_NIF_USEC, ERL_NIF_NSEC };
enum { ERL_NIF_UNIQUE_POSITIVE = 1, ERL_NIF_UNIQUE_MONOTONIC = 2 };
enum { ERL_NIF_BIN2TERM_SAFE = 0x20000000 };
enum { ERL_NIF_INTERNAL_HASH = 1, ERL_NIF_PHASH2 = 2 };
enum { ERL_NIF_MAP_ITERATOR_FIRST = 1, ERL_NIF_MAP_ITERATOR_LAST = 2 };
enum { ERL_NIF_OPT_DELAY_HALT = 1, ERL_NIF_OPT_ON_HALT = 2, ERL_NIF_OPT_ON_UNLOAD_THREAD = 3 };
enum {
    ERL_NIF_SELECT_READ = 1, ERL_NIF_SELECT_WRITE = 2, ERL_NIF_SELECT_STOP = 4, ERL_NIF_SELECT_CANCEL = 8, ERL_NIF_SELECT_CUSTOM_MSG = 16,
    ERL_NIF_SELECT_ERROR = 32
};
enum {
    ERL_NIF_SELECT_STOP_CALLED = 1, ERL_NIF_SELECT_STOP_SCHEDULED = 2, ERL_NIF_SELECT_INVALID_EVENT = 4, ERL_NIF_SELECT_FAILED = 8,
    ERL_NIF_SELECT_READ_CANCELLED = 16, ERL_NIF_SELECT_WRITE_CANCELLED = 32, ERL_NIF_SELECT_ERROR_CANCELLED = 64, ERL_NIF_SELECT_NOTSUP = 128
};
typedef enum {
    ERL_NIF_TERM_TYPE_ATOM = 1, ERL_NIF_TERM_TYPE_BITSTRING, ERL_NIF_TERM_TYPE_FLOAT, ERL_NIF_TERM_TYPE_FUN, ERL_NIF_TERM_TYPE_INTEGER,
    ERL_NIF_TERM_TYPE_LIST, ERL_NIF_TERM_TYPE_MAP, ERL_NIF_TERM_TYPE_PID, ERL_NIF_TERM_TYPE_PORT, ERL_NIF_TERM_TYPE_REFERENCE,
    ERL_NIF_TERM_TYPE_TUPLE
} ErlNifTermType;

typedef struct enif_resource_type_t ErlNifResourceType;
typedef void ErlNifResourceDtor(ErlNifEnv *, void *);
typedef void ErlNifResourceStop(ErlNifEnv *, void *, ErlNifEvent, int);
typedef void ErlNifResourceDown(ErlNifEnv *, void *, ErlNifPid *, ErlNifMonitor *);
typedef void ErlNifResourceDynCall(ErlNifEnv *, void *, void *);
typedef struct {
    ErlNifResourceDtor *dtor;
    ErlNifResourceStop *stop;
    ErlNifResourceDown *down;
    int members;
    ErlNifResourceDynCall *dyncall;
} ErlNifResourceTypeInit;

typedef struct {
    int driver_major_version, driver_minor_version;
    char *erts_version, *otp_release;
    int thread_support, smp_support, async_threads, scheduler_threads, nif_major_version, nif_minor_version, dirty_scheduler_support;
} ErlNifSysInfo;

typedef struct ErlDrvTid_ *ErlNifTid;
typedef struct ErlDrvMutex_ ErlNifMutex;
typedef struct ErlDrvCond_ ErlNifCond;
typedef struct ErlDrvRWLock_ ErlNifRWLock;
typedef int ErlNifTSDKey;
typedef struct { int suggested_stack_size; } ErlNifThreadOpts;

typedef struct {
    ERL_NIF_TERM map;
    uint64_t size, idx;
    union {
        struct { ERL_NIF_TERM *ks, *vs; } flat;
        struct { void *wstack; ERL_NIF_TERM *kv; } hash;
    } u;
    void *spare[2];
} ErlNifMapIterator;

typedef struct iovec SysIOVec;
typedef struct {
    int iovcnt;
    size_t size;
    SysIOVec *iov;
    void **ref_bins;
    int flags;
    SysIOVec small_iov[16];
    void *small_ref_bin[16];
} ErlNifIOVec;
typedef struct erts_io_queue ErlNifIOQueue;

#endif
