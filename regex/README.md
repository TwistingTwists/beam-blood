# Regular expressions

Two packages. `regex` compiles patterns and finds matches as PCRE2 10.47 does in the way that OTP's `re` uses it. It has no
host capabilities and knows nothing of Erlang terms. `regex.cli` is a small driver for the comparison with OTP.

## Result

There is no known difference to OTP but those under [What is not the same](#what-is-not-the-same).

| Compared with `re` of OTP 28.5 and 29.1.2 | Answers for each release | Different |
| --- | --: | --: |
| Patterns and subjects from the test files of PCRE2 (6451 patterns) | 24,373 | 0 |
| Generated, seed 1, which is the default | 209,872 | 0 |
| Generated, seed 2 | 208,988 | 0 |
| Generated, seed 3 | 209,020 | 0 |
| Generated, seed 301 on 28.5 and 302 on 29.1.2 | 1,676,468 and 1,673,832 | 0 |

An answer is what `re:compile/2` says to a pattern, or `re:run/3` to a subject. With seed 1 and the
files together, 38,296 patterns compile, 48,155 do not, 70,171 subjects match and 68,065 do not. The others are the two match
limits, `badarg` and `internal_error`.

40,000,000 patterns of random bytes and pieces ran without a trap. A third of them compile.

## Run it

```sh
compat/otp/regex.py --otp BIN --otp BIN       # the comparison, about 10 s. BIN is a directory with `erl`
compat/otp/regex.py --seed 7 --count 1600000  # more of it, about 40 s
compat/otp/regex.py --time                    # the table under Speed
scripts/blood test regex                      # needs no Erlang
scripts/blood build regex.cli.main --opt 3 --lto full -o regex-cli
./regex-cli stress SEED COUNT                 # patterns that make no sense
```

The files of PCRE2 are part of the sources of OTP and are not in this repository. The script reads them from
`.cache/otp-emu/otp_src_*` and says so if they are not there. It prints a difference in a form that can be pasted into `erl`.

## What is compared

- Whether a pattern compiles, and if not, the text and the place of the error.
- The number of groups, whether the pattern counts as `unicode` and as one with CRLF, and the list of names.
- All groups of a match, as `{capture, all}`, `all_names` and a list of names and numbers give them.
- `match_limit` and `match_limit_recursion` with `report_errors`. Two in a hundred subjects run into the first and one in a
  hundred into the second, some with limits so low that each single count matters.
- Subjects and starts that are not UTF-8 or not at a character.

The generator makes a pattern as a tree, together with a text that it could match. It has nearly all constructs. One in eight
patterns gets damaged, and one in seven is only pieces in any order. The driver runs one match in steps of 1, the
next of 7, then of 100, and then one without a stop, so the comparison is also one of stopping and going on.

## Interface

```
let p = regex.compile(pattern, regex.Options { caseless: true })?     // fails with regex.Problem { text, at }
let r = regex.Run.new(p, offset, regex.RunOptions {})
let status = r.step(p, subject, 4000)
while status is .More { status = r.step(p, subject, 4000) }
if status is .Match { for i in 0..r.count() { let (from, to) = r.group(i) } }
```

`Options` and `RunOptions` have the names of `re`. `utf` is Erlang's `unicode`. `Newline` also has `Nul`, because `re` accepts
`{newline, nul}`.

`Pattern` is plain data. It can be cloned, and two are equal if source and options are.

| | |
| --- | --- |
| `groups` | The number of capturing groups |
| `names`, `name(i)` | The names in order, each with its group. A name that several groups have is there several times |
| `options.utf` | The third element of `re_pattern`. `(*UTF)` in a pattern does not change it |
| `uses_crlf()` | The fourth element |
| `newline`, `bsr_anycrlf` | What the pattern has in the end. `re:run/3` takes these options only if they are the same |

`Run.count()` is the number of groups up to the last one that is set, as in `{capture, all}`. `Run.group(i)` gives start and end, or
-1. `Run.pick(p, list)` and `Run.pick_names(p)` answer capture lists and `all_names`, with start and length.

A step is about one instruction, or a few characters of a repeat. All state is in `Run`, and nothing recurses on the subject. The
same subject has to be given each time.

| `Status` | What `re:run/3` makes of it |
| --- | --- |
| `More` | Call `step` again |
| `Match`, `NoMatch` | |
| `MatchLimit`, `DepthLimit` | `{error, match_limit}` and `{error, match_limit_recursion}` with `report_errors`, else `nomatch` |
| `HeapLimit`, `RecursionLoop` | `nomatch`, even with `report_errors` |
| `BadUtf`, `BadOffset` | `badarg` |
| `Internal` | The calling process ends with `internal_error`, and no `catch` stops it |

`RunOptions.no_utf_check` is for `re:internal_run/4`, which can say that a subject was checked before.

## Speed

A subject of 1 MB, something like the log of a server. All matches one after the other, the best of five, in milliseconds. OTP
28.5 on an Apple M2 with macOS. `compat/otp/regex.py --otp BIN --time` measures it.

| What | Pattern | Matches | OTP | here | times |
| --- | --- | --: | --: | --: | --: |
| a word that is rare | `segmentation fault` | 19 | 1.45 | 1.26 | 0.9 |
| a word without case | `connection refused`, caseless | 511 | 0.41 | 0.29 | 0.7 |
| one of some words | `error\|warning\|fatal\|panic` | 936 | 7.55 | 7.23 | 1.0 |
| a time stamp | `\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d` | 9316 | 8.06 | 7.92 | 1.0 |
| an address of a computer | `\b(?:\d{1,3}\.){3}\d{1,3}\b` | 9316 | 10.57 | 8.96 | 0.8 |
| an address for mail | `[\w.+-]+@[\w-]+\.[\w.-]+` | 920 | 25.76 | 26.91 | 1.0 |
| text in quotes | `"(?:[^"\\]\|\\.)*"` | 9316 | 13.65 | 10.51 | 0.8 |
| a line in parts | `^(\S+) (\S+) \[(\w+)\] (.*?): "(.*)" (\d+)$`, multiline | 9316 | 8.06 | 6.50 | 0.8 |
| a word twice | `\b(\w+) \1\b` | 3052 | 27.49 | 29.01 | 1.1 |
| names in Unicode | `\b\p{Lu}\p{Ll}+\b`, unicode, ucp | 1431 | 34.89 | 28.49 | 0.8 |

The machine was not idle. Between runs the numbers differ by up to a tenth, and a single one can be further off. OTP builds PCRE2
without its own compiler to machine code, so this is one interpreter against another.

## What is not the same

- **A reference to a group that ends before it starts.** `\C` can split a character, and then a group can end before its start.
  PCRE2 compares with memory outside the subject if such a reference is repeated. Here this ends at the end of the subject
  with `MatchLimit`.
- **A capture list behind a name that only `(?J)` allows twice.** For such a name OTP takes the first group that is set from the
  rest of the list. If the rest has a number that is no group, or another such name, OTP reads memory outside its table. As
  a rule it then finds nothing, and here that is always so.
- **`no_utf_check` with a subject that is not UTF-8.** PCRE2 says that anything can happen. Here there is some answer.
- **The limit for memory** counts what PCRE2 needs on a computer with 64 bits. Only `(*LIMIT_HEAP=` can make it small enough to
  matter.

The counts for `match_limit` and `match_limit_recursion` follow PCRE2 and are compared. They are still no promise, because PCRE2
changes them from version to version.

Some things are not split into steps: one comparison with a group, one `\X`, the check of a script run, and one
search for a byte that has to come later. Each takes at most one pass over the subject.

## Where OTP is surprising

All of this is what OTP answers, so it is what this answers:

- `[\x{df}-\x{3042}]` with `caseless` and `unicode` does not match U+3042. PCRE2 loses characters at the edges of its
  tables if a class has many ranges.
- `[\w\p{Any}]` with `ucp` and without `unicode` does not match `-`.
- `\w+\p{Mn}` with `unicode` and `ucp` never matches, and `\R+\s` does not match two line feeds. PCRE2 makes the repeat possessive,
  because it takes the two for sets that have nothing in common.
- `(?a)(b)(?<=\1)c` matches `bc`, but with `anchored` it does not compile: `internal error: bad code value in parsed_skip()`. While
  PCRE2 looks for the group, it takes the word with the options of `(?a)` for the end of the pattern.
- `(?(DEFINE)(?<x>b\K))(?=a(?&x))` on `ab` ends the calling process.

## Unicode

PCRE2 10.47 uses Unicode **16.0.0**, as the head of its tables in the sources of OTP 28.5 says.
`scripts/regex_tables.py` writes `unicode_tables.blood` from the files of that version:

```sh
python3 -I scripts/regex_tables.py DIRECTORY... > regex/unicode_tables.blood
```

They come from `https://www.unicode.org/Public/16.0.0/ucd/`. Some are also in `lib/stdlib/uc_spec` of OTP's sources. The script
names those it needs and refuses another version.

## What this does not show

- That `re` itself answers as on OTP. That is shown by [`compat/otp/expressions.erl`](../compat/otp/expressions.erl), with 60,000 calls through
  the VM.
- The generated subjects are short, most of them below 20 characters. Long ones, patterns near the limit of 64 KiB, and recursions
  with the lowest limits were compared apart from this script, with no difference left. That is not repeated by it.
- Not every rare thing shows up in 200,000 comparisons. Two differences took more than a million to find.
- What OTP does with memory outside its tables was not compared.

## Files

| File | What |
| --- | --- |
| `options.blood` | Options, `Status`, limits |
| `scan.blood`, `scan_class.blood` | From the pattern to a list of items, and nearly all errors |
| `items.blood`, `messages.blood` | Those items, and the texts of the errors |
| `measure.blood` | The lengths of lookbehinds |
| `build.blood`, `classes.blood` | From items to instructions, and the size that PCRE2 would need |
| `possessive.blood` | Which repeats need not go back |
| `analyse.blood` | Where a match can start |
| `program.blood` | Instructions and classes |
| `pattern.blood` | `compile` and `Pattern` |
| `run.blood` | `Run`, the search for a start, capture lists |
| `steps.blood`, `machine.blood` | The matcher and its stack |
| `single.blood` | Items that match one character, and their repeats |
| `cluster.blood` | `\X` and script runs |
| `newline.blood`, `text.blood`, `unicode.blood` | Line ends, characters, properties |
| `unicode_tables.blood` | Generated |
| `model_tests.blood` | The matcher against a small one that is plainly right |
| `regex_tests.blood` | The pieces one by one |
| `cli/` | The driver |
