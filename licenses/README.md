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

**When PrusaSlicer's version moves:** search the core's libraries again for "copyright", "credits",
"adapted", "ported", "copied", "taken", "borrowed" and "derived from", and compare the bundled
libraries' notices with these. Search inside the dependencies too, in every file that is compiled:
`ninja -t deps` in the build folders lists those. A notice that stands only in such a file, or a
copyright holder that no text in the package's `share/licenses/` names, needs a file here.
