# Running `.beam` files

Package `vm` is the third engine of the runtime: it runs modules as `erlc` and `elixirc` write them, unchanged, with as many
processes as they start, on one core. This is what [milestone 0.2](../docs/roadmap.md#done-02-atomvm-parity) asked for. Since
[0.3](../docs/roadmap.md#done-03-otp-itself-and-native-code) it also **boots an installed OTP and loads its native
libraries and drivers**, both unmodified.

```sh
scripts/blood build vm.cli.main --opt 3 --lto full -o vm-cli
erlc hello.erl && ./vm-cli -pa . -pa "$(erl -noshell -eval 'io:put_chars(code:lib_dir(stdlib, ebin)), halt().')" hello
```

It calls `hello:start/0` and prints what that returns. A module that is called and not loaded yet is looked for in the `-pa`
directories. OTP's own `lists`, `maps`, `string` and so on are such modules: nothing of them is written again here. Some functions
of `erlang` are Erlang code, too, such as `spawn/1` with a fun. For those the directories of OTP's `erts` and `kernel` are needed.

### In place of `beam.smp`

`erl` ends in a small program of OTP, `erlexec`, that starts `beam.smp` from the directory in `BINDIR`. With this VM under that name in a copy
of the directory, everything above it is OTP's own:

```sh
root=$(erl -noshell -eval 'io:put_chars(code:root_dir()), halt().'); mkdir otp-bin
ln -s "$root"/erts-*/bin/* otp-bin/; rm otp-bin/beam.smp; ln -s "$PWD/vm-cli" otp-bin/beam.smp
ROOTDIR=$root BINDIR=$PWD/otp-bin EMU=beam PROGNAME=erl otp-bin/erlexec -noshell -eval 'io:format("~p~n", [application:which_applications()]), halt().'
```

Only `-noshell` works so far: the interactive shell wants a terminal that delivers single keys.

## Result

**485 of 485** tests of AtomVM answer what they answer on Erlang/OTP: 377 sequential ones, 81 with processes, code loading or a port,
and 27 of [its libraries](../compat/atomvm/README.md#how-the-library-tests-run). That holds for the modules of OTP 28.5 and for those of
OTP 29.1.2. No test is left out and no native trap was met.

**OTP's own library modules answer 305,800 generated calls as on OTP**, exceptions included, and 311,900 with OTP 29.1.2. 266,200 of
them are of the ten modules that the milestone names: `lists` 91,000, `maps` 40,800, `string` 28,400, `gb_sets` 21,000,
`binary` 20,300, `queue` 19,000, `gb_trees` 15,000, `rand` 11,100, `orddict` 10,500 and `base64` 9,100. The other nine are `sets`, `ordsets`,
`dict`, `proplists`, `array`, `calendar`, `unicode`, `json` and `uri_string`.

**An installed OTP boots**: `init`, `kernel`, `stdlib` and `sasl`, from OTP's own boot script. The same processes, applications and tables are
there afterwards. [78 programs](../compat/otp/boot.py) that OTP's `erlexec` starts have the same output, error output and exit status
as with `beam.smp`. From `erl -noshell` to the end of `halt()` it takes 0.053 seconds. The BEAM without JIT takes 0.069, and with it 0.114.

**OTP's `crypto` and `asn1` load as they are installed**, machine code included, and so does any other library that was made for `erl_nif.h`:
all 180 functions of that header exist. 120,000 generated calls of the two answer as on OTP.

**Drivers load, too**, with all 110 functions of `erl_driver.h`, and ports run [on nothing else](../docs/decisions/0015-ports-are-processes-with-drivers.md). OTP's
`runtime_tools` writes its trace files with one. OTP's `wx`, a native library that borrows two functions of drivers for it, opens windows.

**OTP's compiler runs here and writes the same files.** All modules of `stdlib` were compiled once, 96 of OTP 28.5 and 98 of OTP 29.1.2. Each
check repeats that with 14 of them.

One integer or `ok` per test is a coarse verdict, so more is checked:

| Check | OTP 28.5 | OTP 29.1.2 |
| --- | ---: | ---: |
| AtomVM's sequential tests | 377 of 377 | 377 of 377 |
| AtomVM's tests with processes, code loading or a port | 81 of 81 | 81 of 81 |
| AtomVM's library tests, on its libraries | 27 of 27 | 27 of 27 |
| All of them, collecting garbage whenever possible | 482 of 482 | 482 of 482 |
| AtomVM's library tests on OTP's own libraries, after booting OTP | 27 of 27 | 27 of 27 |
| Programs started by OTP's `erlexec` | 78 of 78 | 78 of 78 |
| Modules of `stdlib` compiled here, equal to those compiled on OTP | 14 of 14 | 14 of 14 |
| Generated calls of built-in functions, answers different from OTP | 0 of 207,627 | 0 of 209,127 |
| Generated calls of OTP's library modules, answers different from OTP | 0 of 305,800 | 0 of 311,900 |
| Generated steps with `ets`, files on the disk and in memory, compressed streams, packets, counters and patterns, and mistakes of all kinds, different from OTP | 0 of 388,018 | 0 of 388,018 |
| Generated regular expressions with subjects and options, different from OTP | 0 of 100,000 | 0 of 100,000 |
| Generated calls of native libraries, 120,000 of them of `crypto` and `asn1`, and of drivers, different from OTP | 0 of 235,003 | 0 of 235,003 |
| Calls that once had another answer than OTP, most of them generated | 0 of 16,621 | 0 of 16,621 |
| Questions about processes, answers different from OTP | 0 of 527 | 0 of 527 |
| Random groups of processes, whose members see something different | 0 of 60 | 0 of 60 |
| Random work with binaries, answers different from OTP | 0 of 60 | 0 of 60 |
| Modules of the installation that load | 1311 of 1311 | 1321 of 1321 |

And one that OTP cannot judge. The interpreter has shortcuts, and `--plain` turns them off. [28 programs](../compat/inside/inside.erl) look at their own reductions,
memory and collections, in six ways of running. With and without the shortcuts they see the same.

- **A generated call** compares the value, or class, reason and the top entry of the stack trace, with the `error_info` that OTP
  explains errors from. [`compat/otp`](../compat/otp) makes them: built-in functions, operators, and OTP's own formatting of
  terms.
- **A call of a library module** compares the value, or class, reason and the whole stack trace with file names and lines.
  [`library.erl`](../compat/otp/library.erl) calls every exported function of the 19 modules, and stops if it does not know one. Some
  arguments are wrong on purpose. The first run found 7,009 differences with few causes, although all 458 tests
  of AtomVM's table had passed.
- **What of these modules is not compared**: 14 functions whose answer depends on the time, on where the computer is or on how
  something is made inside, such as `calendar:local_time/0` and `rand:seed/1`. The order in which a map lists its keys, which Erlang
  leaves open. And two things in stack traces that the BEAM does only with its JIT: it forgets the caller when something that is no
  fun is called last, and gives other lines for code that `base64` had inlined. There this VM agrees with the BEAM without JIT.
  Local times were compared once, by hand: 160,000 in each of six time zones, equal wherever the time exists exactly once.
- **A question about processes** is a small program: what arrives in which order, what `process_info/2` says, which error a wrong
  argument gives. They cover links, monitors, aliases, exit signals, priority messages, timers, names, suspending, `spawn_opt`,
  `spawn_request`, tables, `on_load` and loading.
- **A random group** has five processes that link, monitor, send, trap, kill and replace each other in 60 steps. Compared is what each
  step answered and what everybody has seen in the end.
- **Questions and groups also run with turns of 7 reductions** instead of 4000, so that processes take turns at other places. The
  groups and the binaries also run with a collection whenever possible. A tenth of the generated steps and native calls runs in both ways.
- **Three tests are not run when collecting whenever possible**, because they look at how much memory a process has.
- **Loading** means that every instruction is one the engine has. All 447 modules of Elixir 1.20.5 load, too. It does not mean that
  the functions a module calls exist: of the 469 built-in ones that OTP and Elixir import, 422 do. `compat/otp/functions.py` counts
  them, and all that the emulator has: 478 of 542 in OTP 28.5, 480 of 553 in OTP 29.1.2. Each absent one is in
  [`absent.tsv`](../compat/otp/absent.tsv) with the stage that brings it.
- **Damaged files**: 45,000 copies of real modules with bytes changed are loaded in each check, and are refused or accepted
  without a trap. They are not run. Of 224,000 more, made once by hand, one kind did trap: a fun with more free variables than
  arguments. It is refused now.
- OTP answers late now and then when the computer is busy, and then `[]` where a message was meant to be. And if a turn ends just before a
  built-in function that fails, its stack trace has the line of the next call: about one time in 40, with the JIT and without. So where answers
  differ OTP is asked again. This VM has to be right the first time.

```sh
compat/atomvm/setup.sh                       # once
vm/check.sh                                  # all of it, about two minutes
OTHER_OTP=/path/to/other/bin vm/check.sh     # with the modules of two releases
scripts/blood test vm
```

## How it works

| | |
| --- | --- |
| Terms | One tagged 64-bit word. Small integers, atoms and `[]` are in it, the rest is an offset into the process's heap or into the literals that all processes share |
| Instructions | The loader turns each BEAM instruction into at most one of its own, with operands decoded and labels resolved. Where these are registers and small integers it takes a shorter form |
| The interpreter | Two loops: a small one for sequential code, and one that does everything else and may end the turn. No program can tell which of them did something (ADR [16](../docs/decisions/0016-a-second-loop-for-sequential-code.md)) |
| Processes | Plain data between turns. An address, a mailbox and a budget come from [the runtime](../runtime), where a process is an actor and a reduction a unit of its budget |
| Between processes | Only signals, which are taken in at the start of a turn and when `receive` finds nothing. Links, monitors, exits, names and `process_info/2` are signals, too |
| Messages | Copied once by the sender into one piece of memory, and once by the receiver into its heap |
| Garbage collection | Copying, one process at a time, in two generations, at the points where the BEAM's instructions say how many registers are alive. Binaries of 256 bytes and more are outside the heaps and counted |
| Failures | Found before the operation that would trap, noted, and handled by one instruction that looks for the handler |
| Built-in functions | Only what is also built into the BEAM. Everything else is OTP's own module |
| The outside | None: `caps: []`, no `Unsafe`. Time, random bytes, modules, sockets and external programs come from the host, which is `vm/cli` |

Asking for a module that is not loaded puts the process to sleep until the host has loaded it. How the structures are made for several
cores is in ADR [12](../docs/decisions/0012-one-scheduler-per-core.md).

## Speed

Processes and messages take 0.81 of the time of the BEAM without JIT. Sequential code takes 3.1 times as long as there. A full replacement
[has to beat the JIT](../docs/roadmap.md#the-gate), and for sequential code it is 5.6 times away from that.

Run in turns with the VM of 0.2, sequential code became 8% faster and the programs with processes 6% slower. [The gate of
0.3](../docs/roadmap.md#the-gate-of-03) has the limits, and says why three programs lost more than 10%.

The same `.beam` files on several machines. Medians in microseconds, lower is better. [`bench/vm`](../bench/vm) has the programs, the
script and the results. The BEAM is OTP 28.5, once as installed and once built without its JIT.

### Processes and messages

| Program | What it does | Here | BEAM, JIT | BEAM, interpreter | Here / JIT |
| --- | --- | ---: | ---: | ---: | ---: |
| `spawn_one` | 150,000 processes, one after the other: start it, see it end | 77,703 | 116,828 | 111,686 | 0.67 |
| `spawn_alive` | 100,000 processes alive at once. Each then sends one message | 61,589 | 129,673 | 123,502 | 0.47 |
| `spawn_linked` | 90,000 linked processes, one after the other. Their exits are messages | 45,483 | 78,619 | 73,212 | 0.58 |
| `ping` | 450,000 times there and back between two processes | 131,945 | 216,426 | 214,422 | 0.61 |
| `pairs` | The same, 100 pairs at once | 136,395 | 221,546 | 221,841 | 0.62 |
| `ping_100_words` | 180,000 times there and back with a list of 50 numbers | 149,442 | 163,711 | 163,244 | 0.91 |
| `ping_100_kb` | 300 times with a list of 6,400 numbers | 30,178 | 13,465 | 14,227 | 2.24 |
| `ping_binary` | 60,000 times with a binary of 100,000 bytes | 25,939 | 34,973 | 34,775 | 0.74 |
| `ring` | 600,000 messages around 1,000 processes | 95,583 | 147,861 | 156,216 | 0.65 |
| `crowd` | 600,000 messages from 100 processes to one | 50,005 | 69,497 | 69,982 | 0.72 |
| `call` | 180,000 times what `gen_server:call` does: monitor, ask, wait, demonitor | 91,312 | 131,470 | 133,416 | 0.69 |
| `call_behind` | 60,000 such calls with 1,000 other messages in the mailbox | 38,467 | 49,394 | 53,827 | 0.78 |
| `search_behind` | 6,000 answers without a reference, found behind 1,000 other messages | 101,449 | 25,420 | 34,059 | 3.99 |
| `patient` | 450,000 times there and back, waiting with a timeout that never comes | 140,376 | 242,243 | 247,887 | 0.58 |
| `timers` | 300,000 timers set and cancelled | 46,181 | 49,081 | 50,438 | 0.94 |
| **Time here, relative to it** | | | **0.83** | **0.81** | |

The last line is the geometric mean of the ratios. **One waiting process takes 959 bytes here and 1,983 or more on the BEAM**: resident memory
with 100,000 of them, compared with none.

- **Thirteen of fifteen programs take less time here than on the BEAM**, down to 0.47. Starting a process and seeing it end takes 0.52
  microseconds here and 0.78 there. A message there and back takes 0.29 and 0.48.
- **Part of that is a head start.** The BEAM locks and counts atomically so that all its schedulers can work at once. This VM has only
  one so far and does not pay for that yet. The gate of stage 0.5 will show how much remains.
- **Two are slower.** `search_behind` is nothing but the interpreter, looking at a thousand messages for each answer: 4.0 times. Real
  calls have a reference in them, and then both skip what is older (`call_behind`). `ping_100_kb` copies a long list twice, when it is
  sent and when it is received. The BEAM can write it straight into the heap of the receiver: 2.2 times.
- **The BEAM got its best setting.** Each program ran with a scheduler per core and with a single one, and the faster of the two is in the
  table. With a single one it also got `+IOs false`: on macOS it otherwise asks the system for events before every turn, and takes
  three to four times as long. The programs run nearly everything in one process after the other, so more schedulers gain it little.
- **AtomVM** managed the first program in 2,124 milliseconds and none of the others within 20 seconds. It is made for a few processes in
  little memory.
- Only macOS on one computer, with other programs open. Medians of five runs. The slowest run of a program was at most 2.38 times
  the fastest. Nothing here is about real applications.

### Sequential code

Thirteen programs with one process.

| Program | Here | BEAM, JIT | BEAM, interpreter | AtomVM, interpreter |
| --- | ---: | ---: | ---: | ---: |
| `fib` | 52,890 | 8,445 | 32,767 | 223,678 |
| `tak` | 90,592 | 8,091 | 44,720 | 320,628 |
| `reverse` | 74,304 | 54,473 | 41,792 | 3,204,744 |
| `quicksort` | 97,193 | 37,438 | 51,869 | 3,782,030 |
| `queens` | 31,586 | 4,460 | 16,967 | 186,796 |
| `sieve` | 35,442 | 18,903 | 13,400 | 6,094,734 |
| `floats` | 37,016 | 18,448 | 22,488 | 4,602,276 |
| `tuples` | 57,691 | 11,933 | 20,951 | 149,716 |
| `maps` | 32,419 | 33,794 | 13,604 | 176,725 |
| `parse` | 96,669 | 8,069 | 50,735 | 315,273 |
| `build` | 95,758 | 5,049 | 26,532 | 389,726 |
| `closures` | 76,673 | 21,601 | 33,827 | 537,308 |
| `catches` | 59,522 | 35,062 | 31,312 | 470,244 |
| **Time here, relative to it** | | **3.9** | **2.1** | **0.09** |

- **The interpreter of the BEAM is the fair rival, and it is 1.6 to 3.6 times as fast.** With the JIT it is 19 times as fast at most, and not
  faster at all in `maps`. The largest distance, to both, is in `build`, which makes long binaries out of small pieces.
- **Against AtomVM this engine is faster in all thirteen**, from 2.6 times for tuples to 172 for programs with much
  garbage. A likely reason for the second, not measured, is that AtomVM keeps heaps as small as it can, for microcontrollers.
- Medians of five runs, for AtomVM of two, each while other programs left most of the computer alone. The slowest run of a program was at most 1.24 times the fastest.

### Built-in libraries

What a program does inside `ets`, `re`, `zlib` and `crypto`, and what it costs to call a function in a native library. Time here, relative to
the BEAM without JIT and with it. The columns "least" and "most" are single programs.

| | Programs | BEAM, interpreter | Least | Most | BEAM, JIT |
| --- | ---: | ---: | ---: | ---: | ---: |
| `ets`: insert, look up, select and walk, four kinds of tables; counters, names, `match`, `foldl` | 20 | **1.42** | 0.75 | 2.48 | 1.52 |
| `re:run`, `re:split`, `re:replace`, `re:compile` | 12 | **1.32** | 0.81 | 2.06 | 1.31 |
| `zlib:compress/1`, 1 MB | 1 | **1.01** | | | 1.01 |
| `zlib:uncompress/1` of that | 1 | **1.33** | | | 1.34 |
| `crypto:hash(sha256, _)`, 1 MB | 1 | **1.03** | | | 1.01 |
| The same with 32 bytes, 20,000 times | 1 | **1.73** | | | 1.91 |
| `crypto:crypto_one_time/5`, AES of 1 MB | 1 | **2.37** | | | 2.24 |
| A native function with an integer in and out | 1 | **3.65** | | | 3.95 |

- **Regular expressions are slower by a third than a C library that was tuned for decades**, PCRE2 without its JIT. The engine is
  [safe Blood](../regex/README.md).
- **A call into a native library misses its limit, which is 2 times.** The interpreter's loop around the call is the larger part of the reason:
  without any call in it a round takes 17.8 nanoseconds here and 4.3 there, of the 26.6 that the limit allows in all. The call itself takes 29 and
  9 nanoseconds. Two switches of stacks and an engine without `Unsafe` are in that.
- Of `zlib` the compression itself is the system's library here, too. Only what is around it is compared.

## What is different from the BEAM

Known, and not hidden by the tests above:

- **One core.** `erlang:system_info(schedulers)` says 1. Stage 0.5 changes that.
- **Priorities are remembered and have no effect.** All processes take turns in one queue.
- **`kernel` runs only if OTP was booted.** A function that is started directly, as in the first example, has no `application`, no `logger`,
  no code server and no files. `~p` cannot print an atom there, because OTP asks `kernel` how.
- **No interactive shell.** `prim_tty` reads whole lines from the standard input, never single keys.
- **Every call of the operating system stops all processes** until it returns. The BEAM has threads for slow disks. Functions of
  native libraries that ask for such a thread run on the only one there is.
- **`crypto:strong_rand_bytes/1` is built in as long as OTP was not booted**, because AtomVM's tests call it. After booting it is OTP's own.
- **A crash dump is short.** It has the reason and the version, and nothing about processes.
- **Of a socket there is only opening and closing.** Stage 0.4 brings the rest, and with it the driver `tcp_inet` that `gen_tcp` uses.
- **A long search through a table is not interrupted**, and one through an ordered set with only the first part of a key known looks at
  every row, where the BEAM looks at a range.
- **Code that was purged leaves its memory behind**, and so does every value that `persistent_term` ever had. To programs a purged module
  is gone, and processes that still use it are ended, as on the BEAM.
- **A native library or a driver can crash this VM**, as it can crash the BEAM. Nothing here protects from that.
- **What a driver can tell apart**: long data may reach `outputv` in fewer or more pieces, if it had been cut out of longer binaries. The numbers of ports
  are larger, and a newer port may have a smaller one, which `otp_5119` of OTP's `port_SUITE` does not accept. A driver that is locked as a whole may open another port, where the BEAM waits for itself for ever.
- **Nobody is warned** when a program switches on the functions that are only for tests, `erts_debug:set_internal_state/2`.
- **There is no port `forker`** in the list of ports. On the BEAM it belongs to the program that starts others.
- **`dbg` can write trace files, but nothing is traced yet.** That is a part of the test ladder.
- **No other node can be reached.** What needs one gets `noconnection`, as on the BEAM with a node that is not there.
- **Maps list their keys in another order**, which Erlang's documentation leaves open. Up to 32 keys it is the order of terms. Larger maps
  are trees as on the BEAM, but by another hash, so their order is this VM's own. Programs that print a map show it.
- **Local time in an hour that exists twice, or not at all**, is taken for standard time. What the BEAM answers there comes from the C
  library of the system.
- **Sizes and reductions are this VM's own.** What `process_info/2` says about memory and work is measured, but in other units than the
  BEAM's.
- **Native records**, new in OTP 29, do not exist. Asking whether a term is one works and says no, which `io_lib` relies on. A
  module that makes or reads one is refused. OTP and Elixir have none.
- The last digit of `math:sin/1` and its like depends on the C library. The comparison looks at 13 decimals.
- A compiled pattern of `binary:compile_pattern/1` is a tuple that shows its contents, and `term_to_binary` with `local` marks
  its result with a fixed number.
- A damaged module that loads may stop the whole VM with a fault or a trap when run. The BEAM does not check modules
  either, but here it was not even tried.

## Files

| File | What |
| --- | --- |
| `term.blood`, `map.blood` (sorted arrays up to 32 keys, trees above), `bits.blood`, `blobs.blood`, `big.blood`, `atoms.blood` | Terms, the heap they are in, and long binaries outside of it |
| `load.blood`, `code.blood`, `modules.blood`, `hatch.blood` | From a file to the engine's own instructions, and the functions that load. `on_load` |
| `exec.blood`, `segments.blood`, `funs.blood`, `trace.blood` | The interpreter, matching of binaries, funs, exceptions |
| `process.blood`, `signals.blood`, `timers.blood` | What one process consists of, what processes tell each other, and when |
| `ports.blood`, `sockets.blood`, `persistent.blood`, `counters.blood` | Opening ports and asking about them, sockets, `persistent_term`, `atomics` and `counters` |
| `tables.blood`, `table_walks.blood`, `specifications.blood` | `ets`: single rows, everything that goes through a table, match specifications |
| `boot.blood`, `versions.blood`, `system_info.blood`, `terminal.blood` | What starts first, two versions of a module and purging, what a system says about itself, standard input and output |
| `resources.blood`, `disk.blood`, `codecs.blood`, `expressions.blood` | Things that end with the last reference to them: open files, compressed streams, patterns |
| `natives*.blood`, `number.blood`, `floats.blood`, `dates.blood`, `phash.blood`, `md5.blood`, `random.blood` | Built-in functions |
| `atomvm.blood` | 19 functions that only AtomVM's libraries need, and only they get |
| `compare.blood`, `external.blood`, `show.blood` | Order of terms, the external term format, terms as text |
| `libraries.blood`, `nif/` | Native libraries: the engine's half, and the half in C that they and drivers are linked to |
| `drivers.blood`, `driver_table.blood` | What happens between a port and its driver, and `erl_ddll` |
| `packets.blood` | `erlang:decode_packet/3` |
| `*_tests.blood` | Tests of single parts. `link_tests.blood` goes through all orders in which two processes can link and unlink |
| `cli/` | The host: reads files and clocks, runs programs, prints the result |
