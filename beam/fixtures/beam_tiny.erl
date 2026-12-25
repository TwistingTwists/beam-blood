%% As small as a module with a literal, a fun and an import can be. The stress run cuts it at every byte.
-module(beam_tiny).
-export([f/1]).
f(X) -> {lists:map(fun(Y) -> Y + X end, [1, X]), "ab"}.
