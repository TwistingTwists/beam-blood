-module(retry_apply).
-export([make/0, two/3, two_body/3, three/3, three_last/3]).

make() -> fun(A,B,C,D,E) -> {?REV,A,B,C,D,E} end.
two(M,F,Fun) -> M:F(Fun,[1,2,3,4,5]).
two_body(M,F,Fun) -> R = M:F(Fun,[1,2,3,4,5]), true = is_tuple(R), R.
three(M,F,Fun) -> {M:F(erlang,apply,[Fun,[1,2,3,4,5]])}.
three_last(M,F,Fun) -> M:F(erlang,apply,[Fun,[1,2,3,4,5]]).
