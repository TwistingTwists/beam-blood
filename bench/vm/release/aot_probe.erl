%% Compile with OTP 29. All three runtimes must agree, including at guard exits.
-module(aot_probe).
-export([start/0, sum/2, tree/1, changed/1, product/2, flags/2, quotient/3]).

sum(N, Acc) when N =< 0 -> Acc;
sum(N, Acc) -> sum(N - 1, N + Acc).

tree(N) when N =< 2 -> N;
tree(N) -> tree(N - 1) + tree(N - 3).

changed(N) when N =< 2 -> N;
changed(N) -> changed(N - 1) - changed(N - 3).

product(0,A) -> A;
product(N,A) -> product(N-1,A*N).

flags(0,A) -> A;
flags(N,A) -> flags(N-1,(((A bxor N) bsl 1) band 255) bor (N bsr 1)).

quotient(0,A,_) -> A;
quotient(N,A,D) -> quotient(N-1,(A div D) + (N rem D),D).

start() ->
    erlang:display({product,product(6,1),product(24,1),product(3,0.5),product(0,wrong)}),
    erlang:display({flags,flags(8001,0), flags(12,1 bsl 75),flags(2,-1)}),
    erlang:display({quotient,quotient(81,-12,-7),quotient(1,-(1 bsl 59),-1),
                    try quotient(2,100,0) catch error:badarith -> rejected end}),

    erlang:display({sum, sum(1000000, 0), sum(2, 1 bsl 90), sum(3, (1 bsl 59) - 2),
                    sum(0, -1), sum(3, 0.5), sum(3.0, 1)}),
    erlang:display({trees, tree(28), changed(28), tree(-8), tree(4.0)}),
    erlang:display(try sum(wrong, 0) catch error:badarith -> rejected end),
    0.
