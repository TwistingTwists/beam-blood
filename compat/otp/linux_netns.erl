%% Linux I6/I7. The launcher provides two fresh network namespaces. It records
%% SO_NETNS_COOKIE in each before exec and leaves only the target on fd 101.
-module(linux_netns).
-export([run/0]).

cookie(S) ->
    {ok, <<C:64/native>>} = socket:getopt_native(S, {1,71}, 8),
    C.

emit(K,V) -> io:format("~w ~w~n",[K,V]).
location(S,A,B) ->
    case cookie(S) of A -> origin; B -> target end.

probe(K,F,A,B) ->
    Result = try F() of
        {ok,S} ->
            try location(S,A,B)
            after ok = socket:close(S) end;
        R -> R
    catch Class:Why -> {exception,Class,Why} end,
    emit(K,Result).

open(socket,D,T,P,O) -> socket:open(D,T,P,O);
open(prim_socket,D,T,P,O) ->
    case prim_socket:open(D,T,P,O) of
        {ok,R} -> {ok,{'$socket',R}};
        Error -> Error
    end.

run() ->
    {ok,[{A,B}]} = file:consult("cookies"),
    true = A =/= B,
    {ok,S} = socket:open(inet,dgram,udp),
    A = cookie(S),
    emit(feature,{socket:is_supported(netns),prim_socket:is_supported(netns)}),
    emit(supports,prim_socket:supports()),
    T = <<"/proc/self/fd/101">>,
    O = #{netns=>T},
    [begin
        [probe({M,K},fun() -> open(M,inet,dgram,udp,#{netns=>Path}) end,A,B)
         || {K,Path} <- [{valid,T},{list,binary_to_list(T)},{missing,"missing"},{regular,"plain"},
                         {one,"x"},{directory,"."},{empty,<<>>},{nul,<<"plain",0,"tail">>},
                         {binaryzero,<<0>>},{nul_target,<<T/binary,0,"tail">>},
                         {atom,bad},{undefined,undefined},{integer,1},{map,#{}},{tuple,{1,2}},
                         {bits,<<0:1>>},{long,binary:copy(<<"a">>,4097)},{utf,[16#110000]},
                         {badlist,[a]},{improper,[1|2]},{nested,["pla","in"]},
                         {notdir,"plain/file"},{loop,"cycle"},{unicode,[16#3BB]}]],
        [probe({M,K},fun() -> open(M,D,Ty,P,Opts) end,A,B)
         || {K,D,Ty,P,Opts} <-
            [{tcp,inet,stream,tcp,O},{v6,inet6,dgram,udp,O},{numeric,2,2,17,O},
             {local,local,dgram,default,O},{default,inet,dgram,default,O},
             {options,inet,dgram,udp,O#{use_registry=>false,unrelated=>true}},
             {bad_domain,bogus,dgram,udp,#{netns=>"missing"}},
             {bad_type,inet,bogus,udp,#{netns=>"missing"}},
             {bad_proto,inet,dgram,bogus,#{netns=>"missing"}},
             {bad_opts,inet,dgram,udp,[]},{kernel,inet,dgram,tcp,O},
             {precedence,inet,dgram,tcp,#{netns=>"missing"}}]]
    end || M <- [socket,prim_socket]],
    probe(three,fun() -> socket:open(inet,dgram,O) end,A,B),
    {ok,Fd} = socket:getopt(S,{otp,fd}),
    probe(duplicate,fun() -> socket:open(Fd,O#{dup=>true}) end,A,B),
    ok = socket:bind(S,#{family=>inet,addr=>any,port=>0}),
    {ok,Addr} = socket:sockname(S),
    [begin
         Result = case socket:open(inet,dgram,udp,Options) of
             {ok,X} ->
                 try {location(X,A,B),socket:bind(X,Addr)}
                 after ok = socket:close(X) end;
             E -> E
         end,
         emit({port,K},Result)
     end || {K,Options} <- [{other,O},{same,#{}}]],
    emit(existing,location(S,A,B)),
    {ok,Addr} = socket:sockname(S),
    ok = socket:close(S),
    probe(afterwards,fun() -> socket:open(inet,dgram,udp) end,A,B),
    halt(0).
