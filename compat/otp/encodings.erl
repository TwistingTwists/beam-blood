%% Random values and random bytes for OTP's `asn1`, whose library comes with the installation and knows nothing of this VM. The modules that
%% encode and decode are made by OTP's own ASN.1 compiler from the types below. compare.py runs this on OTP and on the VM, both booted, and
%% steps.erl says how.
-module(encodings).
-export([again/0, one_round/1, encodings/0, prepare/0]).
-import(steps, [attempt/1, many/3, pick/2, random/2]).

encodings() -> steps:print(?MODULE, 1000).
again() -> steps:again(?MODULE).

types() ->
    "DEFINITIONS AUTOMATIC TAGS ::= BEGIN
    Color ::= ENUMERATED { red, green, blue, ..., black }
    Item ::= SEQUENCE { id INTEGER, name UTF8String, tags SEQUENCE OF OCTET STRING, color Color OPTIONAL, flag BOOLEAN DEFAULT FALSE }
    Tree ::= CHOICE { leaf INTEGER (0..1000), node SEQUENCE { left Tree, right Tree } }
    Small ::= SEQUENCE { a INTEGER (-5..5), b INTEGER (0..70000), c INTEGER (1..MAX), d BIT STRING (SIZE (3..20)), e OCTET STRING (SIZE (4)), f NULL, ..., g BOOLEAN }
    Texts ::= SET { p PrintableString, i IA5String (SIZE (0..40)), n NumericString, b BMPString, v VisibleString, u UniversalString }
    Names ::= SEQUENCE { o OBJECT IDENTIFIER, r RELATIVE-OID, t UTCTime, g GeneralizedTime, x SET OF INTEGER, bits BIT STRING { first(0), third(2) }, real REAL OPTIONAL }
    Many ::= SEQUENCE (SIZE (0..300)) OF Color
    END".
%% Compiles them, for `compare.py` before anything runs.
prepare() ->
    [begin ok = file:write_file(Name ++ ".asn1", [Name, " ", types()]), ok = asn1ct:compile(Name, [How]) end || {Name, How} <- [{"By-ber", ber}, {"By-der", der}, {"By-per", per}, {"By-uper", uper}]], ok.

one_round(S) ->
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {M, S1} = pick(['By-ber', 'By-ber', 'By-der', 'By-per', 'By-uper'], SI),
        {What, S2} = pick([there_and_back, there_and_back, there_and_back, damaged, damaged, damaged, wrong, bytes, bytes, tlv], S1),
        {Call, S3} = call(What, S2),
        {{["asn1:", atom_to_list(What)], steps:number(S, I), {M, Call, steps:plain(attempt(fun() -> do(M, Call) end))}}, S3}
    end, S * 7919 + 1, lists:seq(1, 60)),
    Lines.

do(M, {there_and_back, T, V}) -> {ok, B} = M:encode(T, V), {B, told(M:decode(T, B)), told(M:decode(T, <<B/binary, 1, 2>>))};
do(M, {damaged, T, V, Harms}) -> {ok, B} = M:encode(T, V), [begin X = harmed(B, H), {X, told(M:decode(T, X))} end || H <- Harms];
do(M, {wrong, T, V}) -> told(M:encode(T, V));
do(M, {bytes, T, B}) -> told(M:decode(T, B));
do(_, {tlv, B, Harms}) -> [case attempt(fun() -> asn1rt_nif:decode_ber_tlv(X) end) of {Tlv, Rest} -> {Tlv, Rest, attempt(fun() -> asn1rt_nif:encode_ber_tlv(Tlv) end)}; Else -> Else end || H <- [none | Harms], X <- [harmed(B, H)]].

%% The reason for an error has the whole stack in it.
told({error, {asn1, {Why, Stack}}}) when is_list(Stack) -> {error, Why};
told(X) -> X.

harmed(B, none) -> B;
harmed(<<>>, _) -> <<0>>;
harmed(B, {Kind, At, New}) ->
    N = At rem byte_size(B), <<Front:N/binary, X, Back/binary>> = B,
    case Kind of
        0 -> Front;
        1 -> <<Front/binary, Back/binary>>;
        2 -> <<Front/binary, New, X, Back/binary>>;
        3 -> <<Front/binary, (X bxor 128), Back/binary>>;
        _ -> <<Front/binary, New, Back/binary>>
    end.
harm(S) -> {[Kind, At, New], S1} = lists:mapfoldl(fun steps:random/2, S, [6, 5000, 256]), {{Kind, At, New}, S1}.
harms(S) -> {A, S1} = harm(S), {B, S2} = harm(S1), {C, S3} = harm(S2), {[A, B, C], S3}.

call(there_and_back, S) -> {T, S1} = type(S), {V, S2} = value(T, S1), {{there_and_back, T, V}, S2};
call(damaged, S) -> {T, S1} = type(S), {V, S2} = value(T, S1), {H, S3} = harms(S2), {{damaged, T, V, H}, S3};
call(wrong, S) ->
    {T, S1} = type(S), {V, S2} = value(T, S1), {New, S3} = pick([a, -1, <<"x">>, "text", [], 1.5, {a, b}, 1 bsl 70, asn1_NOVALUE, [a], #{}], S2),
    if
        is_tuple(V), element(1, V) =/= leaf, element(1, V) =/= node -> {At, S4} = random(tuple_size(V), S3), {{wrong, T, setelement(At + 1, V, New)}, S4};
        true -> {{wrong, T, New}, S3}
    end;
call(bytes, S) -> {T, S1} = type(S), {B, S2} = bytes(40, S1), {{bytes, T, B}, S2};
call(tlv, S) -> {B, S1} = tlv(4, S), {H, S2} = harms(S1), {{tlv, B, H}, S2}.

type(S) -> pick(['Item', 'Item', 'Tree', 'Tree', 'Small', 'Texts', 'Names', 'Many', 'Color'], S).

value('Item', S) ->
    {[Id, Name, Tags, Color, Flag], S1} = some([fun number/1, fun(X) -> {L, X1} = many(40, fun letter/1, X), {unicode:characters_to_binary(L), X1} end, fun(X) -> many(5, fun(Y) -> bytes(300, Y) end, X) end, fun color/1, one([true, false, false])], S),
    {{'Item', Id, Name, Tags, Color, Flag}, S1};
value('Tree', S) -> {N, S1} = random(7, S), tree(N, S1);
value('Small', S) ->
    {[A, B, C, D, E, G], S1} = some([fun(X) -> {N, X1} = random(11, X), {N - 5, X1} end, fun(X) -> random(70001, X) end, fun(X) -> {N, X1} = number(X), {max(1, N), X1} end,
        fun(X) -> {N, X1} = random(18, X), {<<L:3/binary>>, X2} = exactly(3, X1), M = N + 3, <<Bits:M/bits, _/bits>> = L, {Bits, X2} end, fun(X) -> exactly(4, X) end, one([true, false, asn1_NOVALUE])], S),
    {{'Small', A, B, C, D, E, 'NULL', G}, S1};
value('Texts', S) ->
    {[P, I, N, B, V, U], S1} = some([fun(X) -> many(50, one("abc XYZ019'()+,-./:=?"), X) end, fun(X) -> many(40, fun(Y) -> random(128, Y) end, X) end, fun(X) -> many(20, one("0123456789 "), X) end, fun(X) -> many(20, one([$a, 233, 8364]), X) end,
        fun(X) -> many(200, one("abc~ !"), X) end, fun(X) -> many(5, one([$a, 233, 8364, 128512]), X) end], S),
    {{'Texts', P, I, N, wide(B), V, wide(U)}, S1};
value('Names', S) ->
    {[O, R, T, G, X, B, F], S1} = some([fun(X) -> {A, X1} = random(3, X), {More, X2} = many(8, fun part/1, X1), {C, X3} = random(40, X2), {list_to_tuple([A, C | More]), X3} end, fun(X) -> {A, X1} = part(X), {More, X2} = many(4, fun part/1, X1), {list_to_tuple([A | More]), X2} end,
        one(["261224133200Z", "2612241332Z", "261224133200+0100"]), one(["20261224133200Z", "20261224133200.5Z", "20261224133200.500Z", "2026122413"]), fun(X) -> many(6, fun number/1, X) end, one([[], [first], [third], [first, third], [third, first]]),
        one([asn1_NOVALUE, asn1_NOVALUE, 0, 1.5, -0.25, {3, 2, 5}, {15, 10, -1}, 'PLUS-INFINITY', "1.5"])], S),
    {{'Names', O, R, T, G, X, B, F}, S1};
value('Many', S) -> {Kind, S1} = random(4, S), many(if Kind =:= 0 -> 299; true -> 20 end, one([red, green, blue, black]), S1);
value('Color', S) -> pick([red, green, blue, black], S).

tree(0, S) -> {N, S1} = random(1001, S), {{leaf, N}, S1};
tree(N, S) -> case random(4, S) of {0, S1} -> tree(0, S1); {_, S1} -> {A, S2} = tree(N - 1, S1), {B, S3} = tree(N - 1, S2), {{node, {'Tree_node', A, B}}, S3} end.

%% As the BEAM writes them for BMPString and UniversalString.
wide(Text) -> [case C of _ when C < 256 -> C; _ -> {C bsr 24, C bsr 16 band 255, C bsr 8 band 255, C band 255} end || C <- Text].
color(S) -> pick([red, green, blue, black, asn1_NOVALUE], S).
letter(S) -> pick([$a, $b, $ , 233, 8364, 128512], S).
part(S) -> {K, S1} = random(4, S), random(element(K + 1, {40, 128, 20000, 1 bsl 30}), S1).
number(S) -> {Bits, S1} = random(200, S), {A, S2} = random(1 bsl 20, S1), {Sign, S3} = pick([1, 1, -1], S2), {Sign * ((1 bsl Bits) - A), S3}.
bytes(Most, S) -> {N, S1} = random(Most + 1, S), exactly(N, S1).
exactly(N, S) -> {L, S1} = lists:mapfoldl(fun(_, X) -> random(256, X) end, S, lists:seq(1, N)), {list_to_binary(L), S1}.
some(Fs, S) -> lists:mapfoldl(fun(F, SI) -> F(SI) end, S, Fs).
one(List) -> fun(S) -> pick(List, S) end.

%% Something with the form of BER, with short and long tags and lengths, and also lengths that are not told.
tlv(0, S) -> {B, S1} = bytes(150, S), tagged(0, B, S1);
tlv(Depth, S) ->
    case random(3, S) of
        {0, S1} -> tlv(0, S1);
        {_, S1} -> {Parts, S2} = many(4, fun(X) -> tlv(Depth - 1, X) end, S1), tagged(1, iolist_to_binary(Parts), S2)
    end.
tagged(Made, B, S) ->
    {[Class, Long, How], S1} = lists:mapfoldl(fun steps:random/2, S, [4, 6, 6]), {Tag, S2} = random(if Long =:= 0 -> 100000; true -> 31 end, S1),
    Head = if Tag < 31 -> <<Class:2, Made:1, Tag:5>>; true -> [<<Class:2, Made:1, 31:5>>, in_sevens(Tag, 0)] end,
    N = byte_size(B),
    {iolist_to_binary([Head, if How =:= 0, Made =:= 1 -> [128, B, 0, 0]; How =:= 1 -> [<<132, N:32>>, B]; N < 128 -> [N, B]; N < 256 -> [129, N, B]; true -> [<<130, N:16>>, B] end]), S2}.
in_sevens(N, More) when N < 128 -> [N bor More];
in_sevens(N, More) -> [in_sevens(N bsr 7, 128), (N band 127) bor More].
