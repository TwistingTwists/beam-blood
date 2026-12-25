%% Random calls of OTP's `crypto`, whose library comes with the installation and knows nothing of this VM. compare.py runs this on OTP
%% and on the VM, both booted, and steps.erl says how. Where an answer has chance in it, only what is made of it is compared.
-module(secrets).
-compile([nowarn_deprecated_function]).
-export([again/0, one_round/1, secrets/0]).
-import(steps, [attempt/1, pick/2, random/2]).

secrets() -> {ok, _} = application:ensure_all_started(crypto), steps:print(?MODULE, 1000).
again() -> {ok, _} = application:ensure_all_started(crypto), steps:again(?MODULE).

one_round(S) ->
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {What, S1} = pick([hash, hash, hash_xof, hash_parts, hash_equals, mac, mac, macN, mac_parts, one_time, one_time, one_time, parts, parts, aead, aead, aead_open, aead_ready, exor, mod_pow, pbkdf2_hmac,
            bytes_to_integer, cipher_info, hash_info, eddsa, eddsa, agree, public, rsa_sign, rsa_verify, rsa_private, rsa_public, rsa_decrypt, srp, dh, ecdsa, oaep, pss, random], SI),
        {Args, S2} = arguments(What, S1),
        %% With a wrong argument `crypto_one_time_aead_init/4` of OTP 28.5 and 29.1.2 frees what it never made, and may take the BEAM down.
        {Call, S3} = if What =:= aead_ready -> {Args, S2}; true -> maybe_wrong(Args, S2) end,
        {{["crypto:", atom_to_list(What)], steps:number(S, I), {What, steps:plain(Call), steps:plain(attempt(fun() -> do(What, Call) end))}}, S3}
    end, S * 7919 + 1, lists:seq(1, 60)),
    Lines.

do(hash_parts, [H, Parts, More]) ->
    Open = lists:foldl(fun(P, C) -> crypto:hash_update(C, P) end, crypto:hash_init(H), Parts),
    {crypto:hash_final(Open), crypto:hash_final(crypto:hash_update(Open, More)), crypto:hash_final(Open)};
do(mac_parts, [T, Sub, Key, Parts, N]) ->
    Open = lists:foldl(fun(P, C) -> crypto:mac_update(C, P) end, crypto:mac_init(T, Sub, Key), Parts),
    case N of 0 -> crypto:mac_final(Open); _ -> crypto:mac_finalN(Open, N) end;
do(one_time, [C, Key, IV, Data, How]) ->
    X = crypto:crypto_one_time(C, Key, IV, Data, How),
    {X, attempt(fun() -> crypto:crypto_one_time(C, Key, IV, X, turned(How)) end)};
do(parts, [C, Key, IV, Parts, How]) ->
    S = crypto:crypto_init(C, Key, IV, How),
    {[crypto:crypto_update(S, P) || P <- Parts], attempt(fun() -> crypto:crypto_final(S) end), attempt(fun() -> crypto:crypto_get_data(S) end), attempt(fun() -> crypto:crypto_update(S, "x") end)};
do(aead, [C, Key, IV, Text, More, Size]) -> crypto:crypto_one_time_aead(C, Key, IV, Text, More, Size, true);
do(aead_open, [C, Key, IV, Text, More, Size, Harm]) ->
    {X, Tag} = crypto:crypto_one_time_aead(C, Key, IV, Text, More, Size, true),
    {crypto:crypto_one_time_aead(C, Key, IV, X, More, Tag, false), crypto:crypto_one_time_aead(C, Key, IV, harmed(X, Harm), More, Tag, false), crypto:crypto_one_time_aead(C, Key, IV, X, More, harmed(Tag, Harm), false)};
do(aead_ready, [C, Key, IV, Text, More, Size]) -> S = crypto:crypto_one_time_aead_init(C, Key, Size, true), [crypto:crypto_one_time_aead(S, IV, T, More) || T <- [Text, "", Text]];
do(eddsa, [Curve, Seed, Text, Harm]) ->
    {Pub, Priv} = crypto:generate_key(eddsa, Curve, Seed), S = crypto:sign(eddsa, none, Text, [Priv, Curve]),
    {Pub, Priv, S, crypto:verify(eddsa, none, Text, S, [Pub, Curve]), crypto:verify(eddsa, none, Text, harmed(S, Harm), [Pub, Curve])};
do(agree, [Curve, A, B]) ->
    {PubA, PrivA} = crypto:generate_key(ecdh, Curve, A), {PubB, PrivB} = crypto:generate_key(ecdh, Curve, B),
    {PubA, PrivA, crypto:compute_key(ecdh, PubB, PrivA, Curve), crypto:compute_key(ecdh, PubA, PrivB, Curve)};
do(public, [Type, Key]) -> crypto:privkey_to_pubkey(Type, Key);
do(rsa_sign, [H, Text, How]) -> crypto:sign(rsa, H, Text, private(), How);
do(rsa_verify, [H, Text, How, Harm]) ->
    S = crypto:sign(rsa, H, Text, private(), How),
    {crypto:verify(rsa, H, Text, S, public(), How), crypto:verify(rsa, H, Text, harmed(S, Harm), public(), How), crypto:verify(rsa, H, [Text, "x"], S, public(), How)};
do(rsa_private, [Text, How]) -> C = crypto:private_encrypt(rsa, Text, private(), How), {C, crypto:public_decrypt(rsa, C, public(), How)};
do(rsa_public, [Text]) -> C = crypto:public_encrypt(rsa, Text, public(), [{rsa_padding, rsa_no_padding}]), {C, crypto:private_decrypt(rsa, C, private(), [{rsa_padding, rsa_no_padding}])};
do(rsa_decrypt, [Text, How]) -> crypto:private_decrypt(rsa, Text, private(), How);
do(srp, [G, N, A, B, X, U, V]) ->
    {PubA, PrivA} = crypto:generate_key(srp, {user, [G, N, V]}, A), {PubB, PrivB} = crypto:generate_key(srp, {host, [crypto:mod_pow(G, X, N), G, N, V]}, B),
    {PubA, PrivA, PubB, PrivB, crypto:compute_key(srp, PubB, {PubA, PrivA}, {user, [X, N, G, V, U]}), crypto:compute_key(srp, PubA, {PubB, PrivB}, {host, [crypto:mod_pow(G, X, N), N, V, U]})};
do(dh, [Params, A, B]) ->
    %% The library may ignore the private keys that it was given and make others.
    {PubA, PrivA} = crypto:generate_key(dh, Params, A), {PubB, PrivB} = crypto:generate_key(dh, Params, B),
    Same = try crypto:compute_key(dh, PubB, PrivA, Params) =:= crypto:compute_key(dh, PubA, PrivB, Params) catch _:_ -> unlucky end,
    {Same =/= false, crypto:compute_key(dh, A, B, Params)};
do(ecdsa, [Curve, H, Text, Harm]) ->
    {Pub, Priv} = crypto:generate_key(ecdh, Curve), S = crypto:sign(ecdsa, H, Text, [Priv, Curve]),
    {byte_size(Pub), crypto:verify(ecdsa, H, Text, S, [Pub, Curve]), crypto:verify(ecdsa, H, [Text, Harm], S, [Pub, Curve])};
do(oaep, [Text, How]) -> C = crypto:public_encrypt(rsa, Text, public(), How), {byte_size(C), crypto:private_decrypt(rsa, C, private(), How)};
do(pss, [H, Text, How]) -> S = crypto:sign(rsa, H, Text, private(), How), {byte_size(S), crypto:verify(rsa, H, Text, S, public(), How)};
do(random, [N, From, To]) ->
    X = crypto:rand_uniform(From, To),
    Y = rand:uniform_s(100, crypto:rand_seed_alg_s(crypto_aes, <<"a seed">>)),
    {byte_size(crypto:strong_rand_bytes(N)), X >= From, X < To, element(1, Y)};
do(F, Args) -> apply(crypto, F, Args).

turned(How) when is_list(How) -> [case X of {encrypt, B} -> {encrypt, not B}; _ -> X end || X <- How];
turned(How) -> not How.
harmed(<<>>, _) -> <<1>>;
harmed(B, At) -> N = At rem byte_size(B), <<A:N/binary, X, C/binary>> = B, <<A/binary, (X bxor 1), C/binary>>.

%% Two primes that everybody knows, so this is no secret.
primes() -> {(1 bsl 521) - 1, (1 bsl 607) - 1}.
public() -> {P, Q} = primes(), [65537, P * Q].
private() -> {P, Q} = primes(), public() ++ [inverse(65537, (P - 1) * (Q - 1))].
inverse(A, M) -> {1, X, _} = extended(A, M), ((X rem M) + M) rem M.
extended(A, 0) -> {A, 1, 0};
extended(A, B) -> {G, X, Y} = extended(B, A rem B), {G, Y, X - (A div B) * Y}.

arguments(hash, S) -> some([fun a_hash/1, fun data/1], S);
arguments(hash_xof, S) -> some([one([shake128, shake256, shake256, foo]), fun data/1, fun(X) -> steps:random(600, X) end], S);
arguments(hash_parts, S) -> some([fun a_hash/1, fun parts/1, fun data/1], S);
arguments(hash_equals, S) -> {A, S1} = bytes(20, S), {B, S2} = pick([A, A, harmed(A, S rem 20), <<A/binary, 0>>, binary_to_list(A)], S1), {[A, B], S2};
arguments(mac, S) -> {[T, Sub, Key], S1} = a_mac(S), {D, S2} = data(S1), {case T of poly1305 -> [T, Key, D]; _ -> [T, Sub, Key, D] end, S2};
arguments(macN, S) -> {[T, Sub, Key], S1} = a_mac(S), {D, S2} = data(S1), {N, S3} = random(40, S2), {case T of poly1305 -> [T, Key, D, N]; _ -> [T, Sub, Key, D, N] end, S3};
arguments(mac_parts, S) -> {[T, Sub, Key], S1} = a_mac(S), {P, S2} = parts(S1), {N, S3} = pick([0, 0, 1, 10, 16, 40], S2), {[T, Sub, Key, P, N], S3};
arguments(one_time, S) -> {[C, K, V], S1} = a_cipher(S), {D, S2} = data(S1), {How, S3} = way(S2), {[C, K, V, D, How], S3};
arguments(parts, S) -> {[C, K, V], S1} = a_cipher(S), {D, S2} = parts(S1), {How, S3} = way(S2), {[C, K, V, D, How], S3};
arguments(aead, S) -> {[C, K, V], S1} = an_aead(S), {[D, M, N], S2} = some([fun data/1, fun data/1, one([16, 16, 16, 12, 8, 4, 5, 0])], S1), {[C, K, V, D, M, N], S2};
arguments(aead_ready, S) -> {{C, K, V}, S1} = pick(aeads(), S), {A, S2} = some([fun(X) -> bytes(K, X) end, fun(X) -> bytes(V, X) end, fun data/1, fun data/1, one([16, 16, 16, 12, 8, 4, 5, 0])], S1), {[C | A], S2};
arguments(aead_open, S) -> {A, S1} = arguments(aead, S), {H, S2} = random(1000, S1), {A ++ [H], S2};
arguments(exor, S) -> {N, S1} = random(80, S), some([fun(X) -> bytes(N, X) end, fun(X) -> bytes(N, X) end], S1);
arguments(mod_pow, S) -> some([fun a_number/1, fun a_number/1, fun a_number/1], S);
arguments(pbkdf2_hmac, S) -> some([one([sha, sha224, sha256, sha384, sha512, md5]), fun data/1, fun data/1, one([1, 2, 10, 100]), one([1, 16, 20, 32, 65])], S);
arguments(bytes_to_integer, S) -> {N, S1} = random(40, S), some([fun(X) -> bytes(N, X) end], S1);
arguments(cipher_info, S) -> {C, S1} = pick(ciphers() ++ aeads(), S), {[element(1, C)], S1};
arguments(hash_info, S) -> some([fun a_hash/1], S);
arguments(eddsa, S) -> {{C, N}, S1} = pick([{ed25519, 32}, {ed25519, 32}, {ed25519, 32}, {ed448, 57}, {ed448, 57}, {ed25519, 31}], S), {[K, T, H], S2} = some([fun(X) -> bytes(N, X) end, fun data/1, fun(X) -> random(200, X) end], S1), {[C, K, T, H], S2};
arguments(agree, S) ->
    {{C, N}, S1} = pick([{x25519, 32}, {x448, 56}, {secp256r1, 32}, {secp256r1, 31}, {secp384r1, 48}, {secp521r1, 65}, {brainpoolP256r1, 31}, {secp256k1, 32}, {sect163k1, 20}, {x25519, 31}], S),
    {[A, B], S2} = some([fun(X) -> bytes(N, X) end, fun(X) -> bytes(N, X) end], S1), {[C, A, B], S2};
arguments(public, S) ->
    {K, S1} = bytes(32, S), pick([[ecdsa, [K, secp256r1]], [ecdsa, [K, secp256k1]], [ecdsa, [K, foo]], [rsa, private()], [rsa, public()], [eddsa, [K, ed25519]]], S1);
arguments(rsa_sign, S) -> some([one([sha, sha224, sha256, sha384, sha512, md5, sha3_256, none, ripemd160]), fun data/1, one([[], [], [{rsa_padding, rsa_pkcs1_padding}], [{rsa_padding, rsa_x931_padding}], [{rsa_padding, rsa_no_padding}], [{foo, 1}]])], S);
arguments(rsa_verify, S) -> some([one([sha, sha256, sha512, md5]), fun data/1, one([[], [{rsa_padding, rsa_pkcs1_padding}], [{rsa_padding, rsa_x931_padding}]]), fun(X) -> random(200, X) end], S);
arguments(rsa_private, S) -> {N, S1} = pick([0, 1, 20, 100, 130, 131, 141], S), some([fun(X) -> bytes(N, X) end, one([[], [{rsa_padding, rsa_pkcs1_padding}], [{rsa_padding, rsa_no_padding}], rsa_pkcs1_padding])], S1);
arguments(rsa_public, S) -> {N, S1} = pick([0, 100, 140, 141, 141, 141, 142], S), some([fun(X) -> bytes(N, X) end], S1);
arguments(rsa_decrypt, S) -> {N, S1} = pick([0, 100, 141, 141, 141, 142], S), some([fun(X) -> {B, X1} = bytes(N, X), {harmed(<<0, B/binary>>, 0), X1} end, one([[], [{rsa_padding, rsa_pkcs1_oaep_padding}], [{rsa_padding, rsa_no_padding}]])], S1);
arguments(srp, S) -> {[A, B, X, U], S1} = some(lists:duplicate(4, fun(Y) -> bytes(24, Y) end), S), {V, S2} = pick(['3', '6', '6a'], S1), {[<<2>>, binary:encode_unsigned(element(1, primes())), A, B, X, U, V], S2};
arguments(dh, S) -> {[A, B], S1} = some([fun a_number/1, fun a_number/1], S), {G, S2} = pick([2, 5, 1], S1), {[[element(1, primes()), G], A, B], S2};
arguments(ecdsa, S) -> some([one([secp256r1, secp384r1, secp256k1, brainpoolP256r1, sect283k1, nothing]), one([sha, sha256, sha512]), fun data/1, one(["x", "", <<0>>])], S);
arguments(oaep, S) -> {N, S1} = pick([0, 1, 50, 99, 100, 130, 141], S), some([fun(X) -> bytes(N, X) end, one([[{rsa_padding, rsa_pkcs1_oaep_padding}], [{rsa_padding, rsa_pkcs1_oaep_padding}, {rsa_oaep_md, sha256}],
    [{rsa_padding, rsa_pkcs1_oaep_padding}, {rsa_oaep_label, <<"a label">>}, {rsa_mgf1_md, sha512}], [], [{rsa_padding, rsa_pkcs1_padding}]])], S1);
arguments(pss, S) -> some([one([sha, sha256, sha512]), fun data/1, one([[{rsa_padding, rsa_pkcs1_pss_padding}], [{rsa_padding, rsa_pkcs1_pss_padding}, {rsa_pss_saltlen, 20}], [{rsa_padding, rsa_pkcs1_pss_padding}, {rsa_pss_saltlen, -2}, {rsa_mgf1_md, sha}]])], S);
arguments(random, S) -> some([fun(X) -> random(100, X) end, fun(X) -> random(100, X) end, fun(X) -> {N, X1} = random(100000, X), {N + 100, X1} end], S).

some(Fs, S) -> lists:mapfoldl(fun(F, SI) -> F(SI) end, S, Fs).
one(List) -> fun(S) -> pick(List, S) end.
maybe_wrong(Args, S) ->
    case random(12, S) of
        {0, S1} -> {At, S2} = random(length(Args), S1), {X, S3} = pick([a, -1, 0, <<>>, "", "ab", <<1:3>>, [], [256], {}, 1 bsl 70, 1.5, make_ref(), self(), #{}, true], S2), {A, [_ | B]} = lists:split(At, Args), {A ++ [X | B], S3};
        {_, S1} -> {Args, S1}
    end.

a_hash(S) -> pick([md5, ripemd160, sha, sha224, sha256, sha256, sha384, sha512, sha512_224, sha512_256, sha3_224, sha3_256, sha3_384, sha3_512, shake128, shake256, blake2b, blake2s, sm3, foo], S).
a_mac(S) ->
    {T, S1} = pick([hmac, hmac, hmac, cmac, cmac, poly1305], S),
    case T of
        hmac -> some([one([hmac]), fun a_hash/1, fun data/1], S1);
        cmac -> {{C, K, _}, S2} = pick(ciphers(), S1), {Key, S3} = bytes(K, S2), {[cmac, C, Key], S3};
        poly1305 -> {Key, S2} = bytes(32, S1), {[poly1305, undefined, Key], S2}
    end.
ciphers() ->
    [{list_to_atom("aes_" ++ integer_to_list(8 * K) ++ M), K, V} || K <- [16, 24, 32], {M, V} <- [{"_cbc", 16}, {"_ctr", 16}, {"_ecb", 0}, {"_cfb8", 16}, {"_cfb128", 16}, {"_ofb", 16}]] ++
    [{chacha20, 32, 16}, {des_ede3_cbc, 24, 8}, {des_ede3_cfb, 24, 8}, {sm4_cbc, 16, 16}, {sm4_ctr, 16, 16}, {sm4_ecb, 16, 0}, {aes_cbc, 24, 16}, {aes_ctr, 32, 16}, {blowfish_cbc, 16, 8}, {rc4, 16, 0}, {foo, 16, 16}].
aeads() -> [{aes_128_gcm, 16, 12}, {aes_192_gcm, 24, 12}, {aes_256_gcm, 32, 12}, {aes_256_gcm, 32, 16}, {aes_128_ccm, 16, 13}, {aes_256_ccm, 32, 7}, {chacha20_poly1305, 32, 12}, {sm4_gcm, 16, 12}, {aes_gcm, 32, 12}].
a_cipher(S) -> with_key(ciphers(), S).
an_aead(S) -> with_key(aeads(), S).
with_key(All, S) ->
    {{C, K, V}, S1} = pick(All, S), {Off, S2} = case C of
        %% OTP takes a key of any size here and reads past the end of a short one.
        chacha20_poly1305 -> {0, S1};
        _ -> pick([0, 0, 0, 0, 0, 0, 0, 0, 1, -1], S1)
    end,
    {Key, S3} = bytes(max(0, K + Off), S2), {IV, S4} = bytes(V, S3), {[C, Key, IV], S4}.
way(S) ->
    pick([true, true, false, [{encrypt, true}], [{encrypt, true}, {padding, pkcs_padding}], [{encrypt, true}, {padding, pkcs_padding}], [{encrypt, true}, {padding, zero}], [{encrypt, true}, {padding, none}], [{encrypt, false}, {padding, pkcs_padding}],
        [{encrypt, true}, {padding, foo}], [{padding, zero}], [foo]], S).
a_number(S) -> {N, S1} = random(40, S), {B, S2} = bytes(N + 1, S1), pick([B, binary:decode_unsigned(B), binary:decode_unsigned(B)], S2).
parts(S) -> steps:many(5, fun data/1, S).
bytes(N, S) -> {L, S1} = lists:mapfoldl(fun(_, X) -> random(256, X) end, S, lists:seq(1, N)), {list_to_binary(L), S1}.

%% Bytes in one of the forms that a program may give them in.
data(S) ->
    {Size, S1} = pick([0, 1, 7, 15, 16, 16, 17, 31, 32, 48, 64, 100, 255, 256, 257, 300], S), {B, S2} = bytes(Size, S1), {Kind, S3} = random(60, S2), {At, S4} = random(Size + 1, S3),
    <<A:At/binary, C/binary>> = B,
    {case Kind of
        0 -> binary:copy(B, 100);
        1 -> [binary:copy(B, 80), B];
        K when K < 8 -> binary_to_list(B);
        K when K < 14 -> [A, binary_to_list(C)];
        K when K < 18 -> [[], [A | C]];
        K when K < 22 -> <<_:5, X/bits>> = <<0:5, B/binary>>, X;
        K when K < 28 -> C;
        _ -> B
    end, S4}.
