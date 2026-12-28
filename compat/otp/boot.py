#!/usr/bin/env python3
"""Starts OTP itself, from its first process on, once as installed and once on this project's VM, and compares what small
programs write and how they end.

    compat/otp/boot.py            all of them, and exits 1 if one differs
    compat/otp/boot.py NAME...    only these
    VM=path HEAP=0 BUDGET=7       as for compare.py
    compat/otp/windows-xvfb.sh    force a private Xvfb display for windows on Linux

On Linux without DISPLAY or WAYLAND_DISPLAY, windows uses windows-xvfb.sh automatically.
It needs Xvfb, bash and unshare with user and network namespaces.

`erl` starts the emulator through `erlexec`, which finds it by its name in the directory BINDIR. So each program runs with a
directory of links to the programs of the installation, of which only `beam.smp` is another one. Nothing else is different, and no file
of OTP is changed.
"""
import concurrent.futures, glob, os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
WORKERS = max(1, (os.cpu_count() or 2) // 2)
LIMIT = 30


def program(text, *arguments, stdin="", files=None, first_line=False): return {"eval": text, "arguments": arguments, "stdin": stdin, "files": files or {}, "first_line": first_line}


def writer(status, *arguments):
    """Ends while another program still has a million bytes to read. With `+zhft` OTP cannot be asked for `halt_flush_timeout`: it crashes."""
    return program(('io:format("~p~n", [erlang:system_info(halt_flush_timeout)]), ' if not arguments else "") + 'P = open_port({spawn, "sh -c \'sleep 0.5; if test $(wc -c) = 1000000; then echo all >&2; else echo part >&2; fi\'"}, []), port_command(P, binary:copy(<<"x">>, 1000000)), ' + status, *arguments)


def ports(status):
    """Ends with three ports of a driver that says what it hears. Only the second has something in its queue."""
    return program('ok = erl_ddll:load(os:getenv("LIBRARIES"), "driver"), [port_control(open_port({spawn_driver, "driver"}, []), 0, S) || S <- [[], [5, 250, 0], []]], ' + status, "-env", "DRIVER_SAYS", "yes")


def limits(*arguments):
    """How many there can be of what programs make. OTP says after a wrong argument what all others are."""
    return program('io:format("~p~n", [[erlang:system_info(I) || I <- [process_limit, port_limit, atom_limit, ets_limit]]]), halt().', *arguments, first_line=True)


def full(limit, text):
    """Makes processes or ports until there can be no more, and then does `text`. The log has only the messages."""
    return program('logger:update_handler_config(default, formatter, {logger_formatter, #{template => [msg, "\n"]}}), T = fun(F) -> try F() of {ok, _} -> ok; X when is_reference(X) -> reference; {error, W} -> {error, W}; _ -> other catch C:W:S -> {C, W, element(1, hd(S)), element(2, hd(S))} end end, '
                   'Q = fun() -> open_port({spawn_driver, "ram_file_drv"}, []) end, P = fun() -> spawn(fun() -> receive stop -> ok end end) end, Many = fun Many(F, L) -> try F() of X -> Many(F, [X | L]) catch _:W -> {W, L} end end, '
                   + text + ', timer:sleep(200), halt().', *limit)


def life(what): return program("ok.", "-pa", "LIBRARIES", "-s", "library_life", what)


PROGRAMS = {
    # What runs after the start.
    "hello": program('io:format("hello~n"), halt().'),
    "registered": program('io:format("~p~n", [lists:sort(registered())]), halt().'),
    "applications": program('io:format("~p~n", [application:which_applications()]), halt().'),
    "tables": program('io:format("~p~n", [lists:sort([T || T <- ets:all(), is_atom(T)])]), halt().'),
    "number_of_processes": program('io:format("~p~n", [length(processes())]), halt().'),
    "links": program('io:format("~p~n", [lists:sort([{N, length(element(2, process_info(whereis(N), links)))} || N <- registered()])]), halt().'),
    "parents": program('io:format("~p~n", [lists:sort([{N, proc_lib:translate_initial_call(whereis(N))} || N <- registered()])]), halt().'),
    "supervisors": program('io:format("~p~n", [[{I, T, M} || {I, _, T, M} <- supervisor:which_children(kernel_sup)]]), halt().'),
    "environments": program('io:format("~kp~n", [[{A, lists:sort(application:get_all_env(A))} || A <- [kernel, stdlib]]]), halt().'),
    "loaded": program('io:format("~p~n", [lists:sort([M || {M, preloaded} <- code:all_loaded()])]), halt().'),
    # The command line.
    "arguments": program('io:format("~p~n~p~n", [[A || {K, _} = A <- init:get_arguments(), not lists:member(K, [root, bindir, home])], init:get_plain_arguments()]), halt().',
                         "-mine", "a", "b", "-mine", "c", "-extra", "x", "-y", "z"),
    "unicode_argument": program('io:format("~tp~n", [init:get_argument(mine)]), halt().', "-mine", "häé€"),
    "run_function": program("ok.", "-s", "io", "nl", "-s", "init", "stop"),
    "run_with_arguments": program("ok.", "-run", "io", "write", "abc", "-s", "init", "stop"),
    "start_clean": program('io:format("~p~n", [application:which_applications()]), halt().', "-boot", "start_clean"),
    "minimal_mode": program('io:format("~p~n", [erlang:whereis(kernel_safe_sup) =/= undefined]), halt().', "-mode", "minimal"),
    "application_variable": program('io:format("~p~n", [application:get_env(kernel, mine)]), halt().', "-kernel", "mine", "[1,two]"),
    "configuration": program('io:format("~p~n", [application:get_env(stdlib, mine)]), halt().', "-config", "sys", files={"sys.config": "[{stdlib, [{mine, {1, <<\"x\">>}}]}]."}),
    "first_error": program("ok.", "-s", "no_such_module"),
    "limits": limits(), "limits_chosen": limits("+P", "1025", "+Q", "70000", "+t", "99999", "+e", "9000"), "limits_chosen_twice": limits("+P", "4096", "+P1024", "+Q2000x", "+e", "none"),
    "limits_of_long_ago": limits("+P", "legacy", "+Q", "legacy", "+t77777", "+e5"), **{f"limits_wrong_{i}": limits(*wrong) for i, wrong in enumerate([("+P", "1023"), ("+P", "134217728"), ("+P", "many"), ("+Q", "5"), ("+t", "8191"), ("+t", "2147483648"), ("+e", "-1")])},
    "all_processes": full(["+P", "1024"], '{W, L} = Many(P, []), N = erlang:system_info(process_count), All = [T(F) || F <- [fun() -> spawn_opt(fun() -> ok end, [monitor]) end, fun() -> spawn_link(fun() -> ok end) end, '
                          'fun() -> proc_lib:spawn(fun() -> ok end) end, fun() -> spawn_request(fun() -> ok end) end, fun() -> spawn_request(fun() -> ok end, [{reply, success_only}, {reply_tag, not_this}]) end, fun() -> gen_server:start(no_module, [], []) end]], timer:sleep(200), io:format("~p ~p ~p~n", [W, N, All]), '
                          'io:format("~p~n", [receive {spawn_reply, _, error, Y} -> Y after 1000 -> nothing end]), [X ! stop || X <- L], timer:sleep(100), io:format("~p~n", [is_pid(P())])'),
    "all_ports": full(["+Q", "1024"], '{W, L} = Many(Q, []), io:format("~p ~p ~p~n", [W, erlang:system_info(port_count), [T(F) || F <- [fun() -> gen_udp:open(0) end, fun() -> gen_tcp:listen(0, []) end, fun() -> open_port({spawn, "cat"}, []) end, fun() -> os:cmd("echo a") end, '
                      'fun() -> file:open("x", [write, ram]) end, fun() -> file:open("x", [write]) end]]]), [port_close(X) || X <- L], io:format("~p~n", [T(fun() -> gen_udp:open(0) end)])'),
    # Whoever connects takes the last port.
    "no_port_for_accepted": full(["+Q", "1024"], '{ok, S} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false}]), {ok, N} = inet:port(S), {_, [X, Y | _]} = Many(Q, []), port_close(X), {ok, C} = gen_tcp:connect({127, 0, 0, 1}, N, [{active, false}]), '
                                 'io:format("~p ~p", [gen_tcp:accept(S, 1000), gen_tcp:recv(C, 0, 100)]), port_close(Y), io:format(" ~p ~p", [gen_tcp:accept(S, 100), gen_tcp:recv(C, 0, 100)]), port_close(C), {ok, D} = gen_tcp:connect({127, 0, 0, 1}, N, []), {ok, A} = gen_tcp:accept(S, 1000), io:format(" ~p~n", [gen_tcp:send(A, "x")])'),
    # How it ends.
    "status": program("halt(3)."),
    "halt_message": program('halt("the end").'),
    "stop": program("init:stop()."),
    "stop_with_status": program("init:stop(5)."),
    "wait_for_ports": writer("halt(3)."), "leave_ports": writer("halt(4, [{flush, false}])."), "wait_for_ports_a_while": writer("halt(5, [{flush_timeout, 100}])."),
    "wait_long_enough": writer("halt(6, [{flush_timeout, 20000}]).", "+zhft", "10000"), "wait_as_a_flag_says": writer("halt(7).", "+zhft", "100"), "wait_for_the_shorter": writer("halt(8, [{flush_timeout, 20000}]).", "+zhft100"),
    "stop_with_ports": writer("init:stop(9)."), "drivers": ports("halt(1)."), "drivers_not_told": ports("halt(2, [{flush, false}])."), "drivers_at_a_crash": ports('halt("the end").'),
    "error": program("X = 1, X = 2."),
    "syntax_error": program("foo("),
    "crash": program('spawn(fun() -> error(boom) end), timer:sleep(500), halt().'),
    # Text in and out.
    "unicode_output": program('io:format("~ts~n", [[8364, $a, 246]]), io:put_chars(standard_error, "to stderr\\n"), halt().'),
    "line": program('io:format("~p~n", [io:get_line("")]), halt().', stdin="one\ntwo\n"),
    "lines": program('F = fun F(N) -> case io:get_line("") of eof -> N; _ -> F(N + 1) end end, io:format("~p~n", [F(0)]), halt().', stdin="a line\n" * 1000),
    "terms": program('io:format("~p ~p ~p~n", [io:read(""), io:fread("", "~d ~a"), io:get_chars("", 3)]), halt().', stdin="{a, [1]}. 12 foo\nabcdef"),
    "no_input": program('io:format("~p~n", [io:get_line("")]), halt().'),
    "options": program('io:format("~p ~p~n", [lists:sort([O || {K, _} = O <- io:getopts(), K =/= log]), io:columns()]), halt().'),
    # Applications, loading and the rest of kernel.
    "start_application": program('io:format("~p~n", [application:ensure_all_started(compiler)]), halt().'),
    "logger": program('logger:error("something ~p", [here], #{time => 0}), logger:info("not this"), timer:sleep(500), halt().'),
    "supervised_crash": program('{ok, P} = supervisor:start_child(kernel_safe_sup, #{id => x, start => {gen_event, start_link, []}, restart => temporary}), exit(P, kill), timer:sleep(500), halt().'),
    "compile": program('{ok, m, B} = compile:forms([{attribute, 1, module, m}, {attribute, 1, export, [{f, 1}]}, {function, 1, f, 1, [{clause, 1, [{var, 1, \'X\'}], [], [{op, 1, \'*\', {var, 1, \'X\'}, {integer, 1, 2}}]}]}]), '
                       '{module, m} = code:load_binary(m, "m", B), io:format("~p~n", [m:f(21)]), halt().'),
    "purge": program('L = fun(N) -> {ok, m, B} = compile:forms([{attribute, 1, module, m}, {attribute, 1, export, [{f, 0}]}, {function, 1, f, 0, [{clause, 1, [], [], [{integer, 1, N}]}]}]), code:purge(m), {module, m} = code:load_binary(m, "m", B), m:f() end, '
                     'io:format("~p ~p ~p~n", [L(1), L(2), {code:delete(m), code:purge(m), code:is_loaded(m)}]), halt().'),
    "files": program('ok = file:write_file("f", <<"one\\ntwo\\n">>), {ok, D} = file:open("f", [read, binary]), R = {file:read_line(D), file:position(D, 0), file:read(D, 100), file:read(D, 1), file:close(D)}, '
                     'io:format("~p ~p ~p ~p~n", [R, file:list_dir("."), file:delete("f"), file:read_file("f")]), halt().'),
    "directories": program('io:format("~p~n", [{file:make_dir("d"), file:make_dir("d"), filelib:is_dir("d"), file:rename("d", "e"), filelib:wildcard("*"), file:del_dir("e"), file:del_dir("e")}]), halt().'),
    "consult": program('io:format("~p ~p~n", [file:consult("t"), file:script("t")]), halt().', files={"t": "{a, 1}.\n[b].\n"}),
    "zip": program('{ok, {"z", B}} = zip:create("z", [{"a", <<"text">>}], [memory, {compress, []}]), io:format("~p~n", [element(2, zip:unzip(B, [memory]))]), halt().'),
    # Files that are open already, as ports.
    "file_lines": program('P = open_port({fd, 0, 1}, [eof, {line, 5}]), All = fun All() -> receive {P, eof} -> []; {P, X} -> [X | All()] end end, port_command(P, io_lib:format("~p ~p~n", [All(), erlang:port_info(P, name)])), port_close(P), halt().',
                          "-noinput", stdin="one\nand more\r\n\nlast"),
    "file_packets": program('P = open_port({fd, 0, 1}, [{packet, 2}, binary, eof]), F = fun F() -> receive {P, {data, D}} -> port_command(P, [D, $!]), F(); {P, W} -> W end end, eof = F(), port_command(P, "done"), halt().',
                            "-noinput", stdin="\0\3abc\0\0\0\1x\0\7short"),
    "file_much": program('P = open_port({fd, 0, 1}, [eof, stream]), F = fun F(N) -> receive {P, {data, D}} -> F(N + length(D)); {P, eof} -> N end end, N = F(0), [port_command(P, lists:duplicate(100000, $a + I)) || I <- lists:seq(0, 9)], port_command(P, integer_to_list(N)), halt().',
                         "-noinput", stdin="0123456789" * 100000),
    "file_no_input": program('P = open_port({fd, 40, 41}, [eof]), R = receive {P, X} -> X; {\'EXIT\', P, X} -> X after 500 -> nothing end, io:format("~p~n", [R]), halt().', "-noinput"),
    "file_only_out": program('P = open_port({fd, 0, 1}, [out]), true = port_command(P, "some text\\n"), true = port_close(P), halt().', "-noinput"),
    "units_of_time": program('io:format("~p~n", [[length(integer_to_list(F(U))) || F <- [fun erlang:system_time/1, fun os:system_time/1, fun(U) -> erlang:convert_time_unit(erlang:system_time(), native, U) end], '
                             'U <- [second, millisecond, microsecond, nanosecond, native, seconds, milli_seconds, micro_seconds, nano_seconds, perf_counter, 10]]]), halt().'),
    "archives": program('Fs = [{"d/one", <<"1">>}, {"two", binary:copy(<<"x">>, 100000)}, {lists:duplicate(150, $n), <<>>}], ok = erl_tar:create("t.tar", Fs), ok = erl_tar:create("t.tgz", Fs, [compressed]), {ok, B} = file:read_file("t.tgz"), '
                        'io:format("~p~n", [{erl_tar:table("t.tar"), erl_tar:table({binary, B}, [compressed]), erl_tar:extract({binary, B}, [memory, compressed]) =:= {ok, Fs}, erl_tar:extract("t.tgz", [compressed, {cwd, "out"}]), filelib:wildcard("out/**"), erl_tar:extract({binary, <<"none">>}, [memory])}]), halt().'),
    # A match that ends before its start ends the process, whatever it catches. And nobody waits for one that takes long.
    "failed_search": program('{P, M} = spawn_monitor(fun() -> catch re:run("ab", "(?(DEFINE)(?<x>b\\\\K))(?=a(?&x))", [{capture, none}]) end), receive {\'DOWN\', M, process, P, R} -> io:format("~p~n", [R]) end, timer:sleep(500), halt().'),
    "long_search": program('S = lists:duplicate(40, $a), P = spawn(fun() -> re:run(S, "(a+)+[bc]", [{match_limit, 1 bsl 30}]) end), F = fun F(N, T) -> receive after 1 -> ok end, case erlang:monotonic_time(millisecond) - T of X when X < 200 -> F(N + 1, T); _ -> N end end, '
                           'N = F(0, erlang:monotonic_time(millisecond)), io:format("~p ~p ~p~n", [N > 0, is_process_alive(P), exit(P, kill)]), timer:sleep(20), io:format("~p ~p~n", [is_process_alive(P), re:run(S, "(a+)+[bc]", [report_errors, {match_limit, 100000}])]), halt().'),
    "persistent_term": program('persistent_term:put(k, [1]), io:format("~p~n", [persistent_term:get(k)]), halt().'),
    "counters": program('C = counters:new(2, []), W = counters:new(2, [write_concurrency]), A = atomics:new(1, [{signed, false}]), [counters:add(X, 2, 5) || X <- [C, W]], atomics:sub(A, 1, 1), '
                        'io:format("~p~n", [{[counters:get(X, 2) || X <- [C, W]], atomics:get(A, 1), atomics:compare_exchange(A, 1, 0, 1), maps:remove(memory, atomics:info(A))}]), halt().'),
    "system_monitor_nodes": program('io:format("~p~n", [{net_kernel:monitor_nodes(true), net_kernel:monitor_nodes(true, [nodedown_reason]), net_kernel:monitor_nodes(false), node(), nodes(), is_alive(), catch erlang:monitor_node(foo@bar, true)}]), halt().'),
    "group_leader": program('{ok, D} = file:open("out", [write]), P = spawn(fun() -> receive go -> io:format("into the file~n"), halt() end end), group_leader(D, P), P ! go, receive never -> ok end.'),
    "pg": program('{ok, _} = pg:start_link(), ok = pg:join(g, self()), io:format("~p~n", [pg:get_members(g) =:= [self()]]), halt().'),
    "global": program('io:format("~p~n", [{global:register_name(me, self()), global:whereis_name(me) =:= self(), global:trans({x, self()}, fun() -> done end)}]), halt().'),
    "disk_log": program('{ok, l} = disk_log:open([{name, l}, {file, "l"}]), ok = disk_log:log_terms(l, [a, {b, 2}]), {_, T} = disk_log:chunk(l, start), io:format("~p ~p~n", [T, disk_log:close(l)]), halt().'),
    "dets": program('{ok, d} = dets:open_file(d, [{file, "d"}]), ok = dets:insert(d, [{1, a}, {2, b}]), io:format("~p ~p~n", [dets:lookup(d, 2), dets:close(d)]), halt().'),
    # Native libraries: one made for this, and OTP's own.
    "library_life": life("go"), "library_errors": life("errors"), "library_halting": life("halting"), "crypto": life("crypto"), "asn1": life("asn1"),
    # Windows, which need the first thread.
    "windows": life("windows"),
    # And drivers of OTP.
    "trace_file": life("trace_file"), "trace_ip": life("trace_ip"),
    "scanner": program('{ok, P} = megaco_flex_scanner:start(), T = <<"MEGACO/1 [124.124.124.222]:55555 Transaction = 9998 { Context = - { ServiceChange = ROOT { Services { Method = Restart, ServiceChangeAddress = 55555, Profile = ResGW/1, Reason = \\"901 Cold Boot\\" } } } }">>, '
                       'io:format("~p~n~p~n~p~n", [megaco_flex_scanner:scan(T, P), megaco_flex_scanner:scan(<<"MEGACO/1 { \\"never ends">>, P), megaco_flex_scanner:is_reentrant_enabled()]), megaco_flex_scanner:stop(P), halt().'),
    "timers": program('{ok, _} = timer:send_after(20, x), receive x -> io:format("x~n") after 5000 -> io:format("late~n") end, halt().'),
}

# What no two runs have in common.
VARYING = [(re.compile(p), r) for p, r in [
    (r"<\d+\.\d+\.\d+>", "<pid>"), (r"#Ref<[\d.]+>", "#Ref"), (r"#Port<[\d.]+>", "#Port"), (r"\d+-[A-Z][a-z]+-\d{4}::\d\d:\d\d:\d\d\.\d+", "TIME"), (r"\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d\.\d+(\+\d\d:\d\d)?", "TIME"),
    # Where something is in memory.
    (r"dlsym\(0x[0-9a-f]+", "dlsym(HANDLE"),
    # The size of a process is a matter of the VM.
    (r"(heap_size|stack_size|reductions): \d+", r"\1: N"), (r"\{(heap_size|stack_size|total_heap_size|reductions),\s*\d+\}", r"{\1,N}")]]


def main():
    only = sys.argv[1:]
    work = tempfile.mkdtemp(prefix="otp-boot-")
    try:
        vm = os.environ.get("VM") or os.path.join(work, "vm")
        if "VM" not in os.environ and subprocess.run([os.path.join(ROOT, "scripts", "blood"), "build", "vm.cli.main", "-o", vm], cwd=ROOT).returncode: sys.exit("the VM cannot be built")
        about = subprocess.run(["erl", "-noshell", "-eval", 'io:format("~s ~s ~s", [code:root_dir(), erlang:system_info(otp_release), erlang:system_info(version)]), halt().'], stdout=subprocess.PIPE, check=True).stdout.decode().splitlines()[-1]
        root, release, version = about.rsplit(" ", 2)
        programs = os.path.join(work, "bin")
        os.mkdir(programs)
        for p in glob.glob(f"{root}/erts-{version}/bin/*"):
            if not os.path.basename(p).startswith("beam."): os.symlink(p, os.path.join(programs, os.path.basename(p)))
        # Flags for the emulator would stand before the first `--`, but erlexec does not know these.
        flags = [f for name in ("HEAP", "BUDGET") if name in os.environ for f in (f"--{name.lower()}", os.environ[name])]
        with open(os.path.join(programs, "beam.smp"), "w") as f: f.write(f'#!/bin/sh\nexec "{os.path.abspath(vm)}" {" ".join(flags)} "$@"\n')
        os.chmod(os.path.join(programs, "beam.smp"), 0o755)

        # The same libraries for both sides, made with OTP's own header. library_life.erl says what for.
        libraries = os.path.join(work, "libraries")
        os.mkdir(libraries)
        with open(os.path.join(libraries, "no_library.so"), "w") as f: f.write("This is text.")
        how = ["-bundle", "-undefined", "dynamic_lookup"] if sys.platform == "darwin" else ["-shared", "-fPIC"]
        for name, source, flags in [("first", "renewed", []), ("second", "renewed", []), ("without_upgrade", "renewed", ["-DWITHOUT_UPGRADE"]), ("more", "renewed", ["-DMORE"]), ("fails", "renewed", ["-DFAILS"]),
                                    ("other_version", "renewed", ["-DOTHER_VERSION"]), ("of_another", "native", []), ("broken", "layout", ["-Dmain=start"]), ("driver", "driver", [])]:
            subprocess.run(["cc", "-O1", "-Wno-deprecated-declarations", *how, *flags, f"-I{root}/usr/include", "-o", os.path.join(libraries, name + ".so"), os.path.join(HERE, source + ".c")], check=True)
        subprocess.run(["erlc", "-o", libraries, os.path.join(HERE, "library_life.erl")], check=True)

        def run(name, here):
            directory = os.path.join(work, name + ("-here" if here else "-otp"))
            os.mkdir(directory)
            p = PROGRAMS[name]
            for file, text in p["files"].items():
                with open(os.path.join(directory, file), "w") as f: f.write(text)
            command = [os.path.join(programs if here else f"{root}/erts-{version}/bin", "erlexec"), "-noshell", "-eval", p["eval"], *[a.replace("LIBRARIES", libraries) for a in p["arguments"]]]
            environment = {**os.environ, "ROOTDIR": root, "BINDIR": programs if here else f"{root}/erts-{version}/bin", "EMU": "beam", "PROGNAME": "erl", "ERL_CRASH_DUMP": "/dev/null", "LIBRARIES": libraries}
            try: done = subprocess.run(command, cwd=directory, env=environment, input=p["stdin"].encode(), stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=LIMIT)
            except subprocess.TimeoutExpired as e: return f"no end after {LIMIT} s, so far {(e.stdout or b'').decode('utf8', 'replace')}{(e.stderr or b'').decode('utf8', 'replace')}"
            if p["first_line"]: done.stderr = done.stderr.split(b"\n")[0]
            text = f"{done.stdout.decode('utf8', 'replace')}\nstderr: {done.stderr.decode('utf8', 'replace')}\nstatus {done.returncode}"
            for pattern, instead in VARYING: text = pattern.sub(instead, text)
            return text

        def matches(name, otp, here):
            # Even identical GTK failures or two installations without wx prove nothing.
            if otp != here: return False
            if name != "windows": return True
            output = otp.partition("\nstderr: ")[0]
            return otp.endswith("\nstatus 0") and "the end: {ok,ok}" in output.splitlines()

        names = [n for n in PROGRAMS if not only or n in only]
        # Keep the other programs on the host network (trace_ip needs loopback).
        # The wrapper sets DISPLAY and calls this same comparison for windows alone.
        private_wx = "windows" in names and sys.platform == "linux" and not (os.getenv("DISPLAY") or os.getenv("WAYLAND_DISPLAY"))
        local = [n for n in names if not (private_wx and n == "windows")]
        with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
            jobs = [(n, pool.submit(run, n, False), pool.submit(run, n, True)) for n in local]
            differs = [(n, a.result(), b.result()) for n, a, b in jobs if not matches(n, a.result(), b.result())]
        # Then both say the same, but nothing has been compared.
        for n, a, _ in jobs:
            if "erl_parse" in a.result() and n != "syntax_error": sys.exit(f"{n} is no program:\n{a.result()[-600:]}")
        # OTP is late now and then on a busy computer. It is asked again, with nothing else running. This VM has to be right the first time.
        wrong = []
        for n, a, b in differs:
            shutil.rmtree(os.path.join(work, n + "-otp"))
            if not matches(n, run(n, False), b): wrong.append((n, a, b))
        for n, a, b in wrong: print(f"---- {n}\nOTP: {a[:2000]}\nhere: {b[:2000]}")
        failures = len(wrong)
        if private_wx:
            wrapper = os.path.join(HERE, "windows-xvfb.sh")
            if subprocess.run([wrapper], env={**os.environ, "VM": vm}).returncode:
                print("---- windows comparison under Xvfb failed")
                failures += 1
        print(f"{len(names) - failures} of {len(names)} programs behave as on OTP {release}, erts {version}" + (f", which was asked again {len(differs)} times" if differs else ""))
        sys.exit(1 if failures or not names else 0)
    finally: shutil.rmtree(work)


if __name__ == "__main__": main()
