%% `erlang:decode_packet/3` with random packets, whole, cut short and damaged. compare.py runs this on OTP and on the VM.
%% steps.erl says how.
-module(packets).
-export([again/0, one_round/1, packets/0]).
-import(steps, [attempt/1, many/3, pick/2, random/2]).

packets() -> steps:print(?MODULE, 1000).
again() -> steps:again(?MODULE).

one_round(S) ->
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {Type, S1} = pick([raw, 0, 1, 2, 4, asn1, sunrm, cdr, fcgi, line, line, tpkt, ssl_tls, http, http, http, http_bin, httph, httph, httph, httph_bin], SI),
        {Whole, S2} = packet(Type, S1),
        {Bin, S3} = changed(Whole, S2),
        {Options, S4} = options(Type, S3),
        {{["packet:", if is_atom(Type) -> atom_to_list(Type); true -> integer_to_list(Type) end], steps:number(S, I), {Type, Bin, Options, attempt(fun() -> all(Type, Bin, Options, 5) end)}}, S4}
    end, S * 7919 + 1, lists:seq(1, 60)),
    Lines.

%% One packet after the other, as a program does it.
all(_, _, _, 0) -> [];
all(Type, Bin, Options, N) ->
    case erlang:decode_packet(Type, Bin, Options) of
        {ok, X, Rest} -> [X, {rest, Rest} | all(Type, Rest, Options, N - 1)];
        Else -> [Else]
    end.

options(Type, S) ->
    {Kind, S1} = random(12, S),
    case Kind of
        0 -> {N, S2} = random(60, S1), {[{packet_size, N}], S2};
        1 -> {N, S2} = random(60, S1), {[{line_length, N}], S2};
        2 when Type =:= line -> {N, S2} = pick([$a, 0, 255, 256, $\r], S1), {[{line_delimiter, N}], S2};
        3 -> {N, S2} = random(80, S1), {M, S3} = random(80, S2), {[{line_length, N}, {packet_size, M}], S3};
        4 -> pick([wrong, [wrong], [{packet_size, -1}], [{packet_size, a}], [{packet_size, 1 bsl 32}], [{packet_size, 16#7ffffff0}], [{line_delimiter, $a}], [{packet_size, 5} | x], [{a, 1}], [{packet_size, 1, 2}]], S1);
        _ -> {[], S1}
    end.

changed(B, S) when is_binary(B), B =/= <<>> ->
    {Kind, S1} = random(14, S), {At, S2} = random(byte_size(B), S1), {New, S3} = pick([0, 1, 3, 9, 10, 13, 32, $:, $/, $a, $A, $[, $], 127, 128, 130, 255], S2),
    <<Front:At/binary, C, Back/binary>> = B,
    {case Kind of
        0 -> Front;
        1 -> <<Front/binary, New, Back/binary>>;
        2 -> <<Front/binary, New, C, Back/binary>>;
        3 -> <<Front/binary, Back/binary>>;
        4 -> <<_:3, Odd/bits>> = <<0:3, B/binary>>, Odd;
        5 -> <<B/binary, 1:1>>;
        6 -> a;
        _ -> B
    end, S3};
changed(B, S) -> {B, S}.

packet(Type, S) ->
    {Some, S1} = many(3, fun(X) -> one(Type, X) end, S), {Last, S2} = one(Type, S1), {iolist_to_binary([Some, Last]), S2}.

one(Type, S) when Type =:= raw; Type =:= 0 -> data(S);
one(N, S) when is_integer(N) -> {D, S1} = data(S), {[<<(iolist_size(D)):(8 * N)>>, D], S1};
one(sunrm, S) -> {D, S1} = data(S), {Bit, S2} = random(2, S1), {[<<Bit:1, (iolist_size(D)):31>>, D], S2};
one(asn1, S) ->
    {D, S1} = data(S), {Tag, S2} = pick([<<16#30>>, <<4>>, <<16#1f, 5>>, <<16#bf, 16#81, 16#82, 3>>], S1), N = iolist_size(D),
    {Size, S3} = pick([<<1:1, 1:7, N:8>>, <<1:1, 2:7, N:16>>, <<1:1, 3:7, N:24>>, <<1:1, 4:7, N:32>>, <<1:1, 5:7, N:40>>, <<0:1, N:7>>, <<1:1, 0:7>>], S2),
    {[Tag, Size, D], S3};
one(cdr, S) -> {D, S1} = data(S), {Little, S2} = random(2, S1), N = iolist_size(D), {["GIOP", 1, 2, Little, 0, case Little of 1 -> <<N:32/little>>; 0 -> <<N:32>> end, D], S2};
one(fcgi, S) -> {D, S1} = data(S), {Fill, S2} = random(9, S1), {[<<1, 5, 1:16, (iolist_size(D)):16, Fill, 0>>, D, lists:duplicate(Fill, 0)], S2};
one(line, S) -> {D, S1} = pick(["a line", "", "a longer line with some words in it", "with\rreturn", "banana"], S), {E, S2} = pick(["\n", "\n", "\r\n", ""], S1), {[D, E], S2};
one(tpkt, S) -> {D, S1} = data(S), {[<<3, 0, (iolist_size(D) + 4):16>>, D], S1};
one(ssl_tls, S) ->
    {D, S1} = data(S), {Kind, S2} = pick([20, 21, 22, 23, old], S1),
    {case Kind of old -> [<<1:1, (iolist_size(D) + 3):15, 1, 3, 1>>, D]; _ -> [<<Kind, 3, 3, (iolist_size(D)):16>>, D] end, S2};
one(Type, S) when Type =:= http; Type =:= http_bin -> {L, S1} = start(S), {E, S2} = eol(S1), {[L, E], S2};
one(_, S) ->
    {Kind, S1} = random(8, S), {E, S2} = eol(S1),
    case Kind of
        0 -> {E, S2};
        1 -> {L, S3} = start(S2), {[L, E], S3};
        _ ->
            {Name, S3} = pick(["Host", "host", "HOST", "content-length", "Content-Type", "x-my-header", "X-FORWARDED-FOR", "ETag", "www-authenticate", "set-cookie2", "a", "1b-C", "",
                "with space", "na(me", "na\x7fme", "näme", lists:duplicate(50, $x), lists:duplicate(51, $x), "Keep-Alive", "keep--alive", "-a"], S2),
            {Gap, S4} = pick(["", " ", " ", "  ", "\t "], S3),
            {Value, S5} = pick(["example.org", "42", "", "text/html; charset=utf-8", "first\r\n second", "first\n\tsecond\r\n  third", "a:b", "trailing  "], S4),
            {[Name, ":", Gap, Value, E], S5}
    end.
eol(S) -> pick(["\r\n", "\r\n", "\r\n", "\n", "\r\n\r\n", ""], S).
start(S) ->
    {Kind, S1} = random(4, S), {V, S2} = pick(["HTTP/1.1", "HTTP/1.1", "HTTP/1.0", "HTTP/2.0", "HTTP/10.20", "HTTP/1", "HTTP/.1", "HTTP/1.", "http/1.1", "HTTP/99999999999.4294967297", "HTTP/0.9", "HTTP/1.1x", ""], S1),
    {Gap, S3} = pick([" ", " ", " ", "  ", "\t", ""], S2),
    case Kind of
        0 -> {Status, S4} = pick(["200", "404", "0", "", "99999999999", "20x"], S3), {Phrase, S5} = pick([" OK", " Not Found", "", " ", "  two  words "], S4), {[V, Gap, Status, Phrase], S5};
        _ ->
            {Method, S4} = pick(["GET", "POST", "PUT", "DELETE", "HEAD", "OPTIONS", "TRACE", "PATCH", "get", "GETS", "GE", "M-SEARCH", "", "A/B"], S3),
            {Target, S5} = pick(["/", "/index.html?a=b&c=d#e", "*", "**", "a", "http://example.org", "HTTP://example.org/path/x", "https://example.org:8080/x:y", "http://example.org:/", "http://example.org:80a/", "http://[::1]:4000/a",
                "http://[FEDC:BA98::3210]/", "http://[::1]", "http://[::1", "http://[::1]x:80/", "http://[::1]:", "http://:80", "http://", "https://", "mailto:someone", "example.org:443", "foo", ":", "a:b:c", "http:/a",
                "http://[a]b:c", "http://[1]:2:3", "http://a:1:2/", "http://a:99999999999", "https:///x"], S4),
            {[Method, Gap, Target, " ", V], S5}
    end.

data(S) -> pick(["", "a", "some data", <<0, 1, 2, 3, 4, 5, 6, 7, 8, 9>>, binary:copy(<<"0123456789">>, 13), binary:copy(<<"x">>, 300)], S).
