-module(reload_many).
-on_load(start/0).
-export([make/1]).
start() -> get(reload_decision).
make(N) -> {fun() -> N end, fun(X) -> {N,X} end, fun(X,Y) -> {X,N,Y} end}.
