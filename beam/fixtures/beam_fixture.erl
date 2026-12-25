%% Compiled by `check.sh`, never run. It holds what the libraries of OTP and Elixir hold rarely or
%% not at all, so that the comparison meets it: every kind of operand, odd atoms and wide integers.
-module(beam_fixture).
-export([floats/2, wide/1, bits/2, build/3, records/1, maps/1, select/1, funs/2, wait/1, guarded/1,
         'odd atom\n\\'/0, 'größe'/0]).
-ifndef(CLASSIC).
-export([long/0]).
-endif.

-record(r, {a = 1 :: integer(), b, c = [], d, e}).

floats(A, B) when is_float(A), is_float(B) -> (A * B + 1.5) / (A - B).

%% Around the limits of the encoding: 4 bits, 11 bits, 64 bits, and the widest written in place.
wide(0) -> [15, 16, 2047, 2048, -1, -128, -129, 16#7fffffff, 16#80000000];
wide(16#7fffffffffffffff) -> 1;
wide(16#8000000000000000) -> 2;
wide(-16#8000000000000000) -> 3;
wide(-16#8000000000000001) -> 4;
wide(16#ffffffffffffffff) -> 5;
wide(16#ffffffffffffffffffffffffffffffff) -> 6;
wide(-16#ffffffffffffffffffffffffffffffff) -> 7;
wide(16#100000000000000000000000000000000) -> 8;
wide(X) -> X + 16#123456789abcdef0123456789.

bits(<<A:3, B:13/little, C/float, D:7/binary, E/utf8, Rest/bits>>, N) -> {A, B, C, D, E, Rest, N};
bits(<<Len:16, Data:Len/binary, "tail">>, _) -> Data;
bits(<<X/utf16, Y/utf32>>, _) -> X + Y;
%% No binary is that long. The compiler writes the size all the same.
bits(<<X, _:(1 bsl 64)>>, _) -> X.

build(A, B, C) -> <<A:16/little, B/binary, C/float, "text", (byte_size(B)):32, A/utf8, A/utf16, A/utf32>>.

records(#r{a = A} = R) when A > 10 -> R#r{b = A, c = [A | R#r.c]};
records(R) -> R#r{a = 0, b = 1, d = 2, e = 3}.

maps(#{key := V, 'other key' := W} = M) -> M#{key := W, new => V, {a, [b]} => "literal"};
maps(M) -> is_map_key(x, M).

select(monday) -> 1;
select(tuesday) -> 2;
select(wednesday) -> 3;
select({_, _}) -> 4;
select({_, _, _}) -> 5;
select({_, _, _, _}) -> 6;
select(_) -> 'größe'.

funs(X, Y) ->
    F = fun(Z) -> X + Y + Z end,
    G = fun Self(0) -> F(X); Self(N) -> Self(N - 1) end,
    {F, G, fun lists:map/2, fun ?MODULE:wide/1, G(3)}.

wait(Pid) ->
    Ref = make_ref(),
    Pid ! {self(), Ref, 1.0},
    receive {Ref, X} -> X; stop -> exit(stop) after 5000 -> timeout end.

guarded(F) ->
    try F() of X -> X
    catch throw:T -> {thrown, T};
          error:E:S -> {E, S, catch hd(F)}
    after erlang:display(done) end.

'odd atom\n\\'() -> ['', ' ', '\x7f', '\x{1F600}', "a string"].

'größe'() -> <<"größe"/utf8>>.

%% 255 characters of two bytes. Only the atom table of OTP 28 can hold this.
-ifndef(CLASSIC).
long() -> 'ööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööööö'.
-endif.
