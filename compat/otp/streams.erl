%% Random work with `zlib`. compare.py runs this on OTP and on the VM. steps.erl says how.
%%
%% A round has one stream that packs, one that unpacks, and three pieces of packed data for the second one to read: what the
%% first one has written so far, something packed at once, and damaged copies of both.
-module(streams).
-export([again/0, one_round/1, streams/0]).
-import(steps, [attempt/1, in_another/1, many/3, pick/2, plain/1, random/2]).

streams() -> steps:print(?MODULE, 500).
again() -> steps:again(?MODULE).

one_round(S) ->
    Z = zlib:open(), U = zlib:open(),
    put(written, []),
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{F, Arguments, Do}, SJ} = step(Z, U, SI),
        {Elsewhere, SK} = random(25, SJ),
        Said = case Elsewhere of 0 -> in_another(Do); _ -> attempt(Do) end,
        case {F, Said} of {deflate, L} when is_binary(L) -> put(written, [get(written), L]); {deflateInit, _} -> put(written, []); {deflateReset, _} -> put(written, []); _ -> ok end,
        {{["zlib:", atom_to_list(F)], steps:number(S, I), {plain(Arguments), plain(Said)}}, SK}
    end, S * 7919 + 1, lists:seq(1, 40)),
    [catch zlib:close(X) || X <- [Z, U]],
    [receive _ -> ok after 0 -> ok end || _ <- [1, 2, 3]],
    Lines.

step(Z, U, S0) ->
    {N, S} = random(40, S0),
    case N of
        0 -> {{deflateInit, [], fun() -> zlib:deflateInit(Z) end}, S};
        1 -> {L, S1} = level(S), {{deflateInit, [L], fun() -> zlib:deflateInit(Z, L) end}, S1};
        N when N < 4 ->
            {L, S1} = level(S), {W, S2} = window(S1), {M, S3} = pick([1, 8, 9, 0, 10], S2), {T, S4} = strategy(S3), {D, S5} = pick([deflated, deflated, deflated, deflated, other], S4),
            {{deflateInit, [L, D, W, M, T], fun() -> zlib:deflateInit(Z, L, D, W, M, T) end}, S5};
        N when N < 13 -> {D, S1} = data(S), {F, S2} = pick([none, none, none, sync, full, finish, finish, wrong], S1), {{deflate, [F, D], fun() -> joined(zlib:deflate(Z, D, F)) end}, S2};
        13 -> {D, S1} = dictionary(S), {{deflateSetDictionary, [D], fun() -> zlib:deflateSetDictionary(Z, D) end}, S1};
        14 -> {{deflateReset, [], fun() -> zlib:deflateReset(Z) end}, S};
        15 -> {L, S1} = level(S), {T, S2} = strategy(S1), {{deflateParams, [L, T], fun() -> zlib:deflateParams(Z, L, T) end}, S2};
        16 -> {{deflateEnd, [], fun() -> zlib:deflateEnd(Z) end}, S};
        17 -> {{inflateInit, [], fun() -> zlib:inflateInit(U) end}, S};
        18 -> {W, S1} = window(S), {{inflateInit, [W], fun() -> zlib:inflateInit(U, W) end}, S1};
        N when N < 21 -> {W, S1} = window(S), {E, S2} = pick([error, cut, reset, wrong], S1), {{inflateInit, [W, E], fun() -> zlib:inflateInit(U, W, E) end}, S2};
        N when N < 27 -> {D, S1} = packed(S), {O, S2} = pick([[], [], [{exception_on_need_dict, false}], [{exception_on_need_dict, true}], [wrong], wrong], S1), {{inflate, [D, O], fun() -> joined(zlib:inflate(U, D, O)) end}, S2};
        27 -> {D, S1} = packed(S), {{safeInflate, [D], fun() -> safely(U, zlib:safeInflate(U, D)) end}, S1};
        28 -> {D, S1} = dictionary(S), {{inflateSetDictionary, [D], fun() -> zlib:inflateSetDictionary(U, D) end}, S1};
        29 -> {{inflateGetDictionary, [], fun() -> zlib:inflateGetDictionary(U) end}, S};
        30 -> {{inflateReset, [], fun() -> zlib:inflateReset(U) end}, S};
        31 -> {{inflateEnd, [], fun() -> zlib:inflateEnd(U) end}, S};
        32 -> {D, S1} = data(S), {F, S2} = pick([compress, zip, gzip], S1), {{F, [D], fun() -> zlib:F(D) end}, S2};
        N when N < 37 -> {D, S1} = packed(S), {F, S2} = pick([uncompress, unzip, gunzip], S1), {{F, [D], fun() -> zlib:F(D) end}, S2};
        % The stream may still have what `deflateParams` wrote. OTP frees that when it closes the stream, but goes on using it.
        37 -> {X, S1} = pick([Z, U], S), {{close, [], fun() -> catch zlib:deflate(X, []), zlib:close(X) end}, S1};
        38 -> {X, S1} = pick([self(), wrong], S), {{set_controlling_process, [], fun() -> zlib:set_controlling_process(Z, X) end}, S1};
        39 -> {F, S1} = pick([deflateReset, inflateReset, deflateEnd, inflateEnd, deflateInit, inflateInit, inflateGetDictionary, close], S), {X, S2} = pick([wrong, 1, make_ref()], S1), {{F, [X], fun() -> zlib:F(X) end}, S2}
    end.

%% Into how many pieces OTP cuts what comes out depends on how much of its turn the process has left.
joined(L) when is_list(L) -> iolist_to_binary(L);
joined({K, N, L}) -> {K, N, joined(L)}.
safely(U, X) -> safely(U, X, []).
safely(U, {continue, L}, Before) -> safely(U, zlib:safeInflate(U, []), [Before, L]);
safely(_, {finished, L}, Before) -> {finished, joined([Before, L])};
safely(_, {K, N, L}, Before) -> {K, N, joined([Before, L])}.

level(S) -> pick([default, none, best_speed, best_compression, 0, 1, 5, 9, 10, wrong], S).
window(S) -> pick([15, 15, 9, 12, -15, -15, -9, 31, 25, 47, 8, 16, 0, 100, wrong], S).
strategy(S) -> pick([default, default, filtered, huffman_only, rle, wrong], S).
dictionary(S) -> pick([<<"hello world">>, "hello", <<>>, wrong, binary:copy(<<"abcdefgh">>, 1000)], S).

%% What to pack: nothing, a little, text that repeats, noise, a lot, in pieces.
data(S) ->
    {Kind, S1} = random(9, S),
    case Kind of
        0 -> pick([[], <<>>, wrong, [a], "hello", <<"hello world, hello world">>, <<1:3>>], S1);
        N when N < 3 -> {N1, S2} = random(3000, S1), {binary:copy(<<"some text that repeats ">>, N1 div 10), S2};
        3 -> noise(500, S1);
        4 -> noise(20000, S1);
        5 -> {N1, S2} = random(200000, S1), {binary:copy(<<N1, 7, 0, 0>>, N1 div 4), S2};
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
        6 -> {D, S2} = noise(2000, S1), {F, S3} = pick([compress, zip, gzip], S2), {zlib:F(D), S3};
        7 -> {D, S2} = noise(2000, S1), {F, S3} = pick([compress, zip, gzip], S2), damaged(zlib:F(D), S3);
        8 -> {F, S2} = pick([compress, zip, gzip], S1), {[zlib:F(<<"one">>), zlib:F(binary:copy(<<"two">>, 30000))], S2};
        9 -> pick([[], <<>>, wrong, <<"no packed data">>, <<31, 139>>, zlib:gzip([])], S1)
    end.
damaged(<<>>, S) -> {<<>>, S};
damaged(B, S) ->
    {At, S1} = random(byte_size(B), S), {Kind, S2} = random(3, S1),
    <<Front:At/binary, C, Back/binary>> = B,
    {case Kind of 0 -> Front; 1 -> <<Front/binary, (C bxor 4), Back/binary>>; 2 -> <<Front/binary, Back/binary>> end, S2}.
