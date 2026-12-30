-module(probe).
-export([waiting/0, effects/0]).

waiting() ->
    Child = spawn(fun() -> receive never -> ok end end),
    Child ! one,
    Child ! two,
    receive after 500 -> 0 end.

effects() ->
    false = os:getenv("SIM_HOST_SENTINEL"),
    "0" = os:getpid(),
    1 = erlang:system_info(logical_processors_available),
    {{1970,1,1},{0,0,0}} = erlang:localtime(),
    0.
