# 9. Guest heaps are vectors of words addressed by offset

Accepted for the guest engine. To be measured again for a BEAM engine.

**Decision.** A process heap is one `Vec<u64>`. A pointer in a term is an offset into it.

**Why.** Safe Blood has no region that outlives a block and no interior pointers. With offsets the whole term
layer, collector included, needs no `Unsafe`, a corrupt word cannot reach another process, and ending a
process is one `free`.

**Cost.** A bounds check and an addition for every access, and a copy of the heap when the vector grows. Terms
outside the heap, such as module literals and shared binaries, need another tag, since an offset can only
mean "in my heap".
