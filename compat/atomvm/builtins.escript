#!/usr/bin/env escript
%% The functions that the emulator itself provides, by its own word (`erlang:is_builtin/3`), and that some module of
%% the installed OTP or of the Elixir in the first argument imports. One line each: function, number of
%% modules. Functions of NIF libraries, such as `crypto`, are not among them.
main([Elixir]) ->
    Files = filelib:wildcard(code:lib_dir() ++ "/*/ebin/*.beam") ++ filelib:wildcard(Elixir ++ "/*/ebin/*.beam"),
    Imports = lists:append([begin {ok, {_, [{imports, I}]}} = beam_lib:chunks(F, [imports]), I end || F <- Files]),
    [code:ensure_loaded(M) || M <- lists:usort([M || {M, _, _} <- Imports])],
    Count = lists:foldl(fun(X, D) -> maps:update_with(X, fun(N) -> N + 1 end, 1, D) end, #{}, Imports),
    io:format("files ~b~n", [length(Files)]),
    [io:format("~s:~s/~b ~b~n", [M, F, A, N]) || {{M, F, A}, N} <- lists:sort(maps:to_list(Count)), erlang:is_builtin(M, F, A)].
