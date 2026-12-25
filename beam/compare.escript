#!/usr/bin/env escript
%%! +S 4:4
%% Compares what the Blood program says about `.beam` files with what OTP's own tools say.
%%
%%   escript beam/compare.escript CLI USAGE.tsv NAME=DIRECTORY...
%%
%% CLI is the built `beam.cli`. Each NAME=DIRECTORY adds the `.beam` files in that directory to the
%% group NAME. USAGE.tsv gets the opcode counts of the groups; `-` writes none.
%%
%% The official side is made here from:
%%   - `beam_lib` for the chunk list, atoms, imports, exports, locals and literals,
%%   - `beam_disasm` for the lambdas and every instruction,
%%   - `beam_opcodes` for names, numbers and arities.
%% The few fields no official function returns (the fixed fields at the start of `Code`, `Line`, `Type`
%% and `AtU8`) are read with bit syntax, the way `beam_disasm` itself does it.
-mode(compile).

%% Blood and Erlang start from the same number, see `empty_scan` in code.blood.
-define(DIGEST_START, 2166136261).

main([Cli, Usage | Specs]) when Specs =/= [] ->
    open_disassembler(),
    Groups = groups(Specs),
    Files = [F || {_, Fs} <- Groups, F <- Fs],
    {Took, Theirs} = timer:tc(fun() -> run_blood(Cli, Files) end, millisecond),
    length(Theirs) =:= length(Files) orelse halt_with("the program answered for ~b of ~b files", [length(Theirs), length(Files)]),
    Results = parallel(fun compare/1, lists:zip(Files, Theirs)),
    Different = [R || {_, {different, _}} = R <- Results],
    [io:format("different ~ts~n~ts", [F, Why]) || {F, {different, Why}} <- Different],
    [io:format("~s: ~b files~n", [Name, length(Fs)]) || {Name, Fs} <- Groups],
    Instructions = lists:sum([N || {_, {equal, N}} <- Results]),
    io:format("compared ~b, equal ~b, different ~b, instructions in the equal ones ~b~n",
              [length(Files), length(Files) - length(Different), length(Different), Instructions]),
    io:format("the Blood program took ~b ms for all files, start and printing included~n", [Took]),
    Usage =:= "-" orelse write_usage(Usage, Groups, maps:from_list(lists:zip(Files, Theirs))),
    halt(case Different of [] -> 0; _ -> 1 end);
main(_) ->
    halt_with("usage: compare.escript CLI USAGE.tsv NAME=DIRECTORY...", []).

halt_with(Format, Args) ->
    io:format(standard_error, Format ++ "~n", Args),
    halt(2).

%% [{Name, [File]}], names in the order of their first mention.
groups(Specs) ->
    Pairs = [case string:split(S, "=") of
                 [Name, Dir] -> {Name, lists:sort(filelib:wildcard(filename:join(Dir, "*.beam")))};
                 _ -> halt_with("not NAME=DIRECTORY: ~ts", [S])
             end || S <- Specs],
    Names = lists:uniq([Name || {Name, _} <- Pairs]),
    [{Name, lists:append([Fs || {N, Fs} <- Pairs, N =:= Name])} || Name <- Names].

%% All files in one process. The answer is one binary per file, without its `file` and `end` lines.
run_blood(Cli, Files) ->
    Port = open_port({spawn_executable, Cli}, [{args, Files}, binary, stream, exit_status, use_stdio]),
    {Out, Status} = collect(Port, []),
    %% 1 only says that some file was refused. That shows up as a difference below.
    Status =< 1 orelse halt_with("the program ended with status ~b", [Status]),
    Parts = binary:split(Out, <<"\nend\n">>, [global]),
    [begin
         [<<"file ", Path/binary>>, Summary] = binary:split(P, <<"\n">>),
         Path =:= word(unicode:characters_to_binary(F)) orelse halt_with("answers are out of order at ~ts", [F]),
         <<Summary/binary, "\n">>
     end || {P, F} <- lists:zip([P || P <- Parts, P =/= <<>>], Files)].

collect(Port, Acc) ->
    receive
        {Port, {data, D}} -> collect(Port, [D | Acc]);
        {Port, {exit_status, S}} -> {iolist_to_binary(lists:reverse(Acc)), S}
    end.

compare({File, Theirs}) ->
    case try {ok, official(File)} catch C:R:S -> {error, {C, R, hd(S)}} end of
        {ok, {Theirs, N}} -> {File, {equal, N}};
        {ok, {Ours, _}} -> {File, {different, first_difference(lines(Ours), lines(Theirs))}};
        {error, Why} -> {File, {different, io_lib:format("  official tools failed: ~0P~n  blood: ~ts~n", [Why, 20, hd(lines(Theirs))])}}
    end.

lines(B) -> binary:split(B, <<"\n">>, [global]).

first_difference([L | A], [L | B]) -> first_difference(A, B);
first_difference(A, B) ->
    First = fun([]) -> <<"(nothing)">>; ([L | _]) -> L end,
    io_lib:format("  official: ~ts~n  blood:    ~ts~n", [First(A), First(B)]).

%%% The official summary

official(File) ->
    {ok, Bin} = file:read_file(File),
    {ok, {Module, Chunks}} =
        beam_lib:chunks(Bin, [atoms, indexed_imports, labeled_exports, labeled_locals, literals,
                              "AtU8", "Code", "ExpT", "LocT", "StrT", "FunT", "LitT", "Line", "Type"],
                        [allow_missing_chunks]),
    C = maps:from_list(Chunks),
    Atoms = maps:get(atoms, C),
    ByNumber = maps:from_list(Atoms),
    <<Count:32/signed, _/binary>> = maps:get("AtU8", C),
    true = length(Atoms) =:= abs(Count),
    {chunks, Info} = lists:keyfind(chunks, 1, beam_lib:info(Bin)),
    Literals = maps:get(literals, C),
    {Scan, N} = scan(Bin, C, length(Atoms)),
    {iolist_to_binary(
       [line("module", [{word, atom_to_binary(Module)}]),
        [line("chunk", [{word, list_to_binary(Id)}, At, Size]) || {Id, At, Size} <- Info],
        line("atoms", [length(Atoms), case Count < 0 of true -> long; false -> classic end]),
        [line("atom", [I, {word, atom_to_binary(A)}]) || {I, A} <- Atoms],
        line("imports", [length(maps:get(indexed_imports, C))]),
        [line("import", [I, {word, atom_to_binary(M)}, {word, atom_to_binary(F)}, A])
         || {I, M, F, A} <- lists:keysort(1, renumber(maps:get(indexed_imports, C)))],
        entries("export", maps:get("ExpT", C), maps:get(labeled_exports, C), ByNumber),
        entries("local", maps:get("LocT", C), maps:get(labeled_locals, C), ByNumber),
        lambdas(maps:get("FunT", C), Atoms),
        line("strings", [byte_size(maps:get("StrT", C))]),
        literals(maps:get("LitT", C), Literals),
        case maps:get("Line", C) of
            missing_chunk -> "lines -\n";
            <<V:32, Fl:32, Is:32, Ls:32, Fs:32, _/binary>> -> line("lines", [V, Fl, Is, Ls, Fs])
        end,
        case maps:get("Type", C) of
            missing_chunk -> "types -\n";
            <<V1:32, Ts:32, _/binary>> -> line("types", [V1, Ts])
        end,
        Scan]), N}.

line(What, Fields) ->
    [What, [[$\s, case F of
                      {word, B} -> word(B);
                      _ when is_integer(F) -> integer_to_binary(F);
                      _ when is_atom(F) -> atom_to_binary(F)
                  end] || F <- Fields], $\n].

word(Bytes) ->
    << <<(if B > 32, B < 127, B =/= $\\ -> <<B>>; true -> iolist_to_binary(io_lib:format("\\x~2.16.0b", [B])) end)/binary>>
       || <<B>> <= Bytes >>.

%% `beam_lib` numbers imports from 1; the code numbers them from 0.
renumber(Imports) -> [{I - 1, M, F, A} || {I, M, F, A} <- Imports].

%% `beam_lib` sorts these tables, and the Blood summary keeps the order of the file. So the order is
%% read from the raw chunk, and must hold exactly the entries `beam_lib` returned.
entries(What, missing_chunk, missing_chunk, _) -> line(What ++ "s", ['-']);
entries(What, <<N:32, Table/binary>>, Official, Atoms) ->
    Es = [{maps:get(F, Atoms), A, L} || <<F:32, A:32, L:32>> <= Table],
    N = length(Es),
    true = lists:sort(Es) =:= lists:sort(Official),
    [line(What ++ "s", [N]) | [line(What, [{word, atom_to_binary(F)}, A, L]) || {F, A, L} <- Es]].

lambdas(missing_chunk, _) -> "lambdas -\n";
lambdas(Chunk, Atoms) ->
    Ls = open_disasm:beam_disasm_lambdas(Chunk, gb_trees:from_orddict(Atoms)),
    [line("lambdas", [length(Ls)])
     | [line("lambda", [{word, atom_to_binary(F)}, A, L, I, Free, Uniq]) || {_, {F, A, L, I, Free, Uniq}} <- Ls]].

literals(missing_chunk, missing_chunk) -> "literals -\n";
literals(<<0:32, Table/binary>>, Ls) -> line("literals", [length(Ls), byte_size(Table), erlang:adler32(Table), plain]);
literals(<<Size:32, Packed/binary>>, Ls) ->
    Table = zlib:uncompress(Packed),
    Size = byte_size(Table),
    line("literals", [length(Ls), Size, erlang:adler32(Table), zlib]).

%%% Instructions

%% `beam_disasm` replaces numbers by what they stand for, which loses the numbers. Its decoder takes
%% the tables as arguments, though. Given tables where number N stands for N, it returns every operand
%% as it is in the file.
scan(Bin, C, Atoms) ->
    <<Size:32, Set:32, Max:32, Labels:32, Functions:32, _/binary>> = Code = maps:get("Code", C),
    <<_:32, _:Size/binary, Stream/binary>> = Code,
    Literals = case maps:get(literals, C) of missing_chunk -> 0; Ls -> length(Ls) end,
    Types = case maps:get("Type", C) of <<_:32, Ts:32, _/binary>> -> Ts; _ -> 0 end,
    Is = open_disasm:disasm_code(binary_to_list(Stream), numbers(1, Atoms), numbers(0, Literals - 1), numbers(0, Types - 1)),
    N = length(Is),
    %% The public function must have seen as many. It leaves out the final `int_code_end`.
    N = 1 + public_count(Bin),
    {Digest, Operands, Histogram} = lists:foldl(fun instruction/2, {?DIGEST_START, 0, #{}}, Is),
    {[line("code", [Size, Set, Max, Labels, Functions]),
      line("instructions", [N, Operands, Digest]),
      [begin {Op, Arity} = beam_opcodes:opname(I), line("op", [I, Op, Arity, K]) end
       || {I, K} <- lists:sort(maps:to_list(Histogram))]], N}.

numbers(From, To) -> gb_trees:from_orddict([{I, I} || I <- lists:seq(From, To)]).

public_count(Bin) ->
    {beam_file, _, _, _, _, Functions} = beam_disasm:file(Bin),
    lists:sum([length(beam_disasm:function__code(F)) || F <- Functions]).

instruction({Name, Args}, {D0, Os, H}) ->
    I = number(Name),
    {D, N} = operands(Args, {mix(D0, I), 0}),
    {D, Os + N, maps:update_with(I, fun(K) -> K + 1 end, 1, H)}.

%% The number of an opcode by name. `gen_opcodes.escript` checks that names are unique.
number(Name) ->
    case get(opcode_numbers) of
        undefined ->
            put(opcode_numbers, maps:from_list(opcodes(1))),
            number(Name);
        Map -> map_get(Name, Map)
    end.

opcodes(N) ->
    try beam_opcodes:opname(N) of {Name, _} -> [{Name, N} | opcodes(N + 1)] catch error:badarg -> [] end.

%% The shape of the arguments differs between instructions with a list: `beam_disasm` nests them in
%% tuples of its own. Whatever is not an operand is a wrapper, and its elements are visited in order.
operands({{z, 1}, {u, N}, Items}, Acc) -> operands(Items, value(9, N, Acc));
operands(L, Acc) when is_list(L) -> lists:foldl(fun operands/2, Acc, L);
operands(nil, Acc) -> value(2, 0, Acc);
operands({u, {alloc, L}}, Acc) ->
    lists:foldl(fun({K, N}, A) -> value(0, N, value(0, case K of words -> 0; floats -> 1; funs -> 2 end, A)) end,
                value(11, length(L), Acc), L);
operands({u, N}, Acc) -> value(0, N, Acc);
operands({i, N}, Acc) when N >= -(1 bsl 63), N < 1 bsl 63 -> value(1, N, Acc);
operands({i, N}, Acc) ->
    Bytes = signed_bytes(N, 9),
    {D, K} = value(15, byte_size(Bytes), Acc),
    {lists:foldl(fun(B, A) -> mix(A, B) end, D, binary_to_list(Bytes)), K};
operands({atom, N}, Acc) -> value(3, N, Acc);
operands({x, N}, Acc) -> value(4, N, Acc);
operands({y, N}, Acc) -> value(5, N, Acc);
operands({f, N}, Acc) -> value(6, N, Acc);
operands({h, N}, Acc) -> value(7, N, Acc);
operands({float, F}, Acc) -> <<N:64>> = <<F/float>>, value(8, N, Acc);
operands({fr, N}, Acc) -> value(10, N, Acc);
operands({literal, N}, Acc) -> value(12, N, Acc);
operands({tr, {x, R}, T}, Acc) -> typed(13, R, T, Acc);
operands({tr, {y, R}, T}, Acc) -> typed(14, R, T, Acc);
operands(T, Acc) when is_tuple(T), is_tuple(element(1, T)) -> wrapped(tuple_to_list(T), Acc).

%% The last three elements of a wrapper are the list itself.
wrapped([{z, 1}, {u, _} = N, Items], Acc) -> operands({{z, 1}, N, Items}, Acc);
wrapped([X | Rest], Acc) -> wrapped(Rest, operands(X, Acc));
wrapped([], Acc) -> Acc.

value(Kind, N, {D, Count}) -> {mix(mix(mix(D, Kind), N band 16#ffffffff), (N bsr 32) band 16#ffffffff), Count + 1}.

typed(Kind, R, T, Acc) ->
    {D, Count} = value(Kind, T, value(Kind, R, Acc)),
    {D, Count - 1}.

mix(D, Word) -> ((D bxor Word) * 16777619) band 16#ffffffff.

signed_bytes(N, Size) ->
    Bits = Size * 8,
    if N >= -(1 bsl (Bits - 1)), N < 1 bsl (Bits - 1) -> <<N:Bits>>; true -> signed_bytes(N, Size + 1) end.

%% `disasm_code/4` and `beam_disasm_lambdas/2` are not exported. This compiles OTP's own source of
%% `beam_disasm`, unchanged but for its name and with everything exported.
open_disassembler() ->
    Src = filename:join([code:lib_dir(compiler), "src"]),
    {ok, Forms} = epp:parse_file(filename:join(Src, "beam_disasm.erl"), [{includes, [Src]}]),
    Renamed = [case F of {attribute, L, module, beam_disasm} -> {attribute, L, module, open_disasm}; _ -> F end || F <- Forms],
    {ok, open_disasm, Code} = compile:forms(Renamed, [export_all, nowarn_export_all]),
    {module, open_disasm} = code:load_binary(open_disasm, "open_disasm", Code).

%%% Opcode usage

write_usage(To, Groups, Summaries) ->
    Counted = [{Name, [ops(maps:get(F, Summaries)) || F <- Fs]} || {Name, Fs} <- Groups],
    All = lists:append([Os || {_, Os} <- Counted]),
    Sum = fun(Os) -> lists:foldl(fun(O, A) -> maps:merge_with(fun(_, X, Y) -> X + Y end, O, A) end, #{}, Os) end,
    PerGroup = [{Name, Sum(Os)} || {Name, Os} <- Counted],
    Totals = Sum(All),
    InFiles = Sum([maps:map(fun(_, _) -> 1 end, O) || O <- All]),
    Total = lists:sum(maps:values(Totals)),
    Ranked = lists:sort(fun({I, A}, {J, B}) -> {-A, I} =< {-B, J} end, maps:to_list(Totals)),
    {Rows, _} = lists:mapfoldl(
        fun({Rank, {I, K}}, Before) ->
            {Op, Arity} = beam_opcodes:opname(I),
            Sofar = Before + K,
            {[lists:join($\t, [integer_to_list(Rank), integer_to_list(I), atom_to_list(Op), integer_to_list(Arity),
                               integer_to_list(K), percent(K, Total), percent(Sofar, Total), integer_to_list(maps:get(I, InFiles))
                               | [integer_to_list(maps:get(I, G, 0)) || {_, G} <- PerGroup]]), $\n], Sofar}
        end, 0, lists:enumerate(Ranked)),
    Known = length(opcodes(1)),
    Current = length([1 || {Name, N} <- opcodes(1), {_, Arity} <- [beam_opcodes:opname(N)], accepted(Name, Arity)]),
    Facts = [["# opcode numbers known to OTP ", integer_to_list(Known), $\n],
            ["# of these accepted by its assembler ", integer_to_list(Current), $\n],
            ["# files ", integer_to_list(length(All)), $\n],
            ["# instructions ", integer_to_list(Total), $\n],
            ["# distinct opcodes in these files ", integer_to_list(length(Ranked)), $\n],
            [["# most frequent opcodes that cover ", Label, "% of instructions ", integer_to_list(covering(Ranked, Total, PerMille)), $\n]
             || {Label, PerMille} <- [{"90", 900}, {"99", 990}, {"99.9", 999}]],
            %% A single opcode that is missing keeps a whole file from loading, so this is the number a
            %% loader has to look at.
            [["# most frequent opcodes that hold all opcodes of ", Label, "% of files ", integer_to_list(loading(Ranked, All, PerMille)), $\n]
             || {Label, PerMille} <- [{"50", 500}, {"90", 900}, {"99", 990}, {"100", 1000}]]],
    Columns = ["rank", "opcode", "name", "arity", "count", "percent", "cumulative_percent", "files" | [Name || {Name, _} <- PerGroup]],
    ok = file:write_file(To, [Facts, lists:join($\t, Columns), $\n, Rows]),
    io:put_chars(Facts).

accepted(Name, Arity) -> try beam_opcodes:opcode(Name, Arity) of _ -> true catch error:badarg -> false end.

ops(Summary) ->
    #{binary_to_integer(I) => binary_to_integer(K)
      || <<"op ", L/binary>> <- lines(Summary), [I, _, _, K] <- [binary:split(L, <<" ">>, [global])]}.

percent(K, Total) -> float_to_list(100 * K / Total, [{decimals, 4}]).

%% How many of the most frequent opcodes make up at least that share of all instructions.
covering(Ranked, Total, PerMille) -> covering(Ranked, Total * PerMille, 0, 0).
covering(_, Need, Sum, N) when Sum * 1000 >= Need -> N;
covering([{_, K} | T], Need, Sum, N) -> covering(T, Need, Sum + K, N + 1).

%% How many of the most frequent opcodes it takes until that share of the files uses no other.
loading(Ranked, All, PerMille) ->
    Rank = #{I => R || {R, {I, _}} <- lists:enumerate(Ranked)},
    Worst = lists:sort([lists:max([map_get(I, Rank) || I <- maps:keys(O)]) || O <- All]),
    lists:nth(max(1, -((-length(Worst) * PerMille) div 1000)), Worst).

%%% Four workers, since the host may be shared and each holds a module as a list of bytes and as a list
%%% of instructions. A run over all of OTP and Elixir peaked at 277 MB.

parallel(F, Items) ->
    Self = self(),
    Queue = spawn_link(fun() -> serve(Items) end),
    Workers = [spawn_opt(fun() -> work(F, Queue, Self) end, [link, {fullsweep_after, 0}]) || _ <- lists:seq(1, 4)],
    Done = maps:from_list(lists:append([receive {W, Rs} -> Rs end || W <- Workers])),
    [{I, map_get(I, Done)} || {I, _} <- Items].

serve(Items) ->
    receive
        {next, From} ->
            case Items of
                [I | Rest] -> From ! {item, I}, serve(Rest);
                [] -> From ! none, serve([])
            end
    end.

work(F, Queue, Parent) -> Parent ! {self(), work(F, Queue)}.

work(F, Queue) ->
    Queue ! {next, self()},
    receive
        {item, I} ->
            R = F(I),
            erlang:garbage_collect(),
            [R | work(F, Queue)];
        none -> []
    end.
