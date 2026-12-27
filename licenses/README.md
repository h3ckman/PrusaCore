# Licenses packed with the slicing core

`cmake --install` copies these texts into the package's `share/licenses/`:

- **`<library>.txt`:** a library in `bundled_deps/` whose folder has no license file. The text is
  the notice in its own source, and the first line names the file.
- **`prusaslicer-<whose>.txt`:** other people's code inside PrusaSlicer's own files. The first
  lines say whose it is and where.
- **`<dependency>-<part>.txt`:** a part of a dependency under terms of its own, which the dependency's
  license files don't hold. The first lines name the part's files. `<dependency>-parts.txt` holds
  several such parts.

PrusaSlicer's own `LICENSE` and `AUTHORS.md` and the licenses of agg and miniz come from their
place in the source. The dependencies' come from their own sources, by the list in
[`tools/collect_licenses.sh`](../tools/collect_licenses.sh). That script fails when a text is
missing, and [`build_core.sh`](../build_core.sh) runs it on every package.

**When PrusaSlicer's version moves, or a dependency's:** build every slice, then run

    python3 tools/check_holders.py <build root>/arm64 <build root>/device <build root>/simulator

It reads every file that the compilers read, and names each copyright holder and each kind of terms
that no text in the package has. Either add the notice here, or a line with the reason to
[`tools/holders.txt`](../tools/holders.txt). It needs the build folder, so it doesn't run on GitHub.

It can't see everything. Search the core's libraries for "credits", "adapted", "ported", "copied",
"taken", "borrowed" and "derived from" too, and compare the bundled libraries' notices with these.
