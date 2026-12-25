%% Random work with files and directories. compare.py runs this on OTP and on the VM, each in a directory of its own.
%% steps.erl says how.
%%
%% A round starts with an empty directory and two places for open files. After each step it looks at all there is in the
%% directory, so what a step does to it is compared, not only what the step answers.
-module(disk).
-export([again/0, disk/0, one_round/1]).
-import(steps, [attempt/1, in_another/1, many/3, pick/2, plain/1, random/2]).
-include_lib("kernel/include/file.hrl").

disk() -> steps:print(?MODULE, 500).
again() -> steps:again(?MODULE).

one_round(S) ->
    Top = "round",
    remove(Top), ok = prim_file:make_dir(Top),
    put(files, #{}),
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{F, Arguments, Do}, SJ} = step(SI),
        {Elsewhere, SK} = random(25, SJ),
        Said = case Elsewhere of 0 -> in_another(Do); _ -> attempt(Do) end,
        {{["file:", atom_to_list(F)], steps:number(S, I), {plain(Arguments), plain(Said), look(Top)}}, SK}
    end, S * 7919 + 1, lists:seq(1, 40)),
    [catch file:close(F) || F <- maps:values(get(files))],
    remove(Top),
    Lines.

remove(Path) ->
    case prim_file:read_link_info(Path) of
        {ok, #file_info{type = directory}} -> _ = prim_file:write_file_info(Path, #file_info{mode = 8#755}), {ok, L} = prim_file:list_dir_all(Path), [remove(join(Path, N)) || N <- L], ok = prim_file:del_dir(Path);
        {ok, _} -> ok = prim_file:delete(Path);
        {error, enoent} -> ok
    end.
join(A, B) when is_binary(B) -> <<(unicode:characters_to_binary(A))/binary, $/, B/binary>>;
join(A, B) when is_binary(A) -> <<A/binary, $/, (unicode:characters_to_binary(B))/binary>>;
join(A, B) -> A ++ [$/ | B].

%% All below a path: names, kinds, permissions, sizes, targets, contents.
look(Path) ->
    case prim_file:read_link_info(Path) of
        {ok, #file_info{type = directory, mode = M}} -> {directory, M, case prim_file:list_dir_all(Path) of {ok, L} -> [{N, look(join(Path, N))} || N <- lists:sort(L)]; E -> E end};
        {ok, #file_info{type = symlink}} -> prim_file:read_link_all(Path);
        {ok, #file_info{type = T, mode = M, size = N, links = K}} -> {T, M, N, K, case prim_file:read_file(Path) of {ok, B} -> erlang:phash2(B); E -> E end};
        E -> E
    end.

step(S0) ->
    {N, S} = random(56, S0), {P, S1} = path(S), {Q, S2} = path(S1), {Place, S3} = random(2, S2),
    F = maps:get(Place, get(files), none),
    With = fun(Name, Arguments, Do) -> {Name, [Place | Arguments], fun() -> case F of none -> none; _ -> Do() end end} end,
    case N of
        N when N < 7 -> {M, S4} = modes(S3), {{open, [Place, P, M], fun() -> open(Place, F, file:open(P, M)) end}, S4};
        N when N < 9 -> {With(close, [], fun() -> file:close(F) end), S3};
        N when N < 15 -> {D, S4} = data(S3), {With(write, [D], fun() -> file:write(F, D) end), S4};
        N when N < 18 -> {L, S4} = pick([0, 1, 10, 1000, 100000, -1, a], S3), {With(read, [L], fun() -> file:read(F, L) end), S4};
        18 -> {With(read_line, [], fun() -> [file:read_line(F), file:read_line(F)] end), S3};
        N when N < 22 -> {To, S4} = position(S3), {With(position, [To], fun() -> file:position(F, To) end), S4};
        22 -> {To, S4} = position(S3), {L, S5} = pick([0, 5, 5000], S4), {With(pread, [To, L], fun() -> file:pread(F, To, L) end), S5};
        23 -> {To, S4} = position(S3), {With(pread, [To], fun() -> file:pread(F, [{To, 3}, {2, 4}, {100000, 1}]) end), S4};
        24 -> {To, S4} = position(S3), {D, S5} = data(S4), {With(pwrite, [To, D], fun() -> file:pwrite(F, To, D) end), S5};
        25 -> {D, S4} = data(S3), {With(pwrite, [D], fun() -> file:pwrite(F, [{0, D}, {7, "seven"}]) end), S4};
        26 -> {With(truncate, [], fun() -> file:truncate(F) end), S3};
        27 -> {With(sync, [], fun() -> {file:sync(F), file:datasync(F)} end), S3};
        28 -> {How, S4} = pick([normal, sequential, random, will_need, dont_need, no_reuse, wrong], S3), {With(advise, [How], fun() -> file:advise(F, 0, 10, How) end), S4};
        29 -> {With(read_file_info, [], fun() -> case element(2, F) of prim_file -> info(file:read_file_info(F, [raw])); _ -> none end end), S3};
        N when N < 32 -> {{read_file, [P], fun() -> prim_file:read_file(P) end}, S3};
        N when N < 35 -> {D, S4} = data(S3), {{write_file, [P, D], fun() -> prim_file:write_file(P, D) end}, S4};
        35 -> {D, S4} = data(S3), {M, S5} = modes(S4), {{write_file, [P, D, M], fun() -> file:write_file(P, D, [raw | M]) end}, S5};
        N when N < 39 -> {{make_dir, [P], fun() -> prim_file:make_dir(P) end}, S3};
        39 -> {{del_dir, [P], fun() -> prim_file:del_dir(P) end}, S3};
        N when N < 42 -> {{delete, [P], fun() -> prim_file:delete(P) end}, S3};
        N when N < 44 -> {{rename, [P, Q], fun() -> prim_file:rename(P, Q) end}, S3};
        44 -> {{make_link, [P, Q], fun() -> prim_file:make_link(P, Q) end}, S3};
        N when N < 47 -> {T, S4} = pick(["a", "nowhere", "../round/dir", "b", <<"a">>, P], S3), {{make_symlink, [T, Q], fun() -> prim_file:make_symlink(T, Q) end}, S4};
        47 -> {{read_link, [P], fun() -> {prim_file:read_link(P), prim_file:read_link_all(P)} end}, S3};
        N when N < 50 -> {O, S4} = pick([[], [{time, posix}], [{time, universal}], [{time, wrong}], [wrong]], S3), {{read_file_info, [P, O], fun() -> {info(prim_file:read_file_info(P, O)), info(prim_file:read_link_info(P, O))} end}, S4};
        N when N < 53 -> {I, S4} = new_info(S3), {{write_file_info, [P, I], fun() -> {prim_file:write_file_info(P, I, [{time, posix}]), times(prim_file:read_file_info(P, [{time, posix}]))} end}, S4};
        53 -> {{list_dir, [P], fun() -> [case L of {ok, Names} -> {ok, lists:sort(Names)}; _ -> L end || L <- [prim_file:list_dir(P), prim_file:list_dir_all(P)]] end}, S3};
        54 -> {{set_cwd, [P], fun() -> {ok, Before} = prim_file:get_cwd(), Said = prim_file:set_cwd(P), {ok, Now} = prim_file:get_cwd(), ok = prim_file:set_cwd(Before), {Said, lists:nthtail(length(Before), Now)} end}, S3};
        55 -> {X, S4} = pick([a, 1, [a], [0, 1], {}, "a\0b", [1 bsl 30], <<1:3>>, <<"a", 0>>, "", <<>>], S3), {G, S5} = pick([read_file, make_dir, delete, del_dir, list_dir, read_link, read_link_info, read_file_info, set_cwd], S4), {{G, [X], fun() -> prim_file:G(X) end}, S5}
    end.

%% The file goes into its place. What was open there before is closed.
open(Place, Before, {ok, F}) -> case Before of none -> ok; _ -> file:close(Before) end, put(files, (get_files())#{Place => F}), {ok, element(1, F)};
open(_, _, Error) -> Error.
get_files() -> case get(files) of undefined -> #{}; M -> M end.

modes(S) ->
    {A, S1} = pick([[read], [write], [read, write], [append], [write, exclusive], [read, append], []], S), {B, S2} = pick([[], [], [binary], [binary], [read_ahead], [{read_ahead, 7}, binary], [delayed_write], [{delayed_write, 20, 5000}, binary], [compressed], [sync], [directory], [wrong]], S1),
    {[raw | A ++ B], S2}.
position(S) -> pick([0, 1, 5, 100, bof, cur, eof, {bof, 3}, {cur, 2}, {cur, -2}, {eof, -4}, {eof, 5}, -1, {bof, -1}, 1 bsl 70, a, {a, 1}], S).
path(S) ->
    {N, S1} = pick(["a", "a", "b", "b", "dir", "dir", "dir/a", "dir/b", "dir/dir", "link", "a/b", "nowhere/a", "ä€", <<"dir/a">>, <<"b">>, <<"ä"/utf8>>, ".", "dir/..", "dir/", ["di", $r], lists:duplicate(300, $n)], S),
    {if is_binary(N) -> <<"round/", N/binary>>; true -> ["round/", N] end, S1}.
data(S) ->
    {Kind, S1} = random(5, S),
    case Kind of
        0 -> pick([[], <<>>, a, [a], "ünicode €", [256], <<1:3>>], S1);
        1 -> {N, S2} = random(70000, S1), {binary:copy(<<N, "0123456789\r\n">>, N div 13), S2};
        2 -> {L, S2} = many(4, fun(X) -> pick([<<"piece">>, "text", $c, [[<<"deep">>]], binary:copy(<<"big">>, 40)], X) end, S1), {L, S2};
        _ -> pick([<<"hello\nworld\n">>, <<"line\r\nline">>, "text", <<0, 1, 2, 255>>, zlib:gzip("packed")], S1)
    end.

%% What is the same whenever and wherever it runs.
info({ok, #file_info{size = N, type = T, access = A, mode = M, links = K, uid = U, gid = G, atime = Since} = I}) ->
    Size = case T of directory -> directory; _ -> N end,
    {ok, Size, T, A, M, case T of directory -> directory; _ -> K end, U, G, if is_integer(Since) -> posix; true -> tuple_size(Since) end, tuple_size(I)};
info(X) -> X.
times({ok, #file_info{atime = A, mtime = M}}) -> {if A < 1600000000 -> A; true -> now end, if M < 1600000000 -> M; true -> now end};
times(X) -> X.
new_info(S) ->
    pick([#file_info{mode = 8#600}, #file_info{mode = 8#444}, #file_info{mode = 8#755}, #file_info{mode = 8#4711}, #file_info{atime = 1000000000, mtime = 1000000001}, #file_info{mtime = 1500000000}, #file_info{atime = 5, mtime = 7, mode = 8#640},
        #file_info{}, #file_info{mode = a}, #file_info{mtime = a}, wrong], S).
