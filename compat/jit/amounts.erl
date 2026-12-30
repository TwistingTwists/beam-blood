%% I13. Generate answers at integer, flat map and iterator page boundaries.
-module(amounts).
-export([start/0]).
-compile({no_inline, [within/1, decimal/2, packed/1, show/1, order/2, read/1, add/2]}).

show(X) -> integer_to_binary(X).
order(X,Y) -> {X < Y, Y < X, X >= Y, Y >= X, min(X,Y), max(X,Y)}.
read(K) -> get(K).
add(K,M) -> M#{K => {K}}.

answer(F) ->
    erlang:display(try F() catch C:R:S -> {C,R,S} end).

start() ->
    digits(1, 20),
    [answer(fun() -> show(X) end) ||
        X <- [0, (1 bsl 59)-1, 1 bsl 59, -(1 bsl 59), -(1 bsl 59)-1,
              1 bsl 4096, -1, 1.0, bad, [], <<>>]],
    [erlang:display(order(X,Y)) ||
        X <- [-1, 0, 1, -(1 bsl 59), (1 bsl 59)-1, 1.0, atom, <<>>],
        Y <- [(1 bsl 59), -(1 bsl 59)-1, 1 bsl 1024, -(1 bsl 1024)]],
    [dictionary(K) || K <- [price, other, {key,1}, 17]],
    [maps_of(N) || N <- [0,1,10,31,32,33,63,64,65,257,2000]],
    [answer(fun() -> maps:from_list(L) end) ||
        L <- [[{1,a},{2,b},{1,c}], [{1,a},{1.0,b}], [{1,a}|bad], [{1,a},bad]]],
    [erlang:display(maps:to_list(lists:foldl(fun add/2, #{}, L))) ||
        L <- [[1,-2,3,0,-4,1], [2,1.0,1,-1], [a,3,1], [1 bsl 65,4,3]]],
    [erlang:display(decimal(B, Base)) || {B,Base} <- [
        {<<"0">>,10},{<<"009">>,10},{<<"99999999999999999">>,10},
        {<<"999999999999999999">>,10},{<<"-42">>,10},{<<"+42">>,10},
        {<<>>,10},{<<"1a">>,10},{<<"1a">>,16},{<<1:1>>,10}]],
    %% I13. Across all bases, check the VM's small-integer cutoff
    %% and the public wrapper on both sides of it, including zero padding.
    [begin
        B = binary:copy(<<"1">>, N),
        erlang:display({decimal(B, Base), decimal(<<"-000", B/binary>>, Base),
                        erlang:binary_to_integer(B, Base)})
    end || Base <- lists:seq(2, 36), N <- [limit(Base, 1, 0), limit(Base, 1, 0) + 1]],
    [erlang:display(packed(N)) || N <- [-1,0,17,65537,1 bsl 60]],
    [erlang:display(within(C)) || C <- [-1,47,48,49,57,58,49.5,foo,1 bsl 70]],
    children(),
    0.

digits(_, 0) -> ok;
digits(N, Left) ->
    erlang:display([show(X) || X <- [N-1,N,N+1]]),
    digits(N*10, Left-1).

dictionary(K) ->
    undefined = read(K),
    undefined = read(K),
    undefined = put(K, {value,K}),
    erlang:garbage_collect(),
    {value,K} = read(K),
    {value,K} = erase(K),
    undefined = read(K),
    Parent = self(),
    Child = spawn(fun() ->
        put(K, present),
        Parent ! ready,
        receive go -> Parent ! {answer,read(K)} end
    end),
    receive ready -> undefined = read(K), Child ! go end,
    receive {answer,A} -> erlang:display({K,read(K),A}) end.

maps_of(N) ->
    Keys = lists:seq(1,N),
    Pairs = [{K,K+1} || K <- Keys],
    M = maps:from_list(Pairs),
    M = maps:from_list(lists:reverse(Pairs)),
    Fold = maps:fold(fun(K,V,A) -> [{K,V}|A] end, [], M),
    erlang:display({N,erlang:phash2(maps:to_list(M)),erlang:phash2(Fold)}).

children() ->
    process_flag(trap_exit, true),
    Pids = [spawn_link(fun() -> receive finish -> exit(done) end end) ||
            _ <- lists:seq(1,80)],
    [begin
        P ! finish,
        receive {'EXIT',P,done} -> ok end
    end || P <- Pids],
    erlang:display(length(Pids)).

%% I13. Exercise the direct decimal path and its fallbacks. Keep the
%% values dynamic so the compiler cannot fold the conversions.
decimal(B, Base) -> erts_internal:binary_to_integer(B, Base).
packed(N) -> <<N:16, (N band 7):4, 5:4, N:32/little, N:16/little, N:64/little>>.
within(C) when C >= 48, C =< 57 -> true;
within(_) -> false.

limit(Base, Power, N) when Power * Base =< (1 bsl 59) -> limit(Base, Power * Base, N + 1);
limit(_, _, N) -> N.
