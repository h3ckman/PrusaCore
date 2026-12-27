#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Finds the notices in the source that no license text in a package holds.

    python3 tools/check_holders.py <build root>/arm64 <build root>/device <build root>/simulator

The arguments are the slices that build_core.sh made, each with its package, its sources and
Ninja's logs still there. Run it when a version moves, or when a dependency or one of licenses/
changes.

It reads every file that a compiler read (ninja -t deps; all of GMP's and MPFR's sources) and
looks for three things:
- who holds a copyright. The texts of that library have to name them, unless the notice is under
  one of KEPT_IN_SOURCE.
- which terms a file states. The texts of that library have to hold the same kind. FORBIDDEN
  ones stop it.
- where the code in this repo was taken from ("ported from", "based on"). A text has to name the page.

What it finds beyond that has to be on the list in holders.txt beside it, with a reason. An entry
that none of the slices needs any more is an error too.
"""
import fnmatch
import pathlib
import re
import subprocess
import sys
import unicodedata
from collections import defaultdict

PROJECT = pathlib.Path(__file__).resolve().parents[1]
LIST = pathlib.Path(__file__).with_name("holders.txt")

# These ask for the notice in the source, and nothing with a compiled library. The package's
# headers are source, and they keep theirs.
KEPT_IN_SOURCE = {"Boost", "MPL", "GPL"}
FORBIDDEN = {"Apple", "no selling"}
# What the core builds from this repo. The dependencies answer for the pages that they took code from.
OWN_CODE = {"PrusaSlicer"} | {folder.name for folder in (PROJECT / "bundled_deps").iterdir()}
# In the order of the search: the first that matches at a place counts.
TERMS = {
    "Apple": r"Apple Public Source Licen[sc]e|\bAPSL\b",
    "no selling": r"do not sell|non-?commercial (?:use|purposes?) only|not for commercial use",
    "Boost": r"Boost Software Licen[sc]e|LICENSE_1_0|BSL-1\.0",
    "MPL": r"Mozilla Public Licen[sc]e|\bMPL[- ]?v?2",
    "GPL": r"General Public Licen[sc]e|\b[AL]?GPL(?:v?\d|[- ]\d|\b)",
    "Apache": r"Apache Licen[sc]e|Apache-2\.0|Apache 2\.0",
    "Illinois": r"University of Illinois(?:/| Open|\S* Open)|\bNCSA\b",
    "CC0": r"(?-i:\bCC0\b)",
    "Creative Commons": r"Creative Commons|\bCC[- ]BY",
    "MIT": r"Permission is hereby granted, free of charge|\bMIT(?:/X11)? Licen[sc]e|Identifier: MIT|\bMIT/X11",
    "BSD": r"Redistribution and use in source and binary|\bBSD(?:[- ](?:style|[234]|licen)|\))|(?:new|modified|under(?: the)?) BSD\b",
    "advertising": r"All advertising materials mentioning",
    "zlib": r"This notice may not be removed or altered|zlib/libpng licen[sc]e|\bzlib licen[sc]e",
    "permission": r"Permi(?:ss|t)ion (?:to|is (?:hereby )?granted)|freely (?:use|distribute|granted)|granted a perpetual",
    "public domain": r"public[- ]domain\b(?!::)",
}
TERM = re.compile("|".join(f"(?P<t{at}>{pattern})" for at, pattern in enumerate(TERMS.values())), re.I)
STATEMENT = re.compile(
    r"SPDX-FileCopyrightText:|(?:\(c\)|©)\s*copyright|\bcopyrights?\s*(?:\(c\)|©|:)|\bcopyright(?=\s+(?:by\b|[12]\d{3}|(?-i:[A-Z])))"
    r"|\(c\)(?=\s*(?:by\b|[12]\d{3}|(?-i:[A-Z][a-z]+ [A-Z])))|©", re.I)
# "Copyright" in the terms themselves, or in code.
NOT_A_STATEMENT = re.compile(
    r"\W*(?:holders?|owners?|notices?|laws?|licen[sc]e|and|or|in|the|to|to use|statement|information|infringement|"
    r"interest|is|as|claim\w*|conditions|terms|file|status|assignment|disclaimer|act|treat\w*|message)\b", re.I)
ORIGIN = re.compile(
    r"\b(?:ported|adapted|borrowed|taken|copied|stolen|derived|lifted|extracted|converted|translated|based|inspired)"
    r" (?:\w+ )?(?:from|on|by)\b[^.]{0,60}?(https?://[^\s)>\"',]+)", re.I)
# Where a holder's name ends when the terms follow in the same line.
END = re.compile(
    r"\ball rights? reserved|\bpermi\w+ (?:to|is)|\bdistributed under|\bdistributed? |\buse, modif|\bsubject to|\blicen[sc]ed|\breleased"
    r"|\bsee (?:the|accomp|http)|\bthis (?:file|code|software|work|library|source|program|material)|\bthe use|\bsome rights|\bcontributed"
    r"|\bunder (?:the|an?) |\bpart of\b|\bportions?\b|\bfor (?:more|conditions|terms)|\bmodified\b|\bpublished\b|\bwritten\b|\bmodif", re.I)
SPLIT = re.compile(r"[,;/|&]| and(?= |/)| for | und |\bon behalf of\b|\s-\s| -- ")
# Words that say where or what a holder is.
SMALL = set(
    "inc llc ltd gmbh corp co corporation sarl s a r l company incorporated limited org com net the by author authors others et al jr "
    "contributors its affiliates affiliate present current portions of year years many or subsidiary subsidiaries ies beijing california".split())


def plain(text):
    """Lower case letters and digits, without accents and marks."""
    text = unicodedata.normalize("NFKD", text.replace("ø", "o").replace("ł", "l"))
    text = "".join(each for each in text if not unicodedata.combining(each))
    return " ".join(re.findall(r"[a-z0-9]+", text.lower()))


def without_marks(text):
    """The text with the marks of a comment gone and every line's end kept as a line's end."""
    return re.sub(r"(?m)^[ \t]*(?:/\*+|\*+/?|//+[!/]*|#+|;+|dnl\b|--+|\|+)?[ \t]*|[ \t]*\**/?[ \t\r]*$", "", text)


def holders(text, start):
    """The names in the statement that ends its first words at start."""
    lines = text[start:start + 400].split("\n")
    said = lines.pop(0)
    # "Copyright (c) 1994" and the name on the next line, a list that goes on, or a name in two lines.
    while lines and lines[0] and (
        not re.search("[A-Za-z]{3}", re.sub("(?i)present", "", said))
        or re.search(r"(?:,|&|\band)\s*$", said)
        or (not END.search(said) and re.match(r"[^.\n]{0,60}\. all rights", lines[0], re.I))
    ):
        following = lines.pop(0)
        if STATEMENT.search(following) or TERM.match(following):
            break
        said += " " + following
    said = re.sub(r"\\+n?\b|[\"\\].*$", " , ", said)  # in a string of the program
    said = re.sub(r"https?://\S+|<[^>]*>|\S+@\S+|\S+ (?:at|AT|\[at\]) \S+(?: (?:dot|DOT) \w+)+|\([^)]*\)|[({].*$", " , ", said)
    for pattern in (END, TERM):
        if stop := pattern.search(said):
            said = said[:stop.start()]
    said = re.sub(r"(?i)\(c\)|©|copyright|[12]\d{3}\s*(?:-+|–|to|\.\.+)\s*(?:present|now|\d+)|\b[12]\d{3}\b|\bpresent\b", " , ", said)
    names = []
    for part in SPLIT.split(said):
        name = plain(part)
        if len(name) >= 4 and re.search("[a-z]{3}", name) and not set(name.split()) <= SMALL:
            names.append(re.sub(r"^(?:by|the|for) ", "", name))
    return names


def notices(text):
    """[(holder, kind of terms or None)], {kind: a line of it} and [page that code came from]."""
    text = without_marks(text)
    # Terms may run over a line's end.
    flat = text.replace("\n", " ")
    terms = [(match.start(), list(TERMS)[int(match.lastgroup[1:])]) for match in TERM.finditer(flat)]
    kinds = {}
    for place, kind in terms:
        kinds.setdefault(kind, " ".join(flat[max(0, place - 40):place + 80].split()))
    found = []
    for match in STATEMENT.finditer(text):
        if NOT_A_STATEMENT.match(text, match.end()):
            continue
        # The terms that follow it are its own, else the ones above it.
        kind = next((kind for place, kind in terms if place >= match.start()), terms[-1][1] if terms else None)
        found += [(name, kind) for name in holders(text, match.end())]
    return found, kinds, [page.rstrip(".") for page in ORIGIN.findall(flat)]


def files_read(slice_folder):
    """{file: library} for every file that a compiler read, but for the system's own."""
    deps = slice_folder / "deps"
    prefix = deps / "destdir" / "usr" / "local"
    installed, files = {}, {}
    builds = {folder.name: folder for folder in (deps / "builds").iterdir() if (folder / "build.ninja").exists()}
    for name, folder in builds.items():
        if (manifest := folder / "install_manifest.txt").exists():
            installed.update((pathlib.Path(line).resolve(), name) for line in manifest.read_text().splitlines())
    for name in ("GMP", "MPFR"):
        source = deps / f"dep_{name}-prefix" / "src" / f"dep_{name}"
        if not source.exists():
            raise SystemExit(f"error: no source of {name} in {source}")
        for path in source.rglob("*"):
            unused = {"tests", "doc", "demos", "tune", "examples", "tools"} & set(path.relative_to(source).parts[:-1])
            if path.suffix in (".c", ".h", ".asm", ".s", ".cc") and path.is_file() and not unused:
                files[path] = name
        for header in ("gmp", "mpfr", "mpf2mpfr"):
            if header.startswith("gmp") == (name == "GMP"):
                installed.update((path.resolve(), name) for path in (prefix / "include").glob(f"{header}*.h"))

    for name, folder in {**builds, "core": slice_folder / "core"}.items():
        log = subprocess.run(["ninja", "-C", folder, "-t", "deps"], capture_output=True, text=True, errors="replace", check=True).stdout
        for line in set(each.strip() for each in log.splitlines() if each.startswith("    ")):
            path = (folder / line).resolve()
            if path in files or not path.exists() or ".sdk" in line or ".xctoolchain" in line:
                continue
            if match := re.match(rf"{re.escape(str(deps.resolve()))}/(?:dep_(\w+)-prefix|builds/(\w+))/", f"{path}"):
                files[path] = match[1] or match[2]
            elif path.is_relative_to(prefix.resolve()):
                if path not in installed:
                    raise SystemExit(f"error: no dependency says that it installed {path}")
                files[path] = installed[path]
            elif path.is_relative_to(PROJECT / "bundled_deps"):
                files[path] = path.relative_to(PROJECT / "bundled_deps").parts[0]
            elif path.is_relative_to(PROJECT) or path.is_relative_to(slice_folder.resolve()):
                files[path] = "PrusaSlicer"
            else:
                raise SystemExit(f"error: {name} read a file that is in no source: {path}")
    return files


def texts_of(library, licenses):
    """What the package's texts say about one library: its folder, and the files that start with its name."""
    wanted = {"JPEG": "libjpegturbo"}.get(library, plain(library).replace(" ", ""))
    said = ""
    for path in sorted(licenses.rglob("*")):
        top = path.relative_to(licenses).parts[0]
        own = top == library or re.sub("[^a-z0-9]", "", top.removesuffix(".txt").lower()).startswith(wanted)
        if path.is_file() and own:
            said += path.read_text(errors="replace") + "\n"
    return said


def read_list(path):
    """[(library, finding, file, reason)]"""
    entries = []
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        parts = [part.strip() for part in line.split("|")]
        if len(parts) != 4 or not all(parts):
            raise SystemExit(f"error: {path.name}:{number}: not \"library | finding | file | reason\": {line}")
        entries.append(tuple(parts))
    return entries


def check(files, licenses, entries):
    """What isn't covered, as {(library, finding): [files]}, the entries that nothing used, and counts."""
    texts, missing, used = {}, defaultdict(set), set()
    counts = defaultdict(set)

    def report(library, finding, path):
        for entry in entries:
            if entry[0] in (library, "*") and fnmatch.fnmatchcase(finding, entry[1]) and fnmatch.fnmatchcase(str(path), entry[2]):
                used.add(entry)
                counts["on the list"].add((library, finding))
                return
        missing[library, finding].add(path)

    for path, library in sorted(files.items()):
        if library not in texts:
            said = texts_of(library, licenses)
            texts[library] = said, f" {plain(said)} ", set(notices(said)[1])
        said, words, kinds_said = texts[library]
        found, kinds, pages = notices(path.read_text(errors="replace"))
        for name, kind in found:
            if f" {name} " in words:
                counts["named in the texts"].add((library, name))
            elif kind in KEPT_IN_SOURCE:
                counts["under terms that the source keeps"].add((library, name))
            else:
                report(library, f"{name} ({kind or 'no terms'})", path)
        for kind in kinds:
            if kind in FORBIDDEN or kind not in kinds_said:
                report(library, f"terms: {kind}", path)
        for page in pages if library in OWN_CODE else ():
            if page not in said:
                report(library, f"from: {page}", path)
    return missing, [entry for entry in entries if entry not in used], {what: len(each) for what, each in counts.items()}


def main(slices):
    entries = read_list(LIST)
    unused, failed = set(entries), False
    for folder in slices:
        licenses = folder / "package" / "share" / "licenses"
        if not licenses.is_dir():
            raise SystemExit(f"error: no license texts in {licenses}")
        files = files_read(folder)
        missing, unused_here, counts = check(files, licenses, entries)
        unused &= set(unused_here)
        failed = failed or bool(missing)
        print(f"{folder.name}: {len(files)} files of {len(set(files.values()))} libraries")
        for what, number in sorted(counts.items()):
            print(f"  {number} holders and other findings {what}")
        for (library, finding), paths in sorted(missing.items()):
            print(f"error: {library}: {finding}: in {len(paths)} files, such as {min(paths)}", file=sys.stderr)
    for entry in sorted(unused):
        print(f"error: {LIST.name}: nothing needs this any more: {' | '.join(entry)}", file=sys.stderr)
    if failed or unused:
        raise SystemExit(1)
    print("every holder is in a text of the package or on the list")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main([pathlib.Path(folder) for folder in sys.argv[1:]])
