%% What `inet` and `net` say about the interfaces of the network namespace that interfaces.py has made. It prints the same on OTP and on the VM.
-module(interfaces).
-export([run/0]).

run() ->
    {ok, Names} = inet:getiflist(),
    say(getiflist, Names),
    {ok, Six} = gen_udp:open(0, [inet6]),
    say(getiflist_of_inet6_socket, inet:getiflist(Six)),
    say(getif, inet:getif()),
    {ok, All} = inet:getifaddrs(),
    say(getifaddrs, All),
    [say({ifget, Name}, inet:ifget(Name, [addr, netmask, broadaddr, dstaddr, mtu, flags, hwaddr]))
        || Name <- lists:usort(Names ++ [N || {N, _} <- All])],
    say(net_getifaddrs, net:getifaddrs(#{family => all, flags => any})),
    ok.

say(What, Answer) -> io:format("~w ~w~n", [What, Answer]).
