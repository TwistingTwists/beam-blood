%% The module that notices.erl upgrades and removes. Its library is notices.c with -DCHURN.
-module(notices_churn).
-export([load/1, give/2, thing/1, watch/2]).
-nifs([give/2, thing/1, watch/2]).

load(Path) -> erlang:load_nif(Path, 0).
give(_, _) -> erlang:nif_error(not_loaded).
thing(_) -> erlang:nif_error(not_loaded).
watch(_, _) -> erlang:nif_error(not_loaded).
