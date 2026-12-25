%% Random work with files in memory, which are ports of the driver `ram_file_drv`. compare.py runs this on OTP and on the VM. steps.erl says how.
-module(ram).
-export([again/0, ram/0, one_round/1]).
-import(steps, [attempt/1, many/3, pick/2, plain/1, random/2]).

ram() -> steps:print(?MODULE, 1000).
again() -> steps:again(?MODULE).

%% Two files at once, for `copy`. Only the process that has opened one can use it: any other would wait for ever. After each step all that is in both is compared, and where they are.
one_round(S) ->
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{F, Arguments, Do}, SJ} = step(SI),
        {{["ram:", atom_to_list(F)], steps:number(S, I), {plain(Arguments), plain(attempt(Do)), [look(P) || P <- [1, 2]]}}, SJ}
    end, S * 7919 + 1, lists:seq(1, 60)),
    [catch file:close(erase(P)) || P <- [1, 2]],
    Lines.
look(P) -> case get(P) of undefined -> none; F -> {ram_file:get_size(F), attempt(fun() -> ram_file:get_file(F) end), attempt(fun() -> file:position(F, cur) end)} end.

step(S0) ->
    {P, S1} = pick([1, 1, 2], S0),
    {What, S2} = pick([open, read, read, write, write, position, position, pread, pread_many, pwrite, pwrite, pwrite_many, truncate, copy, size, advise, allocate, sync, block, line, close, uncompress], S1),
    case get(P) of
        undefined -> open(P, S2);
        F -> step(What, P, F, S2)
    end.
open(P, S) ->
    {Data, S1} = data(S), {Modes, S2} = modes(S1),
    {{open, [Data, Modes], fun() -> case file:open(Data, Modes) of {ok, F} -> close(P), put(P, F), opened; Error -> Error end end}, S2}.
close(P) -> case erase(P) of undefined -> none; F -> file:close(F) end.

step(open, P, _, S) -> open(P, S);
step(close, P, _, S) -> {{close, [], fun() -> close(P) end}, S};
step(read, _, F, S) -> {N, S1} = amount(S), {{read, [N], fun() -> file:read(F, N) end}, S1};
step(line, _, F, S) -> {{read_line, [], fun() -> file:read_line(F) end}, S};
step(write, _, F, S) -> {D, S1} = data(S), {{write, [D], fun() -> file:write(F, D) end}, S1};
step(position, _, F, S) -> {At, S1} = position(S), {{position, [At], fun() -> file:position(F, At) end}, S1};
step(pread, _, F, S) -> {At, S1} = place(S), {N, S2} = amount(S1), {{pread, [At, N], fun() -> file:pread(F, At, N) end}, S2};
step(pread_many, _, F, S) -> {L, S1} = many(3, fun(SI) -> {At, SJ} = place(SI), {N, SK} = amount(SJ), {{At, N}, SK} end, S), {{pread_many, [L], fun() -> file:pread(F, L) end}, S1};
step(pwrite, _, F, S) -> {At, S1} = near(S), {D, S2} = data(S1), {{pwrite, [At, D], fun() -> file:pwrite(F, At, D) end}, S2};
step(pwrite_many, _, F, S) -> {L, S1} = many(3, fun(SI) -> {At, SJ} = near(SI), {D, SK} = data(SJ), {{At, D}, SK} end, S), {{pwrite_many, [L], fun() -> file:pwrite(F, L) end}, S1};
step(truncate, _, F, S) ->
    %% Behind the end OTP gives the file a size for which it has no memory, and then reads what is there.
    {{truncate, [], fun() -> {ok, Now} = file:position(F, cur), {ok, Size} = ram_file:get_size(F), [file:position(F, eof) || Now > Size], file:truncate(F) end}, S};
step(copy, P, F, S) -> {N, S1} = pick([infinity, infinity, 0, 1, 100, -1, a], S), G = get(3 - P), {{copy, [N], fun() -> case G of undefined -> none; _ -> file:copy(F, G, N) end end}, S1};
step(size, _, F, S) -> {{size, [], fun() -> {ram_file:get_size(F), file:read_file_info(F)} end}, S};
step(advise, _, F, S) -> {How, S1} = pick([normal, random, sequential, will_need, dont_need, no_reuse, other], S), {At, S2} = place(S1), {{advise, [At, How], fun() -> file:advise(F, At, 10, How) end}, S2};
step(allocate, _, F, S) -> {At, S1} = near(S), {N, S2} = amount(S1), {{allocate, [At, N], fun() -> file:allocate(F, At, N) end}, S2};
step(sync, _, F, S) -> {{sync, [], fun() -> {file:sync(F), file:datasync(F)} end}, S};
step(uncompress, P, _, S) ->
    {D, S1} = data(S),
    {{uncompress, [D], fun() -> B = iolist_to_binary(D), {ok, G} = file:open(zlib:gzip(B), [ram, read, write, binary]), Said = {uncompress(G), ram_file:get_file(G) =:= {ok, B}, uncompress(G)}, file:close(G), {Said, P} end}, S1};
%% A size and a place, and what is there: how `disk_log` and `dets` read.
step(block, _, F, S) ->
    {At, S1} = near(S), {D, S2} = data(S1), {Most, S3} = pick([10, 5000], S2),
    {{block, [At, D, Most], fun() -> B = iolist_to_binary(D), file:pwrite(F, max(At, 0), [<<(byte_size(B)):32, (max(At, 0) + 8):32>>, B]), file:ipread_s32bu_p32bu(F, max(At, 0), Most) end}, S3}.
uncompress(F) -> case erlang:function_exported(ram_file, uncompress, 1) of true -> apply(ram_file, uncompress, [F]); false -> none end.

modes(S) -> pick([[ram, read], [ram, write], [ram, read, write], [ram, read, write], [ram, read, write, binary], [ram, read, write, binary], [ram, binary], [ram], [ram, append], [ram, read, write, binary, raw], [ram, other], [ram, compressed, read]], S).
amount(S) -> pick([0, 1, 2, 7, 50, 1000, 100000, -1, a, 1 bsl 31], S).
place(S) -> case random(6, S) of {0, S1} -> pick([-1, a, 1 bsl 31, (1 bsl 31) - 1, bof, eof, {eof, -3}], S1); {_, S1} -> random(300, S1) end.
near(S) -> case random(9, S) of {0, S1} -> pick([-1, 0, 5000, 1 bsl 31], S1); {_, S1} -> random(300, S1) end.
position(S) -> pick([0, 1, 5, 100, 1000, bof, cur, eof, {bof, 3}, {bof, -1}, {cur, 2}, {cur, -2}, {cur, 0}, {eof, -4}, {eof, 5}, -1, 1 bsl 31, 1 bsl 70, a, {a, 1}], S).
data(S) ->
    {What, S1} = random(8, S), {N, S2} = random(300, S1),
    case What of
        0 -> pick([[], <<>>, [300], a, [a], [$a | b], <<1:3>>, [$x | <<"y">>]], S2);
        1 -> {lists:duplicate(N, $a + N rem 26), S2};
        2 -> {["some ", <<"parts ">>, [integer_to_list(N), $\n | <<"more">>]], S2};
        3 -> <<_:3/binary, Part/binary>> = binary:copy(<<"text ">>, N + 1), {Part, S2};
        4 -> {binary:copy(<<"line\n">>, N * 10), S2};
        _ -> {<< <<(I * N)>> || <<I>> <= binary:part(list_to_binary(lists:seq(0, 255)), 0, N rem 256) >>, S2}
    end.
