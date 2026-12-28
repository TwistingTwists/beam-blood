-module(reload_candidate).
-on_load(start/0).
-export([tag/0, make/1, sample/1]).

start() ->
    F = make(303),
    case get(reload_decision) of
        undefined ->
            reload_controller ! {ready, self(), F},
            receive {decide, Reply} -> Reply end;
        crash -> error(reload_crash);
        N when is_integer(N) ->
            reload_controller ! {ready, self(), F, make(N)},
            wait(F);
        Result -> Result
    end.

%% Each check runs in the initializer before it is allowed to return.
wait(F) ->
    receive
        check ->
            {?VERSION,303,probe} = F(probe),
            reload_controller ! checked,
            wait(F);
        {sample, Funs} ->
            reload_controller ! calls(Funs),
            wait(F);
        {decide, Reply} -> Reply
    end.

sample({F,G,H,I}) ->
    {calls({F,G,H,I}),invoke(?MODULE:make(404)),(fun ?MODULE:tag/0)()}.

calls({F,G,H,I}) ->
    {invoke(F),invoke(G),invoke(H),invoke(I)}.

invoke(F) ->
    try F(probe) catch error:{badfun, F} -> badfun end.

tag() -> ?VERSION.
make(N) -> fun(X) -> {?VERSION, N, X} end.
