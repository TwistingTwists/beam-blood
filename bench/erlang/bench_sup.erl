%% An ordinary OTP supervisor. Its children are bare linked processes. A gen_server child would add
%% the init handshake of proc_lib to every restart, which Blood's children have no counterpart for.
-module(bench_sup).
-behaviour(supervisor).
-export([init/1, start_child/2]).

init({Children, Restarts, Prober}) ->
    %% One second is the shortest period OTP takes. The intensity allows every restart of the run.
    {ok, {#{strategy => one_for_one, intensity => Restarts + 1, period => 1},
          [#{id => I, start => {?MODULE, start_child, [I, Prober]}, restart => permanent}
           || I <- lists:seq(0, Children - 1)]}}.

start_child(Index, Prober) -> {ok, bench_actors:spawn_child(Index, Prober)}.
