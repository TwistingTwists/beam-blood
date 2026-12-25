%% What happens to a native library from its loading to its end. boot.py runs this; the libraries are made from renewed.c.
-module(library_life).
-export([go/0, errors/0, halting/0, crypto/0, asn1/0, trace_file/0, trace_ip/0, windows/0]).

say(What, Said) -> io:format("~s: ~p~n", [What, Said]).
in(Name) -> filename:join(os:getenv("LIBRARIES"), Name).

%% The module with a number, loaded in place of the one before.
version(N) -> version(N, "").
version(N, More) ->
    Text = "-module(renewed). -export([init/2, version/0, who/0, events/0, make/1, get/1, rest/1, at_halt/0]). -nifs([who/0, events/0, make/1, get/1, rest/1, at_halt/0]). " ++ More ++
        " version() -> " ++ integer_to_list(N) ++ ". init(Path, Info) -> erlang:load_nif(Path, Info). who() -> erlang. events() -> erlang:nif_error(none). "
        "make(_) -> erlang:nif_error(none). get(_) -> erlang:nif_error(none). rest(_) -> erlang:nif_error(none). at_halt() -> none. ",
    {ok, Tokens, _} = erl_scan:string(Text),
    {ok, renewed, Beam} = compile:forms(forms(Tokens, [], [])),
    code:load_binary(renewed, "renewed", Beam).
forms([], _, All) -> lists:reverse(All);
forms([{dot, _} = D | T], One, All) -> {ok, F} = erl_parse:parse_form(lists:reverse([D | One])), forms(T, [], [F | All]);
forms([H | T], One, All) -> forms(T, [H | One], All).

%% What a library was told lasts a moment after nothing uses it.
soon(F, X) -> soon(F, X, 200).
soon(F, X, 0) -> {F(), instead_of, X};
soon(F, X, N) -> case F() of X -> X; _ -> timer:sleep(5), soon(F, X, N - 1) end.

go() ->
    say("first", {version(1), renewed:who(), renewed:init(in("first"), 0), renewed:who(), renewed:events()}),
    say("again", renewed:init(in("first"), 0)),
    R = renewed:make(5),
    say("a resource", renewed:get(R)),
    say("the rest", renewed:rest({a, "b"})),
    say("an option outside of loading", renewed:at_halt()),
    say("second, not loaded", {version(2), renewed:who(), renewed:version()}),
    say("the upgrade fails", renewed:init(in("first"), 5)),
    say("which left it", renewed:who()),
    say("the upgrade", {renewed:init(in("first"), 0), renewed:who(), renewed:events()}),
    say("the resource of before", renewed:get(R)),
    say("purged", {code:purge(renewed), soon(fun renewed:events/0, "L+U=U=X"), renewed:get(R)}),
    %% Another library, which takes over the resources.
    say("third, another library", {version(3), renewed:init(in("second"), 0), renewed:events(), renewed:get(R)}),
    say("purged again", {code:purge(renewed), renewed:get(R), renewed:events()}),
    in_another(fun() -> renewed:make(6), ok end),
    say("after one has ended", soon(fun renewed:events/0, "U=e")),
    say("fourth, with one that has no upgrade", {version(4), renewed:init(in("without_upgrade"), 0), renewed:who()}),
    say("gone", {code:purge(renewed), code:delete(renewed), code:purge(renewed), code:is_loaded(renewed)}),
    say("it has no module but still ends", {R =:= R, version(5), renewed:init(in("second"), 0), try renewed:get(R) catch error:Why -> Why end, renewed:events()}),
    say("while a process still runs in it", begin
        Me = self(),
        P = spawn(fun() -> Me ! {self(), renewed:who()}, F = fun renewed:who/0, receive go -> Me ! {self(), try F() catch C:E -> {C, E} end} end end),
        A = receive {P, X} -> X end,
        B = {code:delete(renewed), code:soft_purge(renewed)}, P ! go,
        {A, B, receive {P, Y} -> Y after 1000 -> none end}
    end),
    halt().
in_another(Do) -> {P, M} = spawn_monitor(Do), receive {'DOWN', M, process, P, Why} -> Why end.

errors() ->
    {module, _} = version(1),
    [say(Name, renewed:init(in(Name), Info)) || {Name, Info} <- [{"none", 0}, {"broken", 0}, {"fails", 0}, {"more", 0}, {"other_version", 0}, {"of_another", 0}, {"first", 9}, {"first", -1}, {"no_library", 0}]],
    say("still", {renewed:who(), renewed:init(in("first"), 0), renewed:who(), renewed:events(), renewed:get(renewed:make(3))}),
    say("no nif", [begin {module, _} = version(N, More), Said = renewed:init(in("first"), 0), code:purge(renewed), Said end || {N, More} <- [{2, "-nifs([init/2]). "}, {3, "-export([more/3]). more(_, _, _) -> 1. "}]]),
    say("called from elsewhere", try erlang:load_nif(in("first"), 0) catch C:E -> {C, E} end),
    halt().

halting() ->
    {module, _} = version(1),
    say("loaded", {renewed:init(in("first"), at_halt), renewed:events()}),
    halt(3).

%% ---- OTP's own libraries, which do not know about any of this

crypto() ->
    {ok, _} = application:ensure_all_started(crypto),
    Text = <<"some text to work on">>, Key = <<1:256>>, IV = <<2:128>>, Long = binary:copy(Text, 5000),
    show("about", fun() -> {[{N, V} || {N, V, _} <- crypto:info_lib()], lists:sort(crypto:supports(hashs))} end),
    show("hashes", fun() -> [{H, crypto:hash(H, Text), erlang:phash2(crypto:hash(H, Long))} || H <- [sha, sha224, sha256, sha384, sha512, sha3_256, blake2b, md5]] end),
    show("in parts", fun() -> crypto:hash_final(lists:foldl(fun(_, C) -> crypto:hash_update(C, Text) end, crypto:hash_init(sha256), lists:seq(1, 1000))) end),
    show("an open hash used twice", fun() -> C = crypto:hash_update(crypto:hash_init(sha), Text), {crypto:hash_final(C), crypto:hash_final(crypto:hash_update(C, "x")), crypto:hash_final(C)} end),
    show("mac", fun() -> [crypto:mac(hmac, sha256, Key, Long), crypto:macN(hmac, sha512, Key, Text, 7), crypto:mac(cmac, aes_256_cbc, Key, Text), crypto:mac(poly1305, Key, Text)] end),
    show("ciphers", fun() -> [begin C = crypto:crypto_one_time(N, Key, IV, Text, [{encrypt, true}, {padding, pkcs_padding}]), {N, C, crypto:crypto_one_time(N, Key, IV, C, [{encrypt, false}, {padding, pkcs_padding}])} end
        || N <- [aes_256_cbc, aes_256_ctr, chacha20]] end),
    show("a long one", fun() -> S = crypto:crypto_init(aes_256_ctr, Key, IV, true), erlang:phash2([crypto:crypto_update(S, Long) || _ <- lists:seq(1, 10)]) end),
    show("with a tag", fun() ->
        {C, T} = crypto:crypto_one_time_aead(aes_256_gcm, Key, <<3:96>>, Text, "about it", true),
        {C, T, crypto:crypto_one_time_aead(aes_256_gcm, Key, <<3:96>>, C, "about it", T, false), crypto:crypto_one_time_aead(aes_256_gcm, Key, <<3:96>>, C, "about that", T, false)}
    end),
    show("keys", fun() ->
        {Pub, Priv} = crypto:generate_key(eddsa, ed25519, <<7:256>>), S = crypto:sign(eddsa, none, Text, [Priv, ed25519]),
        {A, B} = crypto:generate_key(ecdh, x25519, <<8:256>>), {D, E} = crypto:generate_key(ecdh, x25519, <<9:256>>),
        {Pub, S, crypto:verify(eddsa, none, Text, S, [Pub, ed25519]), crypto:verify(eddsa, none, "other", S, [Pub, ed25519]), crypto:compute_key(ecdh, D, B, x25519) =:= crypto:compute_key(ecdh, A, E, x25519), A}
    end),
    show("rsa", fun() ->
        {[N, _] = Pub, Priv} = crypto:generate_key(rsa, {1024, 65537}), S = crypto:sign(rsa, sha256, Text, Priv), C = crypto:public_encrypt(rsa, Text, Pub, [{rsa_padding, rsa_pkcs1_oaep_padding}]),
        {byte_size(N) =< 1024, crypto:verify(rsa, sha256, Text, S, Pub), crypto:private_decrypt(rsa, C, Priv, [{rsa_padding, rsa_pkcs1_oaep_padding}])}
    end),
    show("elliptic curves", fun() -> {P, Q} = crypto:generate_key(ecdh, secp256r1), S = crypto:sign(ecdsa, sha256, Text, [Q, secp256r1]), {byte_size(P), crypto:verify(ecdsa, sha256, Text, S, [P, secp256r1])} end),
    show("numbers", fun() -> {crypto:mod_pow(3, 1 bsl 200, 1000003), crypto:exor(Key, <<255:256>>), byte_size(crypto:strong_rand_bytes(100)), crypto:pbkdf2_hmac(sha256, "secret", "salt", 100, 32)} end),
    show("errors", fun() -> [try crypto:F(A, B) of X -> X catch error:E -> E end || {F, A, B} <- [{hash, none, Text}, {hash, sha, 5}, {mac, a, b}, {hash_update, make_ref(), Text}]] end),
    show("many processes", fun() ->
        Me = self(), All = [spawn(fun() -> Me ! {self(), lists:foldl(fun(_, H) -> crypto:hash(sha256, H) end, <<I:32>>, lists:seq(1, 500))} end) || I <- lists:seq(1, 50)],
        erlang:phash2([receive {P, H} -> H end || P <- All])
    end),
    halt().
show(What, Do) -> say(What, try Do() catch C:E:S -> {C, E, [{M, F} || {M, F, _, _} <- S]} end).

%% OTP's own windows, which live on the first thread of a program on macOS. None is ever shown.
windows() ->
    case code:which(wx) of non_existing -> say("there is no wx", none), halt(); _ -> ok end,
    W = wx:new([{silent_start, true}]),
    F = wxFrame:new(W, 7, "a title", [{size, {300, 200}}]),
    show("a frame", fun() -> {wxFrame:getTitle(F), wxWindow:getId(F), wxWindow:getSize(F), wxWindow:isShown(F)} end),
    P = wxPanel:new(F), B = wxButton:new(P, 11, [{label, "press"}]), T = wxTextCtrl:new(P, 12, [{value, "some text"}]),
    show("what is in it", fun() -> {wxButton:getLabel(B), wxTextCtrl:getValue(T), length(wxWindow:getChildren(P))} end),
    ok = wxTextCtrl:connect(T, command_text_updated, [{userData, own}]),
    ok = wxTextCtrl:setValue(T, "grüße"),
    show("an event", fun() -> receive {wx, Id, _, Data, Event} -> {Id, Data, Event} after 5000 -> none end end),
    I = wxImage:new(10, 10, binary:copy(<<1, 2, 3>>, 100)),
    show("an image", fun() -> {wxImage:getWidth(I), wxImage:getRed(I, 3, 3), erlang:md5(wxImage:getData(I)), wxImage:isOk(I)} end),
    show("batch", fun() -> wx:batch(fun() -> [wxWindow:setId(B, N) || N <- lists:seq(1, 300)], wxWindow:getId(B) end) end),
    show("wrong", fun() -> wxButton:getLabel(F) end),
    show("the end", fun() -> {wxFrame:destroy(F), wx:destroy()} end),
    halt().

%% The drivers of `dbg`, with terms as the emulator would send them.
traced(Port, X) -> port_command(Port, term_to_binary({trace, list_to_pid("<0.1.0>"), call, {m, f, [X]}})).
%% What the client of a trace reads, until there is no more.
read_trace(Kind, From) ->
    Me = self(),
    Client = dbg:trace_client(Kind, From, {fun(end_of_trace, All) -> Me ! {all, lists:reverse(All)}, []; ({trace, _, call, {m, f, [X]}}, All) -> [X | All]; (X, All) -> [X | All] end, []}),
    receive {all, All} -> catch dbg:stop_trace_client(Client), All after 5000 -> nothing end.
trace_file() ->
    P = (dbg:trace_port(file, "one"))(),
    Terms = [{N, lists:seq(1, N * 7 rem 300)} || N <- lists:seq(1, 1000)],
    [traced(P, T) || T <- Terms],
    show("flush", fun() -> port_control(P, $f, "") end),
    say("all are there", read_trace(file, "one") =:= Terms),
    show("wrong", fun() -> port_control(P, $x, "") end),
    show("closed", fun() -> port_close(P) end),
    %% Four files of which each begins anew after some bytes.
    W = (dbg:trace_port(file, {"many", wrap, ".log", 2000, 4}))(),
    [traced(W, T) || T <- Terms],
    show("closed", fun() -> port_close(W) end),
    say("files", [{F, filelib:file_size(F)} || F <- lists:sort(filelib:wildcard("many*"))]),
    Last = read_trace(file, {"many", wrap, ".log", 2000, 4}),
    say("the last are there", {length(Last), lists:suffix(Last, Terms)}),
    T = (dbg:trace_port(file, {"timed", wrap, ".log", {time, 100}, 3}))(),
    [begin traced(T, N), timer:sleep(60) end || N <- lists:seq(1, 8)],
    show("closed", fun() -> port_close(T) end),
    say("three at most", length(filelib:wildcard("timed*")) =< 3),
    show("no such place", fun() -> (dbg:trace_port(file, "/surely/not/there"))() end),
    say("drivers", [D || D <- element(2, erl_ddll:loaded_drivers()), lists:prefix("trace", D)]),
    %% What is not on the disk yet has to be there after the end.
    L = (dbg:trace_port(file, "last"))(), traced(L, last), halt().
trace_ip() ->
    process_flag(trap_exit, true),
    %% With a queue of less than seven the driver of OTP 28 and 29 reads memory that it has not set.
    P = (dbg:trace_port(ip, {0, 10}))(),
    <<0, Number:16>> = iolist_to_binary(port_control(P, $p, "")),
    show("taken", fun() -> (dbg:trace_port(ip, Number))() end),
    %% Another program is the client, for the driver of TCP has nothing to do with this.
    C = open_port({spawn, "nc 127.0.0.1 " ++ integer_to_list(Number)}, [binary, eof]),
    First = until_heard(P, C),
    [begin traced(P, X), timer:sleep(2) end || X <- [one, <<0:80000>>, "three", last]],
    say("heard", [case X of <<_:80000>> -> long; _ -> X end || {trace, _, _, {_, _, [X]}} <- heard(C, First), X =/= nobody]),
    port_close(P),
    say("closed", receive {C, eof} -> eof after 5000 -> nothing end),
    show("nobody is there", fun() -> iolist_to_binary(port_control(P, $p, "")) end),
    halt().
until_heard(P, C) -> traced(P, nobody), receive {C, {data, D}} -> D after 5 -> until_heard(P, C) end.
heard(C, All) -> heard(C, All, []).
heard(C, <<0, N:32, T:N/binary, More/binary>>, Had) ->
    case binary_to_term(T) of {trace, _, _, {_, _, [last]}} = X -> lists:reverse([X | Had]); X -> heard(C, More, [X | Had]) end;
heard(C, Part, Had) -> receive {C, {data, D}} -> heard(C, <<Part/binary, D/binary>>, Had) after 5000 -> {late, Had, byte_size(Part)} end.

asn1() ->
    Spec = ["DEFINITIONS AUTOMATIC TAGS ::= BEGIN Color ::= ENUMERATED { red, green, blue } ",
        "Item ::= SEQUENCE { id INTEGER, name UTF8String, tags SEQUENCE OF OCTET STRING, color Color OPTIONAL, flag BOOLEAN DEFAULT FALSE } ",
        "Tree ::= CHOICE { leaf INTEGER (0..1000), node SEQUENCE { left Tree, right Tree } } END"],
    [begin ok = file:write_file(N ++ ".asn1", [N, " ", Spec]), ok = asn1ct:compile(N, [How]) end || {N, How} <- [{"Tber", ber}, {"Tper", per}]],
    rand:seed(exsss, 1),
    All = [[one(M, T, V) || {T, V} <- [{'Item', item()}, {'Tree', tree(rand:uniform(6))}], M <- ['Tber', 'Tper']] || _ <- lists:seq(1, 500)],
    [io:format("~p ~p~n", [I, erlang:phash2(X, 1 bsl 32)]) || {I, X} <- lists:enumerate(All)],
    halt().
one(M, T, V) ->
    {ok, B} = M:encode(T, V),
    {ok, V} = M:decode(T, B),
    {B, try M:decode(T, binary:part(B, 0, rand:uniform(byte_size(B)) - 1)) of {error, {asn1, {Why, _}}} -> {error, Why}; X -> X catch C:E -> {C, E} end}.
item() ->
    {'Item', rand:uniform(3) * (1 bsl rand:uniform(200)) - 1000, list_to_binary([rand:uniform(26) + $a - 1 || _ <- lists:seq(1, rand:uniform(40))]), [rand:bytes(rand:uniform(300)) || _ <- lists:seq(1, rand:uniform(5))],
        lists:nth(rand:uniform(4), [asn1_NOVALUE, red, green, blue]), rand:uniform(2) =:= 1}.
tree(0) -> {leaf, rand:uniform(1000)};
tree(N) -> case rand:uniform(4) of 1 -> {leaf, rand:uniform(1000)}; _ -> {node, {'Tree_node', tree(N - 1), tree(N - 1)}} end.
