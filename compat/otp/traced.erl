%% The functions that traces.erl traces. Nobody else calls them.
-module(traced).
-export([catcher/1, child/1, deep/1, down/1, even/1, nothing/0, odd/1, old/1, three/3, thrower/1, wait/1]).
-compile(nowarn_deprecated_catch).

down(0) -> done; down(N) -> down(N - 1).
even(0) -> true; even(N) -> odd(N - 1).
odd(0) -> false; odd(N) -> even(N - 1).
deep(0) -> 1; deep(N) -> N * deep(N - 1).
thrower(X) -> throw({x, X}).
catcher(X) -> try thrower(X) catch throw:{x, Y} -> {caught, Y} end.
old(X) -> catch deep(X).
wait(N) -> receive {go, X} -> {N, X} after 0 -> N end.
nothing() -> ok.
three(A, B, C) -> {C, B, A}.

child(normal) -> nothing(); child(Why) -> exit(Why).
