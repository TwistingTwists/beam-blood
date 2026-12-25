# Reading `.beam` files

Two packages. `beam` parses the bytes of a file and has no host capabilities. `beam.cli`
opens files and prints what `beam` found in them.

**It executes nothing.** No instruction runs, no literal becomes a term, no import is looked up. That is what [`vm/`](../vm)
does with what this package found.

## Result

Every module in the `lib/*/ebin` directories of OTP 29.1.2 and Elixir 1.20.5 gives the same summary as
OTP's own tools give, byte for byte.

| Files | Compared | Equal | Different | Instructions |
| --- | --- | --- | --- | --- |
| OTP 29.1.2 and Elixir 1.20.5 | 1768 (1321 and 447) | 1768 | 0 | 3,385,218 |
| Fixtures compiled during the check | 8 | 8 | 0 | 1,799 |

There is no difference to explain. What the comparison cannot see is listed below.

One process reads all 1768 files (62,525,684 bytes, of which 13,708,014 are `Code` chunks) and prints
13.9 MB of summaries. Five runs in a row took 0.16 to 0.17 s of wall time, on a shared
8-core arm64 machine with macOS. Take that as an indication only: it is not a benchmark, and nothing was
compared with it.

## What is compared

The summary has one fact per line: module name, chunks with offset and size, atoms, imports, exports,
locals, lambdas, size of the string table, number, size and checksum of the literals, the fixed fields of
the line and type tables, the code header, number of instructions and operands, and how often each opcode
occurs.

It also has a checksum over every opcode and every operand in order: kind and value. So two equal
summaries mean the same instructions, not only as many.

`compare.escript` makes the official side:

- `beam_lib` gives chunks, atoms, imports, exports, locals and literals.
- `beam_disasm` gives lambdas and instructions. Its public function replaces numbers by the names they
  stand for, so the script compiles OTP's own, unchanged source of the module with all functions
  exported and calls the decoder inside. The public function must report as many instructions.
- `beam_opcodes` gives names, numbers and arities. `gen_opcodes.escript` writes `opcodes.blood` from
  the same module. OTP generates it from `genop.tab`, which is not part of an installation.

No official function returns the fixed fields of `Code`, `Line`, `Type` and `AtU8`, or the order of the
export and local tables. The script reads those itself with bit syntax, and checks that the tables hold
the entries `beam_lib` returned.

## What this does not show

- **Literals are counted, not decoded.** Blood checks the size and first byte of each one and the
  checksum of the whole table. `vm` builds the terms.
- **The entries of the line table and the type table are not compared**, only their fixed fields. `vm` reads the lines, and its
  comparison with OTP looks at the stack traces that come of them. Nothing reads the types.
- **Accepted does not mean safe to run.** Atoms, literals and labels must exist, and types if there is a type table. Not checked:
  register numbers, the import a call refers to, whether an operand's kind suits its instruction, that
  each label is defined once, and everything OTP's `beam_validator` looks at.
- **Nine opcodes that the assembler accepts are in none of the 1768 files**: `bs_test_tail2`, `set_tuple_element`, five of the six
  for native records, which OTP 29 has added, and `executable_line` and `debug_line`, which a fixture has. No file has an inline
  float or a character operand; those are tested with bytes written by hand.
- **Two things that OTP's loader accepts and its disassembler partly does not.** A module compiled with `+strip_types` has no type table, but
  still the indexes into it: the check compares its instructions with those of the module that has the table. And
  `<<_:(1 bsl 64)>>` puts a size into the code that needs more than 64 bits. The reader gives it as `Huge`, and no binary matches it.
- Files compressed as a whole (`erlc +compressed`) and files older than the `AtU8` chunk are refused. OTP itself unpacks the first when it loads them.
- One version of OTP on one machine is what `check.sh` repeats. Before the move to OTP 29 it ran with OTP 28.5 and Elixir 1.20.0,
  and all 1758 modules agreed. Only the generated table changed: OTP 29 has seven opcodes more, and its files use one of them.

What the files showed: OTP 28 and 29 write the long form of the atom table and do not compress literals. One
of the 1768, `test_server_node.beam`, has the classic forms of both. Both are read; Blood's standard
library inflates zlib.

## Malformed files

Every read is bounds-checked, and bad input is `beam.Malformed`: an offset and one of 21 faults. Memory
grows with what was read, never with a count from the file. A compressed literal table may inflate to
64 MiB at most. A trap would end the process with status 101.

The tests reach every fault. `check.sh` damages real files, prints `parsed+refused` for each kind of
damage, and met no trap. The sizes, and with them the counts, depend on the path of the checkout, which
the compiler writes into a file:

| File | Bytes | Every truncation | With the size put right | One random byte | Extreme words |
| --- | --- | --- | --- | --- | --- |
| `beam_tiny` | 536 | 0+536 | 3+521 | 2243+2757 | 182+354 |
| `beam_fixture` | 3700 | 0+3700 | 0+3688 | 2497+2503 | 1087+2613 |
| `beam_fixture`, classic form | 3172 | 0+3172 | 0+3160 | 2516+2484 | 985+2187 |
| `beam_fixture`, debug build | 8332 | 0+8332 | 8+8312 | 3563+1437 | 4737+3595 |
| `Elixir.BeamFixture` | 7744 | 0+7744 | 0+7732 | 4008+992 | 5584+2160 |

"Extreme words" sets each aligned 32-bit word to 0, `7fffffff`, `80000000` and `ffffffff` in turn. Many
damaged files parse, and rightly so: chunks like `Docs` and `Dbgi` are not read, and one register number
is as good as another to a reader.

## How many opcodes

[`opcode_usage.tsv`](opcode_usage.tsv) has all the numbers: each opcode with its count, share, cumulative
share, number of files, and the counts for OTP and Elixir apart.

| | Opcodes |
| --- | --- |
| Numbers assigned up to OTP 29 | 191 |
| of these, still accepted by its assembler | 132 |
| in at least one of the 1768 files | 123 |
| cover 90% of all instructions | 27 |
| cover 99% | 63 |
| cover 99.9% | 95 |

All 123 are among the 132, so an implementation for these files can leave out the 59 obsolete ones.

Coverage of instructions flatters a partial implementation, since one unknown opcode keeps a whole module
from loading. Taking opcodes in order of frequency, this is how many it takes until that share of the
files uses no other. A better order may need fewer:

| Files | Opcodes |
| --- | --- |
| 50% | 81 |
| 90% | 108 |
| 99% | 116 |
| 100% | 123 |

Two warnings for planning. These counts are of instructions **in files**, not of instructions executed:
`label`, `line` and `func_info` alone are 29.6% and do no work in a running program. And opcodes are not
the whole cost: the same files import 302 different functions of the module `erlang`, which a VM has to
provide as well.

## Run it

```sh
beam/check.sh              # everything above; a few seconds
UPDATE=1 beam/check.sh     # after a change of OTP or Elixir: writes opcodes.blood and opcode_usage.tsv
scripts/blood test beam beam/cli
scripts/blood build beam.cli.main -o beam-cli
./beam-cli FILE|DIRECTORY...
./beam-cli --stress SEED COUNT FILE...
```

`check.sh` needs OTP and Elixir on `PATH`. It fails if a file differs, if a fixture does not compile, if
either generated file is out of date, or if the comparison accepts a checksum that was changed on purpose.
The workspace needs the members `beam` and `beam/cli`.

`blood test` needs no Erlang: its modules are put together by hand in `assemble_tests.blood`. Damage to
files from the real compiler is part of `check.sh`, because no compiled file is checked in.

## Files

| File | What |
| --- | --- |
| `container.blood` | Chunks |
| `term.blood` | The compact encoding of operands |
| `tables.blood` | Atoms, imports, exports, locals, lambdas, literals |
| `code.blood` | Code header, a walk over the instructions, the checksum |
| `module.blood` | A module as a whole |
| `summary.blood` | The summary. `compare.escript` writes the same format |
| `opcodes.blood` | Generated |
| `fault.blood` | Every way a file can be malformed |
| `fixtures/` | Sources compiled during the check |
