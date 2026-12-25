/* Prints how the types of `erl_nif` and `erl_driver` lie in memory and what their constants are. compare.py compiles this
 * with OTP's headers and, with -DOWN, with vm/nif/interface.h and vm/nif/driver.h. Both must print the same. */
#include <stddef.h>
#include <stdio.h>
#ifdef OWN
#include "../../vm/nif/driver.h"
#define ERL_DRV_EXTENDED_MARKER (unsigned)EXTENDED_MARKER
#define ERL_DRV_EXTENDED_MAJOR_VERSION DRIVER_MAJOR
#define ERL_DRV_EXTENDED_MINOR_VERSION DRIVER_MINOR
#define ERL_DRV_MIN_REQUIRED_MAJOR_VERSION_ON_LOAD DRIVER_OLDEST_MAJOR
#define ERL_DRV_BUSY_MSGQ_DISABLED BUSY_MSGQ_DISABLED
#else
#include <erl_driver.h>
#include <erl_nif.h>
#endif

#define SIZE(T) printf(#T " %zu\n", sizeof(T))
#define AT(T, F) printf(#T "." #F " %zu %zu\n", offsetof(T, F), sizeof(((T *)0)->F))
#define IS(C) printf(#C " %lld\n", (long long)(C))

int main(void)
{
    SIZE(ERL_NIF_TERM); SIZE(ErlNifTime); SIZE(ErlNifEvent); SIZE(ErlNifTSDKey);
    SIZE(ErlNifFunc); AT(ErlNifFunc, name); AT(ErlNifFunc, arity); AT(ErlNifFunc, fptr); AT(ErlNifFunc, flags);
    SIZE(ErlNifEntry); AT(ErlNifEntry, major); AT(ErlNifEntry, minor); AT(ErlNifEntry, name); AT(ErlNifEntry, num_of_funcs); AT(ErlNifEntry, funcs); AT(ErlNifEntry, load);
    AT(ErlNifEntry, reload); AT(ErlNifEntry, upgrade); AT(ErlNifEntry, unload); AT(ErlNifEntry, vm_variant); AT(ErlNifEntry, options); AT(ErlNifEntry, sizeof_ErlNifResourceTypeInit);
    AT(ErlNifEntry, min_erts);
    SIZE(ErlNifBinary); AT(ErlNifBinary, size); AT(ErlNifBinary, data); AT(ErlNifBinary, ref_bin);
    SIZE(ErlNifPid); AT(ErlNifPid, pid); SIZE(ErlNifPort); AT(ErlNifPort, port_id); SIZE(ErlNifMonitor);
    SIZE(ErlNifResourceTypeInit); AT(ErlNifResourceTypeInit, dtor); AT(ErlNifResourceTypeInit, stop); AT(ErlNifResourceTypeInit, down); AT(ErlNifResourceTypeInit, members); AT(ErlNifResourceTypeInit, dyncall);
    SIZE(ErlNifSysInfo); AT(ErlNifSysInfo, driver_major_version); AT(ErlNifSysInfo, driver_minor_version); AT(ErlNifSysInfo, erts_version); AT(ErlNifSysInfo, otp_release);
    AT(ErlNifSysInfo, thread_support); AT(ErlNifSysInfo, smp_support); AT(ErlNifSysInfo, async_threads); AT(ErlNifSysInfo, scheduler_threads); AT(ErlNifSysInfo, nif_major_version);
    AT(ErlNifSysInfo, nif_minor_version); AT(ErlNifSysInfo, dirty_scheduler_support);
    SIZE(ErlNifThreadOpts); AT(ErlNifThreadOpts, suggested_stack_size);
    SIZE(ErlNifMapIterator); AT(ErlNifMapIterator, map); AT(ErlNifMapIterator, size); AT(ErlNifMapIterator, idx); AT(ErlNifMapIterator, u.flat.ks); AT(ErlNifMapIterator, u.flat.vs);
    SIZE(ErlNifIOVec); AT(ErlNifIOVec, iovcnt); AT(ErlNifIOVec, size); AT(ErlNifIOVec, iov); AT(ErlNifIOVec, ref_bins); AT(ErlNifIOVec, flags); AT(ErlNifIOVec, small_iov); AT(ErlNifIOVec, small_ref_bin);
    SIZE(SysIOVec); AT(SysIOVec, iov_base); AT(SysIOVec, iov_len);
    IS(ERL_NIF_LATIN1); IS(ERL_NIF_UTF8); IS(ERL_NIF_RT_CREATE); IS(ERL_NIF_RT_TAKEOVER); IS(ERL_NIF_SEC); IS(ERL_NIF_MSEC); IS(ERL_NIF_USEC); IS(ERL_NIF_NSEC);
    IS(ERL_NIF_UNIQUE_POSITIVE); IS(ERL_NIF_UNIQUE_MONOTONIC); IS(ERL_NIF_BIN2TERM_SAFE); IS(ERL_NIF_INTERNAL_HASH); IS(ERL_NIF_PHASH2); IS(ERL_NIF_MAP_ITERATOR_FIRST); IS(ERL_NIF_MAP_ITERATOR_LAST);
    IS(ERL_NIF_OPT_DELAY_HALT); IS(ERL_NIF_OPT_ON_HALT); IS(ERL_NIF_SELECT_READ); IS(ERL_NIF_SELECT_WRITE); IS(ERL_NIF_SELECT_STOP); IS(ERL_NIF_SELECT_CANCEL); IS(ERL_NIF_SELECT_CUSTOM_MSG);
    IS(ERL_NIF_SELECT_ERROR); IS(ERL_NIF_SELECT_STOP_CALLED); IS(ERL_NIF_SELECT_STOP_SCHEDULED); IS(ERL_NIF_SELECT_INVALID_EVENT); IS(ERL_NIF_SELECT_FAILED); IS(ERL_NIF_SELECT_READ_CANCELLED);
    IS(ERL_NIF_SELECT_WRITE_CANCELLED); IS(ERL_NIF_SELECT_ERROR_CANCELLED); IS(ERL_NIF_SELECT_NOTSUP);
    IS(ERL_NIF_TERM_TYPE_ATOM); IS(ERL_NIF_TERM_TYPE_BITSTRING); IS(ERL_NIF_TERM_TYPE_FLOAT); IS(ERL_NIF_TERM_TYPE_FUN); IS(ERL_NIF_TERM_TYPE_INTEGER); IS(ERL_NIF_TERM_TYPE_LIST);
    IS(ERL_NIF_TERM_TYPE_MAP); IS(ERL_NIF_TERM_TYPE_PID); IS(ERL_NIF_TERM_TYPE_PORT); IS(ERL_NIF_TERM_TYPE_REFERENCE); IS(ERL_NIF_TERM_TYPE_TUPLE);
    /* And those of drivers. */
    SIZE(ErlDrvTermData); SIZE(ErlDrvData); SIZE(ErlDrvEvent); SIZE(ErlDrvPort); SIZE(ErlDrvMonitor); SIZE(ErlDrvPDL);
    AT(ErlDrvBinary, orig_size); AT(ErlDrvBinary, orig_bytes); SIZE(ErlDrvNowData); AT(ErlDrvNowData, megasecs); AT(ErlDrvNowData, secs); AT(ErlDrvNowData, microsecs);
    SIZE(ErlIOVec); AT(ErlIOVec, vsize); AT(ErlIOVec, size); AT(ErlIOVec, iov); AT(ErlIOVec, binv);
    SIZE(ErlDrvEntry);
    AT(ErlDrvEntry, init); AT(ErlDrvEntry, start); AT(ErlDrvEntry, stop); AT(ErlDrvEntry, output); AT(ErlDrvEntry, ready_input); AT(ErlDrvEntry, ready_output);
    AT(ErlDrvEntry, driver_name); AT(ErlDrvEntry, finish); AT(ErlDrvEntry, handle); AT(ErlDrvEntry, control); AT(ErlDrvEntry, timeout); AT(ErlDrvEntry, outputv);
    AT(ErlDrvEntry, ready_async); AT(ErlDrvEntry, flush); AT(ErlDrvEntry, call); AT(ErlDrvEntry, unused_event_callback); AT(ErlDrvEntry, extended_marker); AT(ErlDrvEntry, major_version);
    AT(ErlDrvEntry, minor_version); AT(ErlDrvEntry, driver_flags); AT(ErlDrvEntry, handle2); AT(ErlDrvEntry, process_exit); AT(ErlDrvEntry, stop_select); AT(ErlDrvEntry, emergency_close);
    IS(ERL_DRV_EXTENDED_MARKER); IS(ERL_DRV_EXTENDED_MAJOR_VERSION); IS(ERL_DRV_MIN_REQUIRED_MAJOR_VERSION_ON_LOAD);
    if (ERL_DRV_EXTENDED_MINOR_VERSION > 3) printf("a newer minor version: %d\n", ERL_DRV_EXTENDED_MINOR_VERSION);
    IS(ERL_DRV_FLAG_USE_PORT_LOCKING); IS(ERL_DRV_FLAG_SOFT_BUSY); IS(ERL_DRV_FLAG_NO_BUSY_MSGQ); IS(ERL_DRV_FLAG_USE_INIT_ACK); IS(PORT_CONTROL_FLAG_BINARY); IS(PORT_FLAG_BINARY);
    IS(PORT_FLAG_LINE); IS(DRIVER_CALL_KEEP_BUFFER); IS(ERL_DRV_READ); IS(ERL_DRV_WRITE); IS(ERL_DRV_USE); IS(ERL_DRV_USE_NO_CALLBACK);
    IS(ERL_DRV_BUSY_MSGQ_DISABLED); IS(ERL_DRV_NIL); IS(ERL_DRV_ATOM); IS(ERL_DRV_INT); IS(ERL_DRV_PORT); IS(ERL_DRV_BINARY);
    IS(ERL_DRV_STRING); IS(ERL_DRV_TUPLE); IS(ERL_DRV_LIST); IS(ERL_DRV_STRING_CONS); IS(ERL_DRV_PID); IS(ERL_DRV_FLOAT);
    IS(ERL_DRV_EXT2TERM); IS(ERL_DRV_UINT); IS(ERL_DRV_BUF2BINARY); IS(ERL_DRV_INT64); IS(ERL_DRV_UINT64); IS(ERL_DRV_MAP);
    return 0;
}
