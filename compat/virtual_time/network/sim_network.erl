%% Two logical endpoints and a scripted link in one VM. Times are milliseconds.
-module(sim_network).
-export([unsafe_retry/0, idempotent_retry/0]).

unsafe_retry() -> scenario(unsafe).
idempotent_retry() -> scenario(idempotent).

scenario(Policy) ->
    Link = self(),
    Server = spawn_link(fun() -> server(Link, Policy, #{}, 0) end),
    erlang:send_after(30, Link, partition),
    erlang:send_after(80, Link, heal),
    Client = spawn_link(fun() -> request(Link, 1) end),
    route(Client, Server, up, []).

%% Every attempt carries the same logical operation ID.
request(Link, Attempt) ->
    Link ! {send, {debit, 42}},
    receive
        {ack, 42} -> Link ! {done, Attempt}
    after 50 ->
        case Attempt of
            3 -> error(retries_exhausted);
            _ -> request(Link, Attempt + 1)
        end
    end.

server(Link, Policy, Seen, Count) ->
    receive
        {debit, Id} ->
            Next = case Policy == idempotent andalso maps:is_key(Id, Seen) of
                true -> Count;
                false -> Count + 1
            end,
            Link ! {send, {ack, Id}},
            server(Link, Policy, Seen#{Id => true}, Next);
        report ->
            Link ! {applied, Count}
    end.

%% Cut the link with the first ACK in flight. Drop a retry during the
%% partition. The next request goes through after the link heals.
route(Client, Server, State, Events) ->
    receive
        partition -> route(Client, Server, down, event(partition, Events));
        heal -> route(Client, Server, up, event(heal, Events));
        {send, {Kind, _}} when State == down ->
            route(Client, Server, State, event({drop, Kind}, Events));
        {send, Packet} ->
            erlang:send_after(20, self(), {deliver, Packet}),
            route(Client, Server, State, Events);
        {deliver, {Kind, _}} when State == down ->
            route(Client, Server, State, event({drop, Kind}, Events));
        {deliver, {Kind, _} = Packet} ->
            To = case Kind of debit -> Server; ack -> Client end,
            To ! Packet,
            route(Client, Server, State, event(Kind, Events));
        {done, Attempts} ->
            Server ! report,
            receive {applied, Count} ->
                erlang:display({Attempts, Count, lists:reverse(Events)}),
                %% The client saw one success. Check the server applied it once.
                1 = Count,
                0
            end
    after 200 ->
        error(network_stalled)
    end.

event(What, Events) ->
    [{erlang:monotonic_time(millisecond), What} | Events].
