%% I13. Exercise complete folds and resumption at the first unmatched byte.
-module(byte_fold).
-export([start/0]).

start() ->
    lists:foreach(fun(B) -> show(B, 0, 0) end,
                  [<<>>, <<",">>, <<"123,,5,">>, <<"1,2,3">>, <<"987,0,">>,
                   <<"123/4">>, <<"123:4">>, <<"123",255>>, <<"123",1:3>>,
                   <<"123456789012345678901234567890,7,">>, binary:copy(<<"13,">>, 4096)]),
    lists:foreach(fun({X,S}) -> show(<<"9,1,">>, X, S) end,
                  [{-1,2}, {1.5,2}, {1,2.5}, {bad,0}, {0,bad},
                   {1 bsl 59,0}, {0,(1 bsl 59)-1}, {-(1 bsl 59),0},
                   {((1 bsl 59)-1) div 10,0}]),
    lists:foreach(fun(B) when is_binary(B) -> erlang:display(quads(B,0,0)) end,
                  [<<"ABCD|C|">>, <<"D|AB|">>, <<"DBC">>]),
    lists:foreach(fun(B) when is_binary(B) -> erlang:display(fold(B,0,42)) end,
                  [<<"BCD">>, <<"AB">>, <<>>]),
    lists:foreach(fun(B) when is_binary(B) -> erlang:display(rest(B,0,5)) end,
                  [<<"ABCD!tail">>, <<"AAC">>, <<"D",255,0>>]),
    lists:foreach(fun(B) when is_binary(B) -> erlang:display(reset(B,0,0)) end,
                  [<<"1,2,">>, <<",,">>]),
    unaligned(<<1:3, (binary:copy(<<"123,">>, 64))/binary>>),
    0.

unaligned(<<_:3, B/binary>>) -> show(B,0,0).

fold(<<C, T/binary>>, X, S) when C >= $A, C =< $D -> fold(T, X * 4 + C - $A, S);
fold(<<>>, X, S) -> X + S.

show(B,_,_) when not is_binary(B) -> erlang:display(nonbinary);
show(B,X,S) ->
    try erlang:display(numbers(B,X,S))
    catch error:Reason -> erlang:display({error,Reason}) end.

numbers(<<$,, T/binary>>, X, S) -> numbers(T, 0, S + X);
numbers(<<C, T/binary>>, X, S) when C >= $0, C =< $9 -> numbers(T, X * 10 + C - $0, S);
numbers(<<>>, _, S) -> S.

quads(<<$|, T/binary>>, X, S) -> quads(T, 0, S + X);
quads(<<C, T/binary>>, X, S) when C >= $A, C =< $D -> quads(T, X * 4 + C - $A, S);
quads(<<>>, _, S) -> S.

%% Preserve the offending byte and both accumulators when a guard fails.
rest(<<C,T/binary>>, X, S) when C >= $A, C =< $D -> rest(T, X * 4 + C - $A, S);
rest(B, X, S) -> {B,X,S}.

%% A similar loop with a nonzero reset must stay on the ordinary path.
reset(<<$,, T/binary>>, X, S) -> reset(T, 1, S + X);
reset(<<C, T/binary>>, X, S) when C >= $0, C =< $9 -> reset(T, X * 10 + C - $0, S);
reset(<<>>, _, S) -> S.
