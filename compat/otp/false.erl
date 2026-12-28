%% A module whose name is the first atom there is, for notices.erl. Its library is notices.c with -DOF_FALSE.
-module(false).
-export([load/1, tried/0, thing/1]).
-nifs([tried/0, thing/1]).

load(Path) -> erlang:load_nif(Path, 0).
tried() -> erlang:nif_error(not_loaded).
thing(_) -> erlang:nif_error(not_loaded).
