%% Random work with `zstd`. compare.py runs this on OTP and on the VM. steps.erl says how.
%%
%% A round has one stream that packs, one that unpacks, and what the first one has written so far for the second one to read. OTP brings its own
%% version of libzstd, and the VM takes that of the system. Between versions two things have changed that show here: how long matches at long distance
%% are looked for, so what is packed that way is only compared after it was unpacked, and which of two reasons they give for some damage.
-module(frames).
-export([again/0, one_round/1, frames/0]).
-import(steps, [attempt/1, in_another/1, many/3, pick/2, plain/1, random/2]).

frames() -> steps:print(?MODULE, 500).
again() -> steps:again(?MODULE).

one_round(S) ->
    {ok, Z} = zstd:context(compress), {ok, U} = zstd:context(decompress),
    put(written, []),
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{F, Arguments, Do}, SJ} = step(Z, U, SI),
        {Elsewhere, SK} = random(25, SJ),
        Said = case Elsewhere of 0 -> {elsewhere, X} = in_another(Do), {elsewhere, told(X)}; _ -> told(attempt(Do)) end,
        case {F, Said} of
            {stream, {continue, O}} -> written(O);
            {stream, {continue, _, O}} -> written(O);
            {flush, {continue, O}} -> written(O);
            {finish, {done, O}} -> written(O);
            {G, _} when G =:= reset; G =:= stream; G =:= finish -> put(written, []);
            _ -> ok
        end,
        {{["zstd:", atom_to_list(F)], steps:number(S, I), {plain(Arguments), plain(Said)}}, SK}
    end, S * 7919 + 1, lists:seq(1, 40)),
    [catch zstd:close(X) || X <- [Z, U]],
    Lines.
told({error, {zstd_error, <<"Destination buffer is too small">>}, Stack}) -> {error, {zstd_error, <<"Data corruption detected">>}, Stack};
told({error, {zstd_error, <<"Allocation error : not enough memory">>}, Stack}) -> {error, {zstd_error, <<"Dictionary is corrupted">>}, Stack};
told(X) -> X.
written(O) -> put(written, [get(written), O]).

step(Z, U, S0) ->
    {N, S} = random(40, S0),
    case N of
        N when N < 7 -> {D, S1} = data(S), {{stream, [D], fun() -> zstd:stream(Z, D) end}, S1};
        N when N < 10 -> {D, S1} = data(S), {{finish, [D], fun() -> zstd:finish(Z, D) end}, S1};
        10 -> {{flush, [], fun() -> zstd:flush(Z) end}, S};
        N when N < 15 -> {D, S1} = packed(S), {{stream_back, [D], fun() -> zstd:stream(U, D) end}, S1};
        N when N < 18 -> {D, S1} = packed(S), {{finish_back, [D], fun() -> zstd:finish(U, D) end}, S1};
        N when N < 21 -> {{K, V}, S1} = parameter(S), {{set_parameter, [K, V], fun() -> {K, V} =/= {enableLongDistanceMatching, true} andalso zstd:set_parameter(Z, K, V) end}, S1};
        21 -> {{K, _}, S1} = parameter(S), {{get_parameter, [K], fun() -> zstd:get_parameter(Z, K) end}, S1};
        22 -> {K, S1} = pick([windowLogMax, windowLogMax, other, 1], S), {V, S2} = pick([20, 10, 31, 32, 0, wrong], S1), {{set_parameter, [K, V], fun() -> {zstd:set_parameter(U, K, V), zstd:get_parameter(U, K)} end}, S2};
        23 -> {D, S1} = dictionary(S), {{set_parameter, [dictionary, D], fun() -> zstd:set_parameter(Z, dictionary, made(compress, D)) end}, S1};
        24 -> {D, S1} = dictionary(S), {{set_parameter, [dictionary, D], fun() -> zstd:set_parameter(U, dictionary, made(decompress, D)) end}, S1};
        25 -> {X, S1} = pick([Z, U], S), {{reset, [], fun() -> zstd:reset(X) end}, S1};
        26 -> {X, S1} = pick([Z, U], S), {{close, [], fun() -> zstd:close(X) end}, S1};
        N when N < 31 ->
            {D, S1} = data(S), {{K, V}, S2} = parameter(S1), {O, S3} = pick([#{}, #{K => V}, #{K => V, compressionLevel => 7}, #{checksumFlag => true, contentSizeFlag => false}], S2),
            {{compress, [D, O], fun() -> C = zstd:compress(D, O), {zstd:decompress(C), zstd:get_frame_header(C), sizes(C, O)} end}, S3};
        N when N < 35 -> {D, S1} = packed(S), {{decompress, [D], fun() -> zstd:decompress(D) end}, S1};
        35 ->
            {A, S1} = dictionary(S), {B, S2} = dictionary(S1), {D, S3} = data(S2),
            {{there_and_back, [A, B, D], fun() -> C = zstd:compress(D, #{dictionary => made(compress, A)}), zstd:decompress(C, #{dictionary => made(decompress, B)}) end}, S3};
        36 -> {{_, D}, S1} = dictionary(S), {{get_dict_id, [D], fun() -> [zstd:get_dict_id(D) | [zstd:get_dict_id(X) || M <- [compress, decompress], {ok, X} <- [zstd:dict(M, D)]]] end}, S1};
        37 -> {D, S1} = packed(S), {{get_frame_header, [D], fun() -> true = iolist_size(D) > 18, zstd:get_frame_header(D) end}, S1};
        38 -> {V, S1} = pick([0, 3, 100, 1 bsl 64 - 1, 1 bsl 64, -1, wrong], S), {{set_parameter, [pledgedSrcSize, V], fun() -> zstd:set_parameter(Z, pledgedSrcSize, V) end}, S1};
        39 -> {F, S1} = pick([reset, close, flush, get_dict_id, get_frame_header, compress, decompress], S), {X, S2} = pick([wrong, 1, {compress, wrong}, {decompress, make_ref()}, {cdict, 1}], S1), {{F, [X], fun() -> zstd:F(X) end}, S2}
    end.

%% How long its parts are, for nothing but the default way.
sizes(C, O) when map_size(O) =:= 0 -> [byte_size(B) || B <- C];
sizes(_, _) -> any.

parameter(S) ->
    {K, S1} = pick([compressionLevel, compressionLevel, windowLog, hashLog, chainLog, searchLog, minMatch, targetLength, strategy, targetCBlockSize, enableLongDistanceMatching, ldmHashLog, ldmMinMatch,
        ldmBucketSizeLog, ldmHashRateLog, contentSizeFlag, checksumFlag, checksumFlag, dictIDFlag, windowLogMax, wrong], S),
    {V, S2} = case K of
        compressionLevel -> pick([-22, -5, 0, 1, 3, 9, 19, 23, 1 bsl 40, wrong], S1);
        strategy -> pick([default, fast, dfast, greedy, lazy, lazy2, btlazy2, btopt, btultra, btultra2, wrong, 1], S1);
        _ -> case lists:suffix("Flag", atom_to_list(K)) orelse K =:= enableLongDistanceMatching of
            true -> pick([true, false, true, false, 1, wrong], S1);
            false -> pick([0, 1, 4, 6, 12, 18, 24, 60, 5000, -1, wrong, 1.0], S1)
        end
    end,
    {{K, V}, S2}.

%% As bytes, or made ready before.
dictionary(S) ->
    {How, S1} = pick([bytes, bytes, ready], S),
    {D, S2} = pick([<<"hello world">>, <<"some text that repeats ">>, <<>>, wrong, binary:copy(<<"abcdefgh">>, 1000), <<55, 164, 48, 236, 1, 2, 3, 4, 5, 6, 7, 8, 9>>], S1),
    {{How, D}, S2}.
made(_, {bytes, D}) -> D;
made(How, {ready, D}) -> {ok, X} = zstd:dict(How, D), X.

%% What to pack: nothing, a little, text that repeats, noise, a lot, in pieces.
data(S) ->
    {Kind, S1} = random(9, S),
    case Kind of
        0 -> pick([[], <<>>, wrong, [a], "hello", <<"hello world, hello world">>, <<1:3>>], S1);
        N when N < 3 -> {N1, S2} = random(3000, S1), {binary:copy(<<"some text that repeats ">>, N1 div 10), S2};
        3 -> noise(500, S1);
        4 -> noise(20000, S1);
        5 -> {N1, S2} = random(400000, S1), {binary:copy(<<N1, 7, 0, 0>>, N1 div 4), S2};
        6 -> {D, S2} = noise(3000, S1), {N1, S3} = random(100, S2), {[D, binary:copy(D, N1), <<"tail">>], S3};
        _ -> {L, S2} = many(5, fun(X) -> noise(300, X) end, S1), {[L, "tail", [[<<"x">>], $y]], S2}
    end.
noise(Most, S) -> {N, S1} = random(Most, S), {Few, S2} = pick([256, 8, 2], S1), {<< <<(erlang:phash2({S1, I}, Few))>> || I <- lists:seq(1, N) >>, S2}.

packed(S) ->
    {Kind, S1} = random(10, S),
    Written = iolist_to_binary(get(written)),
    case Kind of
        N when N < 4 -> {Written, S1};
        4 -> damaged(Written, S1);
        5 -> {<<Written/binary, Written/binary, "tail">>, S1};
        6 -> {D, S2} = noise(2000, S1), {zstd:compress([D, "x"]), S2};
        7 -> {D, S2} = noise(2000, S1), damaged(zstd:compress([D, "x"], #{checksumFlag => true}), S2);
        8 -> {[zstd:compress(<<"one">>), <<80, 42, 77, 24, 3, 0, 0, 0, 1, 2, 3>>, zstd:compress(binary:copy(<<"two">>, 90000))], S1};
        9 -> pick([[], <<>>, wrong, <<"no packed data">>, <<40, 181>>, zstd:compress("x"), <<1:3>>], S1)
    end.
damaged(L, S) ->
    B = iolist_to_binary(L), {At, S1} = random(byte_size(B) + 1, S), {Kind, S2} = random(3, S1), <<Front:At/binary, Back/binary>> = B,
    {case {Kind, Back} of {0, _} -> Front; {1, <<X, R/binary>>} -> <<Front/binary, (X bxor 16), R/binary>>; {_, _} -> <<Front/binary, 77, Back/binary>> end, S2}.
