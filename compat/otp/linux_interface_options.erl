%% Linux only, in a fresh loopback-only namespace. Compare complete output
%% with stock OTP. No setter is called on a live socket. I6/I7.
-module(linux_interface_options).
-export([run/0, fixture/0]).

out(K, V) -> io:format("~w ~w~n", [K, V]).
call(F) ->
    try F() of V -> {returned,V}
    catch C:R -> {raised,C,R}
    end.

run() ->
    Requests = [gifhwaddr,gifindex,gifmap,gifname,giftxqlen],
    Flags = [automedia,dormant,dynamic,echo,lower_up,master,portsel,slave],
    [begin
         Table = persistent_term:get({prim_socket,T}),
         [out({T,K}, {prim_socket:is_supported(T,K),maps:get(K,Table,absent)}) || K <- Keys]
     end || {T,Keys} <- [{ioctl_requests,[siftxqlen|Requests]},{ioctl_flags,Flags}]],
    {ok,{'$socket',S}=Sock} = socket:open(inet,dgram),
    [begin
         [check(open, S, R, N, V) || {N,V} <- lists:enumerate(args(R))],
         out({missing,R}, call(fun() -> prim_socket:ioctl(S,R) end)),
         out({extra,R}, call(fun() -> prim_socket:ioctl(S,R,"lo",1) end)),
         out({invalid_socket,R}, call(fun() -> prim_socket:ioctl(bad,R,first(R)) end))
     end || R <- Requests],
    out(unknown, call(fun() -> prim_socket:ioctl(S,unknown_request,"lo") end)),
    out(unsupported, call(fun() -> prim_socket:ioctl(S,siftxqlen,"lo") end)),
    out(flags, socket:ioctl(Sock,gifflags,"lo")),
    interfaces(),
    ok = socket:close(Sock),
    [begin check(closed,S,R,1,first(R)), check(closed,S,R,2,wrong) end || R <- Requests],
    out(closed_set, call(fun() -> socket:ioctl(Sock,siftxqlen,"lo",1000) end)),
    [out({closed_flag,F,B},call(fun() -> socket:ioctl(Sock,sifflags,"lo",#{F => B}) end))
     || F <- Flags, B <- [true,false]],
    [begin
         {ok,Other} = socket:open(D,T),
         [out({D,T,R},call(fun() -> socket:ioctl(Other,R,first(R)) end)) || R <- Requests],
         ok = socket:close(Other)
     end || {D,T} <- [{inet6,stream},{local,dgram}]],
    halt().

first(gifname) -> 1;
first(_) -> "lo".

args(gifname) ->
    [1,0,2,-1,-2147483648,2147483647,-2147483649,2147483648,4294967297,
     1 bsl 80,1.0,wrong,"lo",<<"lo">>,#{}];
args(_) ->
    ["lo","missing",[],[0],"lo:1","lo"++[0,$x],[255],[256],[-1],["lo"],[1|tail],
     [$l,$o|tail],lists:duplicate(16,$a),"lo:"++lists:duplicate(260,$x),
     "lo:"++lists:duplicate(260,$x)++[256],wrong,1,<<"lo">>,#{}].

check(State,S,R,N,V) ->
    out({State,R,N}, {V,call(fun() -> prim_socket:ioctl(S,R,V) end),
                        call(fun() -> socket:ioctl({'$socket',S},R,V) end)}).

interfaces() ->
    {ok,L} = prim_net:getifaddrs(#{}),
    out(interfaces,[{Name,Fs} || #{name := Name, flags := Fs} <- L]).

%% With the read-only ioctl/getifaddrs fixture. Include the sign bit, every
%% low bit together, an unknown hardware family and a 64-bit device map.
fixture() ->
    {ok,S} = socket:open(inet,dgram),
    [out({mask,M},socket:ioctl(S,gifflags,"mask"++integer_to_list(M)))
     || M <- [0,1024,2048,8192,16384,32768,60416,65535]],
    [out({hardware,H},socket:ioctl(S,gifhwaddr,"hw"++integer_to_list(H)))
     || H <- [0,1,2,6,15,24,519,772,12345,65534,65535]],
    out(device,socket:ioctl(S,gifmap,"device")),
    interfaces(),
    ok = socket:close(S),
    halt().
