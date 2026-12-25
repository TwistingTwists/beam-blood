#!/usr/bin/env python3
"""Compares the package `regex` with `re` of OTP: which patterns compile, the text and the place of the error of those that do
not, and for each subject what matches, all groups, the groups by name, and the answers with `report_errors`.

    compat/otp/regex.py                       200,000 generated comparisons and the files of PCRE2, with the `erl` on PATH
    compat/otp/regex.py --otp BIN --otp BIN   with the `erl` in each of these directories
    compat/otp/regex.py --seed 7 --count 1000000
    compat/otp/regex.py --files               only the files
    compat/otp/regex.py --time                how long both take for typical patterns, see regex/README.md
    compat/otp/regex.py --vm PATH             the same Erlang program on both sides, once on this project's VM
    DRIVER=path compat/otp/regex.py           with a driver that is already built
    HEAP=0 BUDGET=7 compat/otp/regex.py --vm PATH    as for compare.py

The files of PCRE2 are those that come with the sources of OTP. They are read from .cache if they are there. Only the patterns
and the subjects in them are used, because what `re` answers is what counts and not what PCRE2 prints.

A generated pattern comes with a text that it could match, and subjects are such texts, changed and unchanged. One in eight
patterns gets damaged, and one in seven is only pieces in any order. The same seed and count give the same cases. Exits 1
if one answer differs.
"""
import argparse, concurrent.futures, glob, os, random, re, shutil, struct, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
ENV = {**os.environ, "ERL_CRASH_DUMP": "/dev/null"}
FLAGS = ["anchored", "caseless", "dollar_endonly", "dotall", "extended", "firstline", "multiline", "no_auto_capture", "dupnames", "ungreedy",
         "unicode", "ucp", "never_utf", "no_start_optimize", "bsr_anycrlf", "bsr_unicode"]
NEWLINES = ["", "cr", "lf", "crlf", "anycrlf", "any", "nul"]
RUN_FLAGS = ["anchored", "notbol", "noteol", "notempty", "notempty_atstart"]
UNICODE, UCP = 1 << 10, 1 << 11
SUBJECTS = 4
CHUNK = 5000

# What `regex/cli/cases.blood` does, with `re`.
ERLANG = r"""
-module(regex_cases).
-export([main/1, time/1]).
main([In, Out]) ->
    logger:set_primary_config(level, none),
    {ok, Data} = file:read_file(In),
    {ok, File} = file:open(Out, [write, raw, binary]),
    patterns(Data, File, [], 0), ok = file:close(File), halt(0).
patterns(<<>>, File, Acc, _) -> ok = file:write(File, lists:reverse(Acc));
patterns(Data, File, Acc, 500) -> ok = file:write(File, lists:reverse(Acc)), patterns(Data, File, [], 0);
patterns(<<F:32, L:16, P:L/binary, N:16, Rest/binary>>, File, Acc, K) ->
    case re:compile(P, options(F)) of
        {ok, {re_pattern, G, U, C, _} = MP} ->
            {namelist, Names} = re:inspect(MP, namelist),
            Line = ["P ", integer_to_list(G), $\s, integer_to_list(U), $\s, integer_to_list(C), [[$\s, X] || X <- Names], $\n],
            {Subjects, After} = take(Rest, N, []),
            patterns(After, File, [answers(Subjects, MP, Names), Line | Acc], K + 1);
        {error, {Text, At}} -> skip(Rest, N, File, [["E ", integer_to_list(At), $\s, Text, $\n] | Acc], K)
    end.
skip(Rest, 0, File, Acc, K) -> patterns(Rest, File, Acc, K + 1);
skip(<<_:128, L:32, _:L/binary, Rest/binary>>, N, File, Acc, K) -> skip(Rest, N - 1, File, Acc, K).
take(Rest, 0, Acc) -> {lists:reverse(Acc), Rest};
take(<<F:32, Calls:32, Depth:32, At:32, L:32, S:L/binary, Rest/binary>>, N, Acc) -> take(Rest, N - 1, [{F, Calls, Depth, At, S} | Acc]).
%% An internal error ends the process, and no catch can stop it.
answers(Subjects, MP, Names) ->
    {Pid, Ref} = spawn_monitor(fun() -> exit({done, [answer(S, MP, Names) || S <- Subjects]}) end),
    receive
        {'DOWN', Ref, process, Pid, {done, Lines}} -> Lines;
        {'DOWN', Ref, process, Pid, _} when length(Subjects) =:= 1 -> "I\n";
        {'DOWN', Ref, process, Pid, _} -> [answers([S], MP, Names) || S <- Subjects]
    end.
answer({F, Calls, Depth, At, S}, MP, Names) ->
    Options = [report_errors, {offset, At}] ++ [{match_limit, Calls} || F band 32 =/= 0] ++ [{match_limit_recursion, Depth} || F band 64 =/= 0]
        ++ [O || {B, O} <- [{1, anchored}, {2, notbol}, {4, noteol}, {8, notempty}, {16, notempty_atstart}], F band B =/= 0],
    try re:run(S, MP, [{capture, all, index} | Options]) of
        {match, All} when Names =:= [] -> [$M, pairs(All), $\n];
        {match, All} ->
            {match, Named} = re:run(S, MP, [{capture, all_names, index} | Options]),
            {match, Listed} = re:run(S, MP, [{capture, listed(Names, lists:usort(Names)), index} | Options]),
            [$M, pairs(All), " |", pairs(Named), " |", pairs(Listed), $\n];
        nomatch -> "N\n";
        {error, match_limit} -> "L\n";
        {error, match_limit_recursion} -> "D\n"
    catch error:badarg -> "B\n" end.
%% Behind a name that only `(?J)` allows twice, OTP reads outside its table if a number is not that of a group. So all are.
listed(Names, Names) -> Names ++ [1, "none", 2, 0];
listed(Names, Unique) -> [0, hd(Names -- Unique), 2, 1, 0].
pairs(L) -> [[$\s, integer_to_list(A), $,, integer_to_list(B)] || {A, B} <- L].
options(F) ->
    [O || {B, O} <- lists:zip(lists:seq(0, 15), [anchored, caseless, dollar_endonly, dotall, extended, firstline, multiline, no_auto_capture, dupnames,
        ungreedy, unicode, ucp, never_utf, no_start_optimize, bsr_anycrlf, bsr_unicode]), F band (1 bsl B) =/= 0]
        ++ case F bsr 16 of 0 -> []; N -> [{newline, element(N, {cr, lf, crlf, anycrlf, any, nul})}] end.
time([F, P, In, Times]) ->
    {ok, Data} = file:read_file(In),
    {ok, MP} = re:compile(unicode:characters_to_binary(P), options(list_to_integer(F))),
    All = [begin T = erlang:monotonic_time(nanosecond), N = all(Data, MP, 0, 0, []), {erlang:monotonic_time(nanosecond) - T, N} end
        || _ <- lists:seq(1, list_to_integer(Times))],
    {Best, Found} = lists:min(All),
    io:format("~b ~b~n", [Found, Best]), halt(0).
all(S, MP, At, N, O) ->
    case re:internal_run(S, MP, [{capture, first, index}, {offset, At} | O], At =:= 0) of
        {match, [{A, 0}]} when A < byte_size(S) -> all(S, MP, A + 1, N + 1, O);
        {match, [{_, 0}]} -> N + 1;
        {match, [{A, L}]} -> all(S, MP, A + L, N + 1, O);
        nomatch -> N
    end.
"""


# Parts that `Maker.pieces` puts in any order.
PIECES = r"""( ) [ ] { } * + ? | ^ $ . \ - , : = ! < > ' # & a b A x 0 1 2 9 z ( ) ) ) ) a b c
(? (?: (?= (?! (?<= (?<! (?> (?| (?<n> (?P<n> (?<n2> (?'n' (?P=n) (?P>n) (?&n) \k<n> \k'n' \k{n} (?R) (?1) (?-1) (?+1) \g1 \g{-1} \g{n} \g'n' \g<1(1)> (?R(1)) (?1(1,'n')) (?P>n(1))
(?(1) (?(-1) (?(+1) (?(<n>) (?('n') (?(R) (?(R1) (?(R&n) (?(DEFINE) (?(VERSION>=10) (?(VERSION=10.47) (?(VERSION>= (?(?=a) (?(?C1)(?=a) (?i) (?-i) (?^ (?^- (?xx) (?a) (?aD) (?r) (?J) (?#
(?C) (?C1) (?C'ab') (?C{x}) (* (*ACCEPT) (*ACCEPT:x) (*FAIL) (*F) (*COMMIT) (*COMMIT: (*SKIP) (*SKIP:m) (*THEN) (*THEN:m) (*PRUNE:m) (*MARK:m) (*:m) (*pla: (*napla: (*nlb: (*asr: (*sr: (*sr (*scs:(1)
(*UTF) (*UTF8) (*UCP) (*CRLF) (*ANY) (*BSR_ANYCRLF) (*NO_JIT) (*NOTEMPTY) (*LIMIT_MATCH= (*LIMIT_DEPTH=5) (*LIMIT_HEAP=3) (*LIMIT_RECURSION=9999999999) (*TURKISH_CASING) (*CASELESS_RESTRICT)
\Q \E \Q]\E \p{L} \P{Lu} \p{ \p{sc=Greek} \p{scx:Han} \p{bidi_class=R} \p{^Lu} \p{l&} \pL \p{Greek \P \X \R \K \G \b \B \A \z \Z \C \N \H \V \d \D \s \S \w \W \u \U \L \l \i
\x{ \o{ \g{ \N{U+ \N{ \c \cA \07 \8 \10 \377 [:alpha:] [:^digit:] [.a.] [=a=] [^ [[:<:]] (?[ ]) && -- {0} {2,3} {1,} {,2} {65535} {65536} é σ € 😀""".split() + [" ", " & ", " - ", "\n", "\t"]


class Maker:
    """Makes patterns. Each part is a pair of the pattern and a text that it may match."""

    def __init__(self, seed):
        self.r = random.Random(seed)

    def pick(self, *weighted):
        """One of pairs of a weight and a value."""
        n = self.r.randrange(sum(w for w, _ in weighted))
        for w, v in weighted:
            n -= w
            if n < 0: return v

    def start(self):
        r = self.r
        self.utf = r.random() < 0.45
        self.ucp = r.random() < (0.4 if self.utf else 0.12)
        self.groups, self.names, self.depth, self.behind = 0, [], 0, 0
        self.total = r.choice([0, 1, 2, 3])
        plain = ["a", "a", "b", "b", "c", "A", "B"]
        if r.random() < 0.5: plain += ["1", "_", " ", "\n"]
        if r.random() < 0.2: plain += ["\r", "\n", "\r\n", "\x0b", "\x85"]
        if r.random() < 0.15: plain += ["k", "K", "s", "S", "i", "I"]
        if self.utf:
            if r.random() < 0.7: plain += ["é", "É", "ß", "ẞ"]
            if r.random() < 0.3: plain += ["\u212a", "ſ", "k", "s", "σ", "ς", "Σ", "ı", "İ", "i", "Ǆ", "ǅ", "ǆ", "\u1c84", "т", "Т", "ᲄ"]
            if r.random() < 0.3: plain += ["\u0301", "e", "👍", "🏽", "\u200d", "👩", "🇩", "🇪", "각", "ᄀ", "ᅡ", "ᆨ", "\u2028", "\u0903", "\u0600"]
            if r.random() < 0.15: plain += ["あ", "ア", "漢", "ー", "ㄅ", "한", "α", "я", "٣", "３", "१", "\u0660", "。", "\ue000", "\U0010ffff", "\u0378"]
        elif r.random() < 0.3: plain += ["é", "É", "\xb5", "\xff", "\xa0", "\x80", "ß"]
        self.plain = plain

    def char(self): return self.r.choice(self.plain)

    def quote(self, c):
        """A character as a pattern may have it."""
        r = self.r
        if len(c) > 1: return "".join(self.quote(x) for x in c)
        n = ord(c)
        if c in " #\n" and r.random() < 0.5: return "\\" + c
        if r.random() < 0.9: return ("\\" + c) if c in "\\^$.|?*+()[]{}" else c
        forms = ["\\x{%x}" % n, "\\o{%o}" % n]
        if n < 256: forms += ["\\x%02x" % n, "\\%03o" % n]
        if n < 32 or n == 127: forms += ["\\c" + chr(n ^ 64)]
        if self.utf: forms += ["\\N{U+%x}" % n]
        if c.isalnum() is False and n < 128: forms += ["\\" + c]
        names = {"\n": "\\n", "\r": "\\r", "\t": "\\t", "\x0c": "\\f", "\x1b": "\\e", "\x07": "\\a"}
        return names[c] if c in names and r.random() < 0.7 else r.choice(forms)

    PROPERTIES = ["L", "Lu", "Ll", "L&", "Lt", "N", "Nd", "P", "Z", "S", "M", "Mn", "Cc", "C", "Cn", "Any", "Xan", "Xwd", "Xsp", "Xps", "Xuc", "Greek", "Latin", "Han",
                  "sc=Greek", "scx=Deva", "script extensions = hira", "Common", "Zyyy", "bidi_class:L", "bc=EN", "bidiclass = AL", "Alphabetic", "Lowercase", "Upper", "ASCII",
                  "Emoji", "ExtPict", "WSpace", "Dash", "ahex", "Cased", "ri", "Inherited", "Katakana", "Hangul", "Cyrl", "Unknown", "co", "^Lu", "Xyz", "lc"]

    def prop(self):
        r = self.r
        name = r.choice(self.PROPERTIES) if r.random() < 0.6 else r.choice(["L", "Lu", "Ll", "L&", "N", "Z"])
        if len(name) == 1 and r.random() < 0.3: return r.choice("pP") if r.random() < 0.02 else "\\" + r.choice("ppP") + name
        return "\\" + r.choice("ppP") + "{" + name + "}"

    TYPES = {"\\d": "1", "\\D": "a", "\\s": " ", "\\S": "b", "\\w": "a", "\\W": " ", "\\h": " ", "\\H": "a", "\\v": "\n", "\\V": "a", "\\R": "\n", "\\X": "a", "\\N": "a",
             "\\C": "a", ".": "a"}

    def set(self):
        """A class in brackets."""
        r = self.r
        out, sample = [], None
        for _ in range(self.pick((3, 1), (4, 2), (3, 3), (1, 5))):
            kind = self.pick((10, "char"), (5, "range"), (3, "type"), (3, "posix"), (2 if self.utf or self.ucp else 1, "prop"), (1, "odd"))
            c = self.char()[-1]
            if kind == "char":
                out.append(self.quote(c) if c not in "]" else "\\]")
                sample = sample or c
            elif kind == "range":
                d = self.char()[-1]
                if c > d and r.random() < 0.95: c, d = d, c
                out.append(self.quote(c) + "-" + self.quote(d))
                sample = sample or c
            elif kind == "type":
                t = r.choice(["\\d", "\\D", "\\s", "\\S", "\\w", "\\W", "\\h", "\\H", "\\v", "\\V", "\\b", "\\N", "\\R", "\\X", "\\B"][:11 if r.random() < 0.97 else 15])
                out.append(t)
                sample = sample or self.TYPES.get(t, "\b")
            elif kind == "posix":
                n = r.choice(["alpha", "lower", "upper", "alnum", "ascii", "blank", "cntrl", "digit", "graph", "print", "punct", "space", "word", "xdigit"])
                if r.random() < 0.02: n = r.choice(["foo", "Alpha", ""])
                out.append("[:" + r.choice(["", "", "^"]) + n + ":]")
            elif kind == "prop": out.append(self.prop())
            else: out.append(r.choice(["-", "^", "[", "\\Qa-c\\E", "\\E", "[.a.]", "[=a=]", "[:", "&&", "--", "||", "~~", "#", " ", "\\-", "a-\\d", "\\d-a", "-a"]))
        body = "".join(out)
        if r.random() < 0.02: body = "]" + body
        return "[" + r.choice(["", "", "", "^"]) + body + "]", sample or self.char()

    def single(self):
        r = self.r
        kind = self.pick((40, "char"), (6, "dot"), (12, "type"), (14, "set"), (5 if self.utf else 2, "prop"), (1, "quoted"))
        if kind == "char":
            c = self.char()
            return self.quote(c), c
        if kind == "dot": return ".", self.char()
        if kind == "type":
            t = r.choice(list(self.TYPES))
            return t, self.TYPES[t]
        if kind == "set": return self.set()
        if kind == "prop": return self.prop(), self.char()
        c = self.char() + self.char()
        return "\\Q" + c + "\\E", c

    def name(self): return self.r.choice(["n", "n", "m", "ab", "N1"])

    def named(self): return self.r.choice(self.names) if self.names and self.r.random() < 0.95 else self.name()

    def number(self):
        top = max(self.groups, 1)
        return self.r.randint(1, top) if self.r.random() < 0.85 else self.r.randint(0, top + 2)

    def signed(self):
        n = self.number()
        return self.r.choice([str(n), str(n), "-" + str(self.r.randint(1, max(self.groups, 1))), "+1"])

    def reference(self):
        r = self.r
        n, text = self.number(), self.char()
        if r.random() < 0.3 and self.names:
            m = self.named()
            return r.choice(["\\k<%s>", "\\k'%s'", "\\k{%s}", "\\g{%s}", "(?P=%s)"]) % m, text
        return r.choice(["\\%d" % n, "\\%d" % n, "\\g%d" % n, "\\g{%s}" % self.signed(), "\\g{ %d }" % n, "\\g-1"]), text

    def call(self):
        r = self.r
        if r.random() < 0.2: head = "R"
        elif r.random() < 0.3 and self.names: head = r.choice(["&", "P>"]) + self.named()
        else:
            head = self.signed()
            if r.random() < 0.2: return "\\g" + r.choice(["<%s>", "'%s'"]) % r.choice([head, self.named()]), self.char()
        if r.random() < 0.2: head += "(" + ",".join(self.listed() for _ in range(r.randint(1, 3))) + ")"
        return "(?" + head + ")", self.char()

    def listed(self):
        n = self.signed()
        return self.r.choice([n, n, "<%s>" % self.named(), "'%s'" % self.named()])

    def group(self):
        """Something in parentheses."""
        r = self.r
        self.depth += 1
        kind = self.pick((24, "capture"), (14, "plain"), (6, "named"), (5, "atomic"), (4, "reset"), (6, "options"), (7, "ahead"), (4, "not"), (5, "behind"), (4, "notbehind"),
                         (6, "if"), (1, "loose"), (1, "script"), (1, "scan"))
        try:
            if kind == "capture":
                self.groups += 1
                p, s = self.alternatives()
                return "(" + p + ")", s
            if kind == "named":
                self.groups += 1
                n = self.name()
                self.names.append(n)
                p, s = self.alternatives()
                return r.choice(["(?<%s>", "(?'%s'", "(?P<%s>"]) % n + p + ")", s
            if kind == "plain":
                p, s = self.alternatives()
                return "(?:" + p + ")", s
            if kind == "atomic":
                p, s = self.alternatives()
                return r.choice(["(?>", "(?>", "(*atomic:"]) + p + ")", s
            if kind == "reset":
                before, most, parts = self.groups, self.groups, []
                for _ in range(r.randint(1, 3)):
                    self.groups = before
                    parts.append(self.sequence())
                    most = max(most, self.groups)
                self.groups = most
                return "(?|" + "|".join(p for p, _ in parts) + ")", r.choice(parts)[1]
            if kind == "options":
                p, s = self.alternatives()
                return "(?" + self.options() + ":" + p + ")", s
            if kind == "ahead":
                p, s = self.alternatives()
                return r.choice(["(?=", "(?=", "(*pla:", "(*positive_lookahead:"]) + p + ")", r.choice(["", s])
            if kind == "not":
                p, s = self.alternatives()
                return r.choice(["(?!", "(?!", "(*nla:"]) + p + ")", ""
            if kind in ("behind", "notbehind"):
                self.behind += 1
                p, s = self.alternatives()
                self.behind -= 1
                return r.choice(["(?<=", "(?<=", "(*plb:"] if kind == "behind" else ["(?<!", "(?<!", "(*nlb:"]) + p + ")", ""
            if kind == "loose":
                p, s = self.alternatives()
                return r.choice(["(?*", "(*napla:", "(?<*", "(*naplb:"]) + p + ")", ""
            if kind == "script":
                p, s = self.alternatives()
                return r.choice(["(*sr:", "(*script_run:", "(*asr:"]) + p + ")", s
            if kind == "scan":
                p, s = self.alternatives()
                return r.choice(["(*scs:(", "(*scan_substring:("]) + ",".join(self.listed() for _ in range(r.randint(1, 2))) + ")" + p + ")", ""
            yes, s = self.sequence()
            no, t = self.sequence() if r.random() < 0.7 else (None, "")
            if r.random() < 0.02: no = (no or "") + "|a"
            what = r.random()
            if what < 0.45: test = "(" + r.choice([self.signed(), self.signed(), "<%s>" % self.named(), "'%s'" % self.named(), self.named()]) + ")"
            elif what < 0.6: test = r.choice(["(R)", "(R1)", "(R%d)" % self.number(), "(R&%s)" % self.named(), "(VERSION>=10.4)", "(VERSION=10.47)", "(VERSION>=11)"])
            elif what < 0.68: test, no = "(DEFINE)", None
            else:
                p, _ = self.alternatives()
                test = r.choice(["(?=", "(?!", "(?<=", "(?<!", "(*pla:", "(*nlb:"]) + p + ")"
            return "(?" + test + yes + ("" if no is None else "|" + no) + ")", r.choice([s, t])
        finally:
            self.depth -= 1

    def options(self):
        r = self.r
        if r.random() < 0.15: return "^" + "".join(r.sample("imsnx", r.randint(0, 2)))
        def some(n): return "".join(r.choice(["i", "i", "m", "s", "x", "xx", "n", "J", "U", "i", "aD", "aS", "aW", "aP", "aT", "a", "r"]) for _ in range(r.randint(*n)))
        return some((1, 2)) if r.random() < 0.7 else some((0, 1)) + "-" + "".join(r.sample("imsxnUJ", 1))

    def verb(self):
        r = self.r
        v = r.choice(["ACCEPT", "FAIL", "F", "COMMIT", "PRUNE", "SKIP", "THEN", "THEN", "SKIP", "PRUNE", "MARK:m", ":m", "PRUNE:m", "SKIP:m", "SKIP:o", "THEN:m", "COMMIT:m", "ACCEPT:m",
                      "MARK:o", "FAIL:m", "MARK", "FOO"][:20 if r.random() < 0.97 else 22])
        return "(*" + v + ")", ""

    def item(self):
        r = self.r
        kind = self.pick((52, "single"), (22 if self.depth < 4 else 0, "group"), (6, "place"), (5, "reference"), (3 if self.behind == 0 else 1, "call"), (self.verbs, "verb"),
                         (2, "option"), (1, "odd"))
        if kind == "place":
            p = r.choice(["^", "$", "\\b", "\\B", "\\A", "\\z", "\\Z", "\\G", "\\K", "^", "$", "\\b", "[[:<:]]", "[[:>:]]"])
            return (p, "") if r.random() < 0.95 else (p + "*", "")
        if kind == "verb": return self.verb()
        if kind == "option": return "(?" + self.options() + ")", ""
        if kind == "odd": return r.choice(["(?#x)", "(?C)", "(?C1)", "(?C'ab')", "(?C256)", " ", "#c\n", "\\Q\\E", "\\E", "\\y", "\\i", "{", "}", "]", "{,", "()", "(?:)", "(?=)", "(?!)", "\\L", "\\8", "\\00", "\\x{110000}", "\\g", "\\k"]), ""
        p, s = {"single": self.single, "group": self.group, "reference": self.reference, "call": self.call}[kind]()
        if r.random() < 0.38:
            q, least, most = r.choice([("*", 0, 3), ("*", 0, 3), ("+", 1, 3), ("+", 1, 3), ("?", 0, 1), ("?", 0, 1), ("{2}", 2, 2), ("{1,2}", 1, 2), ("{0,2}", 0, 2), ("{,2}", 0, 2), ("{2,}", 2, 4),
                                       ("{0}", 0, 0), ("{1}", 1, 1), ("{ 1, 3 }", 1, 3), ("{0,1}", 0, 1), ("{2,3}", 2, 3), ("{3,2}", 0, 0)][:16 if r.random() < 0.98 else 17])
            q += r.choice(["", "", "", "?", "+"])
            if len(s) < 12: s = s * r.randint(least, most)
            p += q
            if r.random() < 0.01: p += "*"
        return p, s

    def sequence(self):
        parts = [self.item() for _ in range(self.pick((1, 0), (6, 1), (6, 2), (3, 3), (1, 5)) if self.depth else self.r.randint(1, 5))]
        return "".join(p for p, _ in parts), "".join(s for _, s in parts)[:24]

    def alternatives(self):
        parts = [self.sequence() for _ in range(self.pick((6, 1), (4, 2), (1, 3)))]
        return "|".join(p for p, _ in parts), self.r.choice(parts)[1]

    LEADS = ["(*UTF)", "(*UCP)", "(*CR)", "(*LF)", "(*CRLF)", "(*ANY)", "(*ANYCRLF)", "(*NUL)", "(*BSR_ANYCRLF)", "(*BSR_UNICODE)", "(*NOTEMPTY)", "(*NOTEMPTY_ATSTART)", "(*NO_START_OPT)",
             "(*NO_AUTO_POSSESS)", "(*NO_DOTSTAR_ANCHOR)", "(*NO_JIT)", "(*LIMIT_MATCH=50)", "(*LIMIT_DEPTH=9)", "(*LIMIT_RECURSION=12)", "(*LIMIT_HEAP=1000)", "(*CASELESS_RESTRICT)",
             "(*TURKISH_CASING)", "(*LIMIT_MATCH=)", "(*utf)"]

    def pieces(self):
        """What hardly ever makes sense."""
        r = self.r
        p = "".join(r.choice(PIECES) for _ in range(r.randint(1, 13)))
        if r.random() < 0.5: p += ")" * max(0, p.count("(") - p.count(")"))
        return p, "".join(self.char() for _ in range(r.randint(0, 7)))

    def pattern(self):
        """Options and a pattern as bytes, with a text for it."""
        r = self.r
        self.start()
        self.verbs = r.choice([0, 0, 0, 0, 0, 8])
        p, s = self.pieces() if r.random() < 0.15 else self.alternatives()
        flags = (UNICODE if self.utf else 0) | (UCP if self.ucp else 0)
        for bit, odds in enumerate([.05, .25, .05, .15, .08, .06, .15, .04, .5 if len(set(self.names)) < len(self.names) else .04, .05, 0, 0, .01, .15, .06, .03]):
            if r.random() < odds: flags |= 1 << bit
        if flags >> 14 & 3 == 3: flags &= ~(1 << 15)
        if r.random() < 0.2: flags |= r.randint(1, 6) << 16
        if r.random() < 0.08: p = "".join(r.choice(self.LEADS) for _ in range(r.randint(1, 2))) + p
        if r.random() < 0.125:
            for _ in range(r.randint(1, 2)):
                i = r.randrange(len(p) + 1)
                p = r.choice([p[:i], p[i:], p[:i] + p[i + 1:], p[:i] + r.choice("()[]{}*+?|^$.\\-,:=!<>'#&abR01PQEkgxpK\n") + p[i:]])
        data = p.encode("utf-8", "surrogatepass") if self.utf else p.encode("latin-1", "replace")
        if self.utf and r.random() < 0.01:
            i = r.randrange(len(data) + 1)
            data = data[:i] + bytes([r.randrange(128, 256)]) + data[i:]
        return flags, data, s

    def subject(self, sample):
        """The options of a run, both limits, the offset and the subject."""
        r = self.r
        s = sample
        if r.random() < 0.65:
            for _ in range(r.randint(1, 4)):
                i = r.randrange(len(s) + 1)
                s = r.choice([s[:i] + self.char() + s[i:], s[:i] + self.char() + s[i:], s[:i] + s[i + 1:], self.char() + s, s + self.char(), s + s, s.swapcase()])
        if r.random() < 0.15: s = "".join(self.char() for _ in range(r.randint(0, 9)))
        s = s[:30]
        data = s.encode("utf-8") if self.utf else s.encode("latin-1", "replace")
        if self.utf and r.random() < 0.02:
            i = r.randrange(len(data) + 1)
            data = data[:i] + bytes([r.randrange(128, 256)]) + data[i:]
        offset = 0
        if data and r.random() < 0.2: offset = r.randrange(len(data) + 1)
        if r.random() < 0.003: offset = len(data) + 1
        flags = 32
        for bit, odds in enumerate([.04, .06, .06, .05, .05]):
            if r.random() < odds: flags |= 1 << bit
        calls, depth = 3000, 0
        if r.random() < 0.1: calls = r.choice([0, 1, 2, 3, 5, 8, 13, 20, 40, 80])
        if r.random() < 0.06: flags, depth = flags | 64, r.choice([0, 1, 2, 3, 4, 5, 7, 10, 20])
        return flags, calls, depth, offset, data


def packed(cases):
    out = []
    for flags, pattern, subjects in cases:
        out.append(struct.pack(">IH", flags, len(pattern)) + pattern + struct.pack(">H", len(subjects)))
        for f, calls, depth, offset, s in subjects: out.append(struct.pack(">IIIII", f, calls, depth, offset, len(s)) + s)
    return b"".join(out)


def generated(seed, number, count):
    m = Maker(f"{seed}.{number}")
    cases = []
    while count > 0:
        flags, pattern, sample = m.pattern()
        cases.append((flags, pattern, [m.subject(sample) for _ in range(SUBJECTS)]))
        count -= SUBJECTS
    return cases


def from_files():
    """The patterns and subjects of the test files of PCRE2. What cannot be said to `re` is left out."""
    letters = {"i": 1 << 1, "m": 1 << 6, "s": 1 << 3, "x": 1 << 4, "n": 1 << 7}
    words = {"anchored": 1, "caseless": 2, "dollar_endonly": 4, "dotall": 8, "extended": 16, "firstline": 32, "multiline": 64, "no_auto_capture": 128, "dupnames": 256,
             "ungreedy": 512, "utf": UNICODE, "ucp": UCP, "no_start_optimize": 1 << 13, "bsr=anycrlf": 1 << 14, "bsr=unicode": 1 << 15,
             **{"newline=" + n: i << 16 for i, n in enumerate(NEWLINES) if n}}
    runs = {"anchored": 1, "notbol": 2, "noteol": 4, "notempty": 8, "notempty_atstart": 16}
    escapes = {"n": 10, "r": 13, "t": 9, "f": 12, "a": 7, "e": 27, "b": 8, "v": 11, "\\": 92}

    def subject(line, utf):
        out, i, flags, offset = bytearray(), 0, 32, 0
        line = line.decode("latin-1")
        while i < len(line):
            c = line[i]
            i += 1
            if c != "\\":
                out.append(ord(c))
                continue
            c = line[i:i + 1]
            i += 1
            if c == "=":
                for word in line[i:].split(","):
                    word = word.strip()
                    if word in runs: flags |= runs[word]
                    elif word.startswith("offset="): offset = int(word[7:])
                break
            if c == "x":
                m = re.match(r"\{([0-9a-fA-F]+)\}|([0-9a-fA-F]{1,2})", line[i:])
                if not m: continue
                i += m.end()
                n = int(m[1] or m[2], 16)
                if n > 0x10ffff or n > 255 and not utf: return None
                out += chr(n).encode("utf-8", "surrogatepass") if utf and m[1] else bytes([n])
            elif c == "o" and line[i:i + 1] == "{":
                j = line.index("}", i)
                n = int(line[i + 1:j], 8)
                if n > 255 and not utf: return None
                out += chr(n).encode("utf-8", "surrogatepass") if utf else bytes([n])
                i = j + 1
            elif c in "01234567" and c:
                m = re.match("[0-7]{1,3}", line[i - 1:])
                out.append(int(m[0], 8) & 255)
                i += m.end() - 1
            elif c in escapes: out.append(escapes[c])
            elif c == "[": return None
            else: out += c.encode("latin-1")
        return flags, 100000, 0, offset, bytes(out)

    cases = []
    for path in sorted(glob.glob(os.path.join(ROOT, ".cache/otp-emu/otp_src_*/lib/stdlib/test/re_SUITE_data/testoutput*"))):
        lines = open(path, "rb").read().split(b"\n")
        i, current = 0, None
        while i < len(lines):
            line = lines[i]
            i += 1
            if current is not None and line[:4] == b"    ":
                try: s = subject(line.strip(), current[0] & UNICODE != 0)
                except ValueError: s = None
                if s and s[3] >= 0: current[2].append(s)
                continue
            if not line or line[:1] not in b"/!\"',-:%~`" or line[:3] == b"---": continue
            # A pattern ends with the character it starts with, maybe some lines later.
            ends = re.compile(rb"((?:[^\\%s]|\\.)*)%s" % ((re.escape(line[:1]),) * 2), re.S)
            text = line[1:]
            current, first = None, i
            while not ends.match(text) and i < min(first + 40, len(lines)):
                text += b"\n" + lines[i]
                i += 1
            found = ends.match(text)
            if not found:
                i = first
                continue
            end = found.end() - 1
            flags, usable, pattern = 0, True, text[:end]
            for n, word in enumerate(text[end + 1:].decode("latin-1").strip().split(",")):
                word = word.strip()
                if word in words: flags |= words[word]
                elif n == 0 and not re.search("[a-z]{4}|[=_]", word):
                    for c in word: flags |= letters.get(c, 0)
                elif word == "hex":
                    try: pattern = b"".join(bytes.fromhex(a.decode()) if a else b[1:-1] for a, b in re.findall(rb"([0-9a-fA-F]{2})|('[^']*'|\"[^\"]*\")", pattern))
                    except ValueError: usable = False
                elif word in ("literal", "alt_bsux", "extra_alt_bsux", "expand", "posix", "alt_extended_class", "convert=glob"): usable = False
            if flags >> 14 & 3 == 3: usable = False
            if usable and len(pattern) < 65536:
                current = (flags, pattern, [])
                cases.append(current)
    return cases


def shown(case, subject):
    """A difference as something to paste into `erl`."""
    def binary(b): return "<<" + ",".join(str(x) for x in b) + ">>"
    flags, pattern, _ = case
    options = [n for i, n in enumerate(FLAGS) if flags >> i & 1] + (["{newline," + NEWLINES[flags >> 16] + "}"] if flags >> 16 else [])
    text = "    %% %r\n    " % pattern
    if subject is None: return text + "re:compile(%s, [%s])." % (binary(pattern), ",".join(options))
    f, calls, depth, offset, s = subject
    run = ["report_errors", "{offset,%d}" % offset] + (["{match_limit,%d}" % calls] if f & 32 else []) + (["{match_limit_recursion,%d}" % depth] if f & 64 else [])
    run += [n for i, n in enumerate(RUN_FLAGS) if f >> i & 1]
    return text + "f(P), {ok, P} = re:compile(%s, [%s]), re:run(%s, P, [%s]).  %% %r" % (binary(pattern), ",".join(options), binary(s), ",".join(run), s)


def erl(otp, vm, *arguments):
    """The command that runs a function of the program above, on the BEAM or on this project's VM with OTP's libraries."""
    program = ["-noshell", "-run", "regex_cases", *arguments]
    if not vm: return [os.path.join(otp, "erl") if otp else "erl", "+S", "1", *program]
    root = os.path.dirname(os.path.dirname(os.path.realpath(shutil.which("erl", path=otp or None))))
    with open(root + "/releases/start_erl.data") as f: version = f.read().split()[0]
    how = [x for name, option in (("HEAP", "--heap"), ("BUDGET", "--budget")) if name in os.environ for x in (option, os.environ[name])]
    return [vm, *how, "--", "-root", root, "-bindir", f"{root}/erts-{version}/bin", "-progname", "erl", "--", "-home", os.environ["HOME"], "--", *program]


def answers(command, cwd, out):
    """The lines that the program writes to the file `out`."""
    said = subprocess.run(command, cwd=cwd, env=ENV, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if said.returncode: raise RuntimeError("%s ended with %d: %s" % (os.path.basename(command[0]), said.returncode, said.stdout[:500]))
    with open(out, "rb") as f: lines = f.read().split(b"\n")
    os.remove(out)
    return lines


def compared(work, name, driver, vm, otps, cases):
    """Runs cases on all sides. The number of comparisons, what they were, and what differs."""
    path = os.path.join(work, name)
    with open(path, "wb") as f: f.write(packed(cases))
    if not vm:
        own = subprocess.run([driver, "run", path], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        mine = own.stdout.split(b"\n")
        if own.returncode: return 0, {}, ["the driver ended with %d: %s" % (own.returncode, own.stderr.decode())]
    counts, wrong, number = {}, [], 0
    for otp in otps:
        try:
            theirs = answers(erl(otp, None, "main", path, path + ".otp"), work, path + ".otp")
            if vm: mine = answers(erl(otp, vm, "main", path, path + ".own"), work, path + ".own")
        except RuntimeError as e: return 0, {}, [str(e)]
        k, number = 0, 0
        for case in cases:
            a, b = mine[k] if k < len(mine) else b"", theirs[k] if k < len(theirs) else b""
            k += 1
            number += 1
            counts[b[:1]] = counts.get(b[:1], 0) + 1
            if a != b: wrong.append("%s\n    own: %s\n    otp: %s" % (shown(case, None), a.decode("latin-1"), b.decode("latin-1")))
            if a[:1] != b[:1]:
                # Only one of them goes on with the subjects.
                (mine if a[:1] == b"P" else theirs)[k:k + len(case[2])] = []
                continue
            if b[:1] != b"P": continue
            for s in case[2]:
                a, b = mine[k] if k < len(mine) else b"", theirs[k] if k < len(theirs) else b""
                k += 1
                number += 1
                counts[b[:1]] = counts.get(b[:1], 0) + 1
                if a != b: wrong.append("%s\n    own: %s\n    otp: %s" % (shown(case, s), a.decode("latin-1"), b.decode("latin-1")))
    os.remove(path)
    return number, counts, wrong


def job(work, driver, vm, otps, seed, number, count):
    return compared(work, "cases%d" % number, driver, vm, otps, generated(seed, number, count))


# Typical patterns for `--time`: what each is, the options, and the pattern.
TIMED = [
    ("a word that is rare", [], "segmentation fault"),
    ("a word without case", ["caseless"], "connection refused"),
    ("one of some words", [], "error|warning|fatal|panic"),
    ("a time stamp", [], r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d"),
    ("an address of a computer", [], r"\b(?:\d{1,3}\.){3}\d{1,3}\b"),
    ("an address for mail", [], r"[\w.+-]+@[\w-]+\.[\w.-]+"),
    ("text in quotes", [], r'"(?:[^"\\]|\\.)*"'),
    ("a line in parts", ["multiline"], r'^(\S+) (\S+) \[(\w+)\] (.*?): "(.*)" (\d+)$'),
    ("a word twice", [], r"\b(\w+) \1\b"),
    ("names in Unicode", ["unicode", "ucp"], r"\b\p{Lu}\p{Ll}+\b"),
]


def timed_subject():
    """Something like the log of a server, a million bytes."""
    r, lines, size = random.Random(1), [], 0
    words = "the request was sent to a server that did not answer in time and will be tried again after some seconds of waiting".split()
    names = ["Zoë", "Jürgen", "Søren", "Ada", "Łukasz", "Grace", "Émile", "Σοφία", "Иван"]
    while size < 1_000_000:
        text = " ".join(r.choice(words) for _ in range(r.randrange(4, 14)))
        if r.random() < 0.1: text += " by %s for %s@mail%d.example.org" % (r.choice(names), r.choice(words), r.randrange(9))
        if r.random() < 0.05: text += r' \"Connection refused\"'
        if r.random() < 0.002: text += " segmentation fault"
        level = r.choice(["info"] * 12 + ["debug"] * 6 + ["warning", "error"])
        line = '2026-%02d-%02dT%02d:%02d:%02d 10.%d.%d.%d [%s] worker %d: "%s" %d\n' % (r.randrange(1, 13), r.randrange(1, 29), r.randrange(24), r.randrange(60), r.randrange(60),
            r.randrange(256), r.randrange(256), r.randrange(256), level, r.randrange(100), text, r.randrange(100000))
        lines.append(line)
        size += len(line.encode())
    return "".join(lines).encode()


def measure(work, driver, vm, otp):
    """All matches of each pattern in the same subject, one after the other. The best of five for both."""
    path = os.path.join(work, "subject")
    with open(path, "wb") as f: f.write(timed_subject())
    print("| What | Pattern | Matches | OTP, ms | here, ms | times |\n|---|---|--:|--:|--:|--:|")
    for what, options, pattern in TIMED:
        flags = str(sum(1 << FLAGS.index(x) for x in options))
        ask = ["time", flags, pattern, path, "5"]
        said = [subprocess.run(command, cwd=work, env=ENV, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, check=True).stdout.split() for command in (erl(otp, None, *ask), erl(otp, vm, *ask) if vm else [driver, *ask])]
        (found, theirs), (own_found, own) = said
        if found != own_found: sys.exit("%s: %s matches, and %s here" % (pattern, found, own_found))
        shown = "`%s`%s" % (pattern.replace("|", "\\|"), ", " + ", ".join(options) if options else "")
        print("| %s | %s | %s | %.2f | %.2f | %.1f |" % (what, shown, found.decode(), int(theirs) / 1e6, int(own) / 1e6, int(own) / int(theirs)))


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--otp", action="append", help="a directory with `erl`, can be given more than once")
    a.add_argument("--vm", type=os.path.abspath, help="this project's VM")
    a.add_argument("--seed", type=int, default=1)
    a.add_argument("--count", type=int, default=200_000, help="how many answers to compare at least, for each release")
    a.add_argument("--jobs", type=int, default=4)
    a.add_argument("--show", type=int, default=10, help="how many differences to print")
    a.add_argument("--files", action="store_true")
    a.add_argument("--time", action="store_true")
    o = a.parse_args()
    otps, work, began = o.otp or [""], tempfile.mkdtemp(prefix="regex-compare-"), time.time()
    try:
        driver = os.environ.get("DRIVER") or os.path.join(work, "driver")
        if driver.startswith(work) and not o.vm:
            built = subprocess.run([os.path.join(ROOT, "scripts", "blood"), "--db", os.path.join(ROOT, ".cache", "regex-db"), "build", "regex.cli.main", "--opt", "3", "--lto", "full", "-o", driver],
                                   cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if built.returncode: sys.exit(built.stdout.decode())
        with open(os.path.join(work, "regex_cases.erl"), "w") as f: f.write(ERLANG)
        # The oldest compiler, so that all can load it.
        made = subprocess.run([os.path.join(otps[0], "erlc") if otps[0] else "erlc", "-o", work, os.path.join(work, "regex_cases.erl")], env=ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if made.returncode: sys.exit(made.stdout.decode())
        if o.time: return measure(work, driver, o.vm, otps[0])
        total, counts, wrong = 0, {}, []
        with concurrent.futures.ProcessPoolExecutor(o.jobs) as pool:
            files = from_files()
            jobs = [pool.submit(compared, work, "files%d" % i, driver, o.vm, otps, files[i::4]) for i in range(4)] if files else []
            if not o.files:
                # Every third subject has a pattern that does not compile, so it gets no answer.
                wanted = o.count * 8 // 5
                parts = [CHUNK] * (wanted // CHUNK) + ([wanted % CHUNK] if wanted % CHUNK else [])
                jobs += [pool.submit(job, work, driver, o.vm, otps, o.seed, i, n) for i, n in enumerate(parts)]
            for k, j in enumerate(jobs):
                n, c, w = j.result()
                if files and k < 4: files_done = n + (files_done if k else 0)
                else: total += n
                for x in c: counts[x] = counts.get(x, 0) + c[x]
                wrong += w
        if files: print("%d answers from the files of PCRE2, %d patterns" % (files_done, len(files)))
        else: print("no files of PCRE2 in .cache")
        if not o.files: print("%d generated answers, seed %d" % (total, o.seed))
        names = {b"P": "compile", b"E": "do not", b"M": "match", b"N": "nomatch", b"L": "match_limit", b"D": "match_limit_recursion", b"B": "badarg", b"I": "internal_error"}
        print("on %d of OTP together: %s" % (len(otps), ", ".join("%d %s" % (counts.get(x, 0), names[x]) for x in names)))
        for w in wrong[:o.show]: print(w)
        print("%d different, %.0f s" % (len(wrong), time.time() - began))
        return 1 if wrong else 0
    finally: shutil.rmtree(work)


if __name__ == "__main__": sys.exit(main())
