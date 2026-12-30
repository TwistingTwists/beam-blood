%% I13. Stock OTP behaviours, with ordinary receive and timer operations.
-module(sim_apps).
-behaviour(gen_server).
-export([calls/0, boundary/0, restarts/0, ordering/0, cancellation/0, retry/0, storage/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, child/1]).

init(server) -> {ok, idle};
init({supervise, Parent}) ->
    Spec = #{id => worker, start => {?MODULE, child, [Parent]}},
    {ok, {#{strategy => one_for_one, intensity => 1, period => 1}, [Spec]}}.

handle_call({wait, Delay}, From, State) ->
    erlang:send_after(Delay, self(), {answer, From}),
    {noreply, State}.

handle_cast(_, State) -> {noreply, State}.

handle_info({answer, From}, State) ->
    gen_server:reply(From, pong),
    {noreply, State}.

calls() ->
    {ok, S} = gen_server:start_link(?MODULE, server, []),
    pong = gen_server:call(S, {wait, 5}, 500),
    timeout = ask(S, 200),
    gen_server:stop(S),
    0.

ask(S, Delay) ->
    try gen_server:call(S, {wait, Delay}, 25)
    catch exit:{timeout, _} -> timeout end.

%% At a tie either outcome must leave no late reply in the client's mailbox.
boundary() ->
    {ok, S} = gen_server:start_link(?MODULE, server, []),
    Answer = ask(S, 25),
    true = (Answer == pong orelse Answer == timeout),
    pong = gen_server:call(S, {wait, 5}, 500),
    gen_server:stop(S),
    receive _ -> error(leaked_reply) after 0 -> ok end,
    erlang:display(Answer),
    0.

child(Parent) ->
    {ok, spawn_link(fun() ->
        Parent ! {ready, self()},
        receive stop -> ok end
    end)}.

restarts() ->
    %% The standalone VM has no kernel logger server. Use OTP's logger
    %% configuration directly so the expected shutdown needs no log sink.
    case whereis(logger) of
        undefined -> ok = logger_config:set_module_level([supervisor], none);
        _ -> ok
    end,
    {ok, Sup} = supervisor:start_link(?MODULE, {supervise, self()}),
    unlink(Sup),
    M = monitor(process, Sup),
    receive {ready, A} -> A ! stop end,
    receive {ready, B} -> ok end,
    %% First restart has left the window by the next stop.
    receive after 2100 -> B ! stop end,
    receive {ready, C} -> C ! stop end,
    %% Third restart hits the intensity limit in the new window.
    receive
        {ready, _} -> error(too_many_restarts);
        {'DOWN', M, process, Sup, shutdown} -> 0
    end.

ordering() ->
    Parent = self(),
    {Pid, Ref} = spawn_monitor(fun() -> Parent ! sent end),
    %% Read in arrival order. A selective receive could mask a reordered DOWN.
    sent = receive First -> First end,
    {'DOWN', Ref, process, Pid, normal} = receive Second -> Second end,
    0.

cancellation() ->
    T = erlang:start_timer(25, self(), due),
    receive after 25 -> ok end,
    %% Native OTP may race. The host checks the virtual equal-time batch.
    case erlang:cancel_timer(T) of
        false -> receive {timeout, T, due} -> erlang:display(delivered) end;
        Left when is_integer(Left) -> erlang:display(cancelled)
    end,
    false = erlang:read_timer(T),
    receive {timeout, T, due} -> error(duplicate) after 0 -> 0 end.

retry() ->
    {ok, 3} = attempt(1),
    0.

attempt(3) -> {ok, 3};
attempt(N) ->
    Ref = erlang:start_timer(10 bsl (N - 1), self(), retry),
    receive {timeout, Ref, retry} -> attempt(N + 1) end.

%% Script a full disk, transaction rollback and lost commit acknowledgement.
%% Balance and committed keys survive the client's retries.
storage() ->
    Store = spawn_link(fun() -> store([enospc, serialization_failure, lost_ack, ok], 100, #{}) end),
    ok = debit(Store, order42, 10),
    Store ! {inspect, self()},
    receive {balance, 90, 1, []} -> 0 end.

debit(Store, Key, Delay) ->
    Store ! {debit, self(), Key},
    receive
        {Key, ok} -> ok;
        {Key, Failure} when Failure =:= enospc; Failure =:= serialization_failure ->
            receive after Delay -> debit(Store, Key, Delay * 2) end
    after Delay -> debit(Store, Key, Delay * 2)
    end.

store(Faults, Balance, Seen) ->
    receive
        {inspect, From} -> From ! {balance, Balance, map_size(Seen), Faults};
        {debit, From, Key} ->
            [Action | Rest] = Faults,
            case Action of
                lost_ack -> store(Rest, Balance - 10, Seen#{Key => true});
                ok ->
                    From ! {Key, ok},
                    case maps:is_key(Key, Seen) of
                        true -> store(Rest, Balance, Seen);
                        false -> store(Rest, Balance - 10, Seen#{Key => true})
                    end;
                Failure ->
                    From ! {Key, Failure},
                    store(Rest, Balance, Seen)
            end
    end.
