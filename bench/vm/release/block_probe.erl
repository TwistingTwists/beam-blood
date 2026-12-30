%% Exercise successful, short and rejected matches, and speculative arithmetic
%% whose second or third instruction overflows or raises.
-module(block_probe).
-export([start/0, time/0, digits/2, step/3]).

digits(<<$!, _/binary>>, X) -> {stop,X};
digits(<<C, T/bitstring>>, X) when C >= $0, C =< $9 ->
    digits(T, X * 10 + C - $0);
digits(Rest, X) -> {X,Rest}.

skip(<<_:8,T/bitstring>>, X) -> scan(T,X).

scan(<<C,T/bitstring>>, X) when C >= $0, C =< $9 -> scan(T,X+1);
scan(<<Rest/bitstring>>,X) -> {X,Rest}.

step(X,Y,Z) ->
    A = X * 3,
    B = A + Y,
    C = B - Z,
    {A,B,C}.

safe(X,Y,Z) ->
    try step(X,Y,Z) catch error:Reason -> Reason end.

pack(Base,X,Y,Z) -> <<Base/binary,X:16,Y:3,5:5,Z:32/little>>.
pack64(Base,X,Y) -> <<Base/binary,X:32/little,Y:32>>.

packed(Base,X,Y,Z) ->
    try
        P = pack(Base,X,Y,Z),
        Q = pack64(Base,Z,X),
        {Base,P,Q,pack(P,Z,X,Y)}
    catch error:Reason -> Reason end.

%% Same control flow, other widths, retained aliases, overflow after progress,
%% and unsupported inputs that must reach the original BIF or arithmetic error.
rotate(0,T) -> T;
rotate(N,T) ->
    I = N rem 3 + 1,
    rotate(N-1, setelement(I,T,element(I,T)+N)).

project(_,[]) -> [];
project(F,[X|Xs]) -> [F(X)|project(F,Xs)].

combine(_,A,[]) -> A;
combine(F,A,[X|Xs]) -> combine(F,F(X,A),Xs).

lists_run(N,L) ->
    Values = project(fun(X) -> X+N end,L),
    {Values,combine(fun(X,A) -> X+A end,0,Values)}.

checked(F) ->
    try F() catch error:Reason -> Reason end.

prefix([H|T],End) -> [H|prefix(T,End)];
prefix(_,End) -> End.

loops(Max) ->
    [erlang:display(prefix(L,tail)) || L <- [[],bad,[1,2|bad],[{a,1},<<"x">>]]],
    erlang:display(length(prefix(lists:seq(1,8017),[]))),
    [erlang:display({T,checked(fun() -> rotate(N,T) end),T}) ||
        {N,T} <- [{0,{}},{2,{1,2,3}},{12003,{0,1,2,kept}},
            {6,{1,Max-3,1}},{7,{1,2,bad}},{5,{1,2,3.0}},
            {5,{1,2}},{4,wrong},{-1,{1,2,3}},{4,{1 bsl 90,0,0}}]],
    [erlang:display(checked(fun() -> lists_run(N,L) end)) ||
        {N,L} <- [{1,[]},{2,[1,2,3]},{3,[-50,2,1]},{-4,[1,0,Max]},
            {1,[1,2,Max]},{1,[Max-2,4,2]},{4,[1,2,bad]},
            {1,[1,2|bad]},{3.5,[1,2]},{bad,[1]}]],
    erlang:display(combine(fun(X,A) -> X+A end,0,lists:seq(1,4001))).

start() ->
    [erlang:display(packed(Base,X,Y,Z)) ||
        Base <- [<<>>,<<"abc">>,binary:copy(<<255>>,100),<<1:1>>,bad],
        {X,Y,Z} <- [{-1,0,0},{65538,17,-65540},{1 bsl 80,1,17},{42,wrong,8},{-3,-6,-10}]],
    Max = (1 bsl 59)-1,
    loops(Max),
    [begin
        Run = binary:copy(<<"5">>, N),
        erlang:display(scan(<<Run/binary,Stop,"42">>, -10))
    end || N <- lists:seq(0,47), Stop <- [0,47,58,255]],
    Long = binary:copy(<<"9">>,10000),
    [erlang:display(skip(<<1:8,B/binary>>,X)) || {B,X} <- [{Long,0},{<<Long/binary,":">>,-40},
        {<<"1234567/">>,0},{<<"0123456789">>,Max-3},{<<"43">>,2.5},{<<>>,0}]],
    [erlang:display(safe(X,Y,Z)) || {X,Y,Z} <-
        [{1,2,3},{1,Max,1},{1,0,-Max},{Max,2,1},{4.5,3,1},
         {5,wrong,0},{1,2,wrong},{a,3,4},{0,1 bsl 90,0}]],
    [begin
        Bin = <<0:Shift,"1234567890123456789012345",N:Tail,0:8>>,
        <<_:Shift,B:(200+Tail)/bitstring,_:8>> = Bin,
        erlang:display(digits(B,0))
    end || Shift <- lists:seq(0,7), Tail <- lists:seq(0,7), N <- [63]],
    [erlang:display(digits(V,0)) || V <- [<<>>,<<"123!">>,<<"123?">>,<<0:1>>,bad]],
    0.

time() ->
    Json = <<"[1234,5678,123456,678901,987654321,12345]">>,
    Uri = <<"alpha%20beta%2Fgamma%3Fq%3Dabc%26z%3D%25">>,
    profile(json,fun() -> json:decode(Json) end),
    profile(uri,fun() -> uri_string:percent_decode(Uri) end),
    0.

profile(Name,F) ->
    F(),
    T = erlang:monotonic_time(nanosecond),
    Value = repeat(10000,F),
    Us = (erlang:monotonic_time(nanosecond)-T) div 1000,
    erlang:display({Name,Us,erlang:phash2(Value)}).

repeat(1,F) -> F();
repeat(N,F) -> F(), repeat(N-1,F).
