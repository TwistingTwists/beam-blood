#!/usr/bin/env python3
"""Writes the Unicode tables of the package `regex`.

    python3 -I scripts/regex_tables.py DIRECTORY... > regex/unicode_tables.blood

The directories hold files of the Unicode Character Database, version 16.0.0. That is the version of
PCRE2 10.47, and another one is refused. The files come from

    https://www.unicode.org/Public/16.0.0/ucd/

and those needed are the ones named in FILES. OTP has some of them in `lib/stdlib/uc_spec`.
"""

import os
import re
import sys

VERSION = "16.0.0"
FILES = [
    "UnicodeData.txt", "CaseFolding.txt", "PropList.txt", "GraphemeBreakProperty.txt", "emoji-data.txt",
    "Scripts.txt", "ScriptExtensions.txt", "PropertyAliases.txt", "PropertyValueAliases.txt",
    "DerivedCoreProperties.txt", "DerivedBidiClass.txt", "BidiMirroring.txt",
]
LIMIT = 0x110000
BLOCK = 128

CATEGORIES = [
    "Cc", "Cf", "Cn", "Co", "Cs", "Ll", "Lm", "Lo", "Lt", "Lu", "Mc", "Me", "Mn", "Nd", "Nl", "No",
    "Pc", "Pd", "Pe", "Pf", "Pi", "Po", "Ps", "Sc", "Sk", "Sm", "So", "Zl", "Zp", "Zs",
]
GROUPS = "CLMNPSZ"
BREAKS = [
    "CR", "LF", "Control", "Extend", "Prepend", "SpacingMark", "L", "V", "T", "LV", "LVT",
    "Regional_Indicator", "Other", "ZWJ", "Extended_Pictographic",
]
# Properties of Unicode that are not in the set a pattern can name.
WITHOUT = {
    "Composition_Exclusion", "Changes_When_NFKC_Casefolded", "Expands_On_NFC", "Expands_On_NFD", "Expands_On_NFKC",
    "Expands_On_NFKD", "Full_Composition_Exclusion", "Hyphen", "Other_Alphabetic", "Other_Default_Ignorable_Code_Point",
    "Other_Grapheme_Extend", "Other_ID_Continue", "Other_ID_Start", "Other_Lowercase", "Other_Math", "Other_Uppercase",
}
# What a name stands for besides a script, a category, a class or a property.
KINDS = ["Any", "Cased", "Group", "Category", "Script", "Extensions", "Alnum", "Space", "Word", "Ucnc", "Bidi", "Flag"]


def find(directories):
    paths = {}
    for name in FILES:
        for directory in directories:
            path = os.path.join(directory, name)
            if os.path.exists(path):
                paths[name] = path
                break
        else:
            sys.exit("%s is in none of the directories" % name)
    return paths


def rows(path):
    """The fields of every line that is not only a comment."""
    with open(path, encoding="utf-8") as file:
        for line in file:
            line = line.split("#", 1)[0].strip()
            if line:
                yield [field.strip() for field in line.split(";")]


def check_version(path):
    with open(path, encoding="utf-8") as file:
        head = file.readline() + file.readline() + file.readline()
    name = os.path.basename(path)
    if name == "UnicodeData.txt":
        return
    if name == "emoji-data.txt":
        with open(path, encoding="utf-8") as file:
            head = "".join(file.readline() for _ in range(12))
        if "16.0" not in head:
            sys.exit("%s is not of version %s" % (path, VERSION))
        return
    if "-%s.txt" % VERSION not in head:
        sys.exit("%s is not of version %s" % (path, VERSION))


def span(text):
    first, _, last = text.partition("..")
    return range(int(first, 16), int(last or first, 16) + 1)


def folded(name):
    """How a pattern may spell a name: without blanks, hyphens and underscores, in lower case."""
    return re.sub(r"[-_ ]", "", name).lower()


def categories(path):
    out = ["Cn"] * LIMIT
    first = None
    for fields in rows(path):
        c = int(fields[0], 16)
        if fields[1].endswith(", First>"):
            first = c
            continue
        for d in range(first if first is not None else c, c + 1):
            out[d] = fields[2]
        first = None
    return out


def cases(path):
    """The other case of each character, and the sets of more than two that are the same without case."""
    delta = [0] * LIMIT
    group = {}
    for fields in rows(path):
        if fields[1] not in "CS" or " " in fields[2]:
            continue
        c, to = int(fields[0], 16), int(fields[2], 16)
        delta[c] = to - c
        members = group.setdefault(to, {to})
        members.add(c)
    for to, members in group.items():
        # The lowest of several is the other case of what they fold to.
        delta[to] = min(members - {to}) - to
        # The long s and the sign for kelvin fold to ASCII, but are no other case of it. Only the sets have them.
        for c in members:
            if c >= 128 and c + delta[c] < 128:
                delta[c] = 0
    sets = sorted(sorted(members) for members in group.values() if len(members) > 2)
    return delta, sets


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    paths = find(sys.argv[1:])
    for path in paths.values():
        check_version(path)

    category = categories(paths["UnicodeData.txt"])
    delta, sets = cases(paths["CaseFolding.txt"])

    long_of, script_names, bidi_names = {}, {}, {}
    for fields in rows(paths["PropertyValueAliases.txt"]):
        if fields[0] == "sc":
            script_names[fields[2]] = fields[1:]
            for name in fields[1:]:
                long_of[name] = fields[2]
        elif fields[0] == "bc":
            bidi_names[fields[2]] = fields[1]
    script_of = ["Unknown"] * LIMIT
    for fields in rows(paths["Scripts.txt"]):
        for c in span(fields[0]):
            script_of[c] = fields[1]
    extension_of = [()] * LIMIT
    for fields in rows(paths["ScriptExtensions.txt"]):
        those = tuple(sorted(long_of[name] for name in fields[1].split()))
        for c in span(fields[0]):
            extension_of[c] = those
    used = set(script_of)
    in_extensions = {name for those in extension_of for name in those}
    # Those that occur in extensions come first, so that a set of scripts is a small number of words.
    scripts = sorted(in_extensions) + sorted(used - in_extensions)
    script_number = {name: i for i, name in enumerate(scripts)}

    bidi_classes = sorted(bidi_names.values())
    bidi_of = ["L"] * LIMIT
    # The defaults for unassigned characters are in comments of their own form.
    with open(paths["DerivedBidiClass.txt"], encoding="utf-8") as file:
        for line in file:
            match = re.match(r"# @missing: ([0-9A-F]+)\.\.([0-9A-F]+); (\w+)", line)
            if match:
                name = bidi_names[match.group(3)]
                for c in range(int(match.group(1), 16), int(match.group(2), 16) + 1):
                    bidi_of[c] = name
    for fields in rows(paths["DerivedBidiClass.txt"]):
        for c in span(fields[0]):
            bidi_of[c] = fields[1]

    flags_of = [()] * LIMIT
    collected = {}
    for name in ["PropList.txt", "DerivedCoreProperties.txt", "emoji-data.txt"]:
        for fields in rows(paths[name]):
            if fields[1] not in WITHOUT:
                collected.setdefault(fields[1], set()).update(span(fields[0]))
    # Not what Unicode calls mirrored, but only those that have a partner to be replaced with.
    collected["Bidi_Mirrored"] = {int(fields[0], 16) for fields in rows(paths["BidiMirroring.txt"])}
    collected["ASCII"] = set(range(128))
    flags = sorted(collected)
    for i, name in enumerate(flags):
        for c in collected[name]:
            flags_of[c] += (i,)

    break_of = ["Other"] * LIMIT
    for c in collected["Extended_Pictographic"]:
        break_of[c] = "Extended_Pictographic"
    for fields in rows(paths["GraphemeBreakProperty.txt"]):
        for c in span(fields[0]):
            break_of[c] = fields[1]

    # The sets of characters, each ended by a value above all characters. Zero stands for no set.
    caseless, caseless_at = [LIMIT], {}
    for members in sets:
        for c in members:
            caseless_at[c] = len(caseless)
        caseless += members + [LIMIT]
    turkish = len(caseless)
    caseless += [0x69, 0x130, LIMIT, 0x49, 0x131, LIMIT]

    def number_of(table, key):
        return table.setdefault(key, len(table))

    extension_sets, flag_sets, records, blocks = {(): 0}, {(): 0}, {}, {}
    stage1, stage2 = [], []
    for start in range(0, LIMIT, BLOCK):
        block = []
        for c in range(start, start + BLOCK):
            block.append(number_of(records, (
                script_number[script_of[c]], CATEGORIES.index(category[c]), BREAKS.index(break_of[c]), caseless_at.get(c, 0),
                delta[c], number_of(extension_sets, extension_of[c]), bidi_classes.index(bidi_of[c]), number_of(flag_sets, flags_of[c]),
            )))
        block = tuple(block)
        if block not in blocks:
            blocks[block] = len(blocks)
            stage2 += block
        stage1.append(blocks[block])

    names = {}

    def name_it(name, kind, value):
        key = folded(name)
        if names.setdefault(key, (KINDS.index(kind), value)) != (KINDS.index(kind), value):
            sys.exit("two meanings for %s" % key)

    for i, name in enumerate(CATEGORIES):
        name_it(name, "Category", i)
    for i, name in enumerate(GROUPS):
        name_it(name, "Group", i)
    for name, kind in [("Any", "Any"), ("L&", "Cased"), ("LC", "Cased"), ("Xan", "Alnum"), ("Xsp", "Space"), ("Xps", "Space"),
                       ("Xwd", "Word"), ("Xuc", "Ucnc")]:
        name_it(name, kind, 0)
    for name in scripts:
        for alias in script_names[name]:
            name_it(alias, "Extensions", script_number[name])
    for i, name in enumerate(bidi_classes):
        name_it("bidi" + name, "Bidi", i)
    for fields in rows(paths["PropertyAliases.txt"]):
        if fields[1] in flags:
            for alias in fields:
                name_it(alias, "Flag", flags.index(fields[1]))
    for name in ["ASCII", "InCB"]:
        name_it(name, "Flag", flags.index(name))

    nines = [c for c in range(LIMIT) if category[c] == "Nd" and digit_value(paths, c) == 9]

    out = []

    def table(comment, name, kind, values):
        out.append("\n/// %s" % comment)
        out.append("priv const %s: [%s; %d] = [" % (name, kind, len(values)))
        line = "   "
        for value in values:
            piece = " %s," % value
            if len(line) + len(piece) > 120:
                out.append(line)
                line = "   "
            line += piece
        out.append(line)
        out.append("]")

    def words(those, count):
        bits = sum(1 << i for i in those)
        return ["0x%x" % (bits >> 64 * i & (1 << 64) - 1) for i in range(count)]

    out.append("/// Properties of characters, from the Unicode Character Database %s." % VERSION)
    out.append("///")
    out.append("/// Written by `scripts/regex_tables.py`, which says where the data comes from. Do not edit. The functions")
    out.append("/// that read these tables are in `unicode.blood`.")
    out.append("namespace regex")
    out.append("")
    for name, value in [
        ("SCRIPT_UNKNOWN", script_number["Unknown"]), ("SCRIPT_COMMON", script_number["Common"]),
        ("SCRIPT_INHERITED", script_number["Inherited"]), ("SCRIPT_HAN", script_number["Han"]),
        ("SCRIPT_HIRAGANA", script_number["Hiragana"]), ("SCRIPT_KATAKANA", script_number["Katakana"]),
        ("SCRIPT_BOPOMOFO", script_number["Bopomofo"]), ("SCRIPT_HANGUL", script_number["Hangul"]),
    ]:
        out.append("priv const %s: u8 = %d" % (name, value))
    out.append("/// Where the set of the Turkish dotted i is. That of the dotless one is three behind it.")
    out.append("priv const CASE_SETS_TURKISH: u64 = %d" % turkish)

    order = sorted(records, key=records.get)
    table("The block of 128 characters that a character is in.", "BLOCK_OF", "u16", stage1)
    table("For each character of each different block, its row in the tables below.", "ROW_OF", "u16", stage2)
    table("The script.", "ROW_SCRIPT", "u8", [r[0] for r in order])
    table("The general category, in alphabetical order.", "ROW_CATEGORY", "u8", [r[1] for r in order])
    table("The grapheme break property.", "ROW_BREAK", "u8", [r[2] for r in order])
    table("Where the set of characters that are the same without case starts in `CASE_SETS`, or 0.", "ROW_CASELESS", "u8",
          [r[3] for r in order])
    table("What to add for the other case.", "ROW_OTHER", "i32", [r[4] for r in order])
    table("The row of the set of script extensions.", "ROW_EXTENSIONS", "u8", [r[5] for r in order])
    table("The class for text in both directions.", "ROW_BIDI", "u8", [r[6] for r in order])
    table("The row of the set of properties that are true or false.", "ROW_FLAGS", "u8", [r[7] for r in order])
    table("Sets of more than two characters that are the same without case, in ascending order.", "CASE_SETS", "u32",
          ["0x%x" % c for c in caseless])
    table("The nine of every set of decimal digits.", "NINES", "u32", ["0x%x" % c for c in nines])
    if len(in_extensions) > 128 or len(flags) > 64:
        sys.exit("the sets need more words")
    table("Sets of scripts, two words each.", "EXTENSIONS", "u64",
          [w for those in extension_sets for w in words([script_number[n] for n in those], 2)])
    table("Sets of properties, one word each.", "FLAGS", "u64", [w for those in flag_sets for w in words(those, 1)])
    listed = sorted(names.items())
    table("The names a pattern can use, sorted, as it may spell them after folding.", "PROPERTY_NAMES", "str",
          ['"%s"' % name for name, _ in listed])
    table("What each name asks for, one of the `ASK_` constants.", "PROPERTY_KINDS", "u8", [kind for _, (kind, _) in listed])
    table("And with which value.", "PROPERTY_VALUES", "u8", [value for _, (_, value) in listed])
    print("\n".join(out))
    sys.stderr.write("%d blocks, %d rows, %d sets of extensions, %d sets of properties, %d names\n"
                     % (len(blocks), len(records), len(extension_sets), len(flag_sets), len(names)))


DIGITS = {}


def digit_value(paths, c):
    if not DIGITS:
        for fields in rows(paths["UnicodeData.txt"]):
            if fields[6]:
                DIGITS[int(fields[0], 16)] = int(fields[6])
    return DIGITS.get(c)


if __name__ == "__main__":
    main()
