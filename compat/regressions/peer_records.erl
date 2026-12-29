%% OTP 29. Compile with the reference erlc. Run unchanged under both VMs
%% on named nodes with isolated EPMD ports. See vm/README.md.
-module(peer_records).
-export([run/0, point/1, field/1]).
-record #point{x = 0.0, y = 0.0}.

point(X) -> #point{x = X}.
field(#point{x = X}) -> X.

run() ->
    P = point(23),
    true = is_record(P),
    true = is_record(P, ?MODULE, point),
    [x,y] = records:get_field_names(P),
    23 = field(P),
    +0.0 = P#point.y,
    P = binary_to_term(term_to_binary(P), [safe]),
    G = digraph:new(),
    try
        [digraph:add_vertex(G, V) || V <- [abc_repo, deps_repo, git_repo]],
        digraph:add_edge(G, git_repo, deps_repo),
        [abc_repo, git_repo, deps_repo] = digraph_utils:topsort(G)
    after
        digraph:delete(G)
    end,
    {ok, Peer, Node} = peer:start(#{name => peer:random_name()}),
    try
        Node = erpc:call(Node, erlang, node, [], 5000),
        true = erpc:call(Node, code, set_path, [code:get_path()], 5000),
        42 = erpc:call(Node, ?MODULE, field, [point(42)], 5000),
        Tag = make_ref(),
        Missing = {absent_peer_records_server, Node},
        Ref = monitor(process, Missing, [{tag, Tag}]),
        receive
            {Tag, Ref, process, Missing, noproc} -> ok
        after 5000 -> error(missing_down)
        end
    after
        peer:stop(Peer)
    end,
    false = lists:member(Node, nodes(connected)),
    io:format("peer_records passed~n").
