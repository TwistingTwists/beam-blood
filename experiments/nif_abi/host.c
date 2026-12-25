#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

int32_t call_nif(int64_t* out, size_t count);
uint64_t make_tuple(uint64_t* env, const uint64_t* items, size_t count);

/* Blood cannot define a function with a variable number of arguments, so this half is C. */
uint64_t enif_make_tuple(uint64_t* env, unsigned count, ...)
{
    uint64_t items[255];
    va_list args;
    va_start(args, count);
    for (unsigned i = 0; i < count; i++) items[i] = va_arg(args, uint64_t);
    va_end(args);
    return make_tuple(env, items, count);
}

int main(void)
{
    int64_t out[7] = {0};
    if (call_nif(out, 7) != 0) return 1;
    printf("functions %lld\n", (long long)out[0]);
    printf("add(40, 2) = %lld, raised %lld\n", (long long)out[1], (long long)out[2]);
    printf("pair(1, 2) = a tuple of %lld: %lld, %lld\n", (long long)out[3], (long long)out[4], (long long)out[5]);
    printf("add(1, a tuple) raised %lld\n", (long long)out[6]);
    return 0;
}
