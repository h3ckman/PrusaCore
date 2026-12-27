#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Makes the vendor for Creality's Ender-3 Pro from PrusaSlicer's older settings.

    python3 tools/creality/convert.py <0.3.0.ini> <convert_legacy_settings> [<presets folder>]

The first argument is SOURCE below, the second the program that CMake's target of that name
builds. PrusaSlicer's own code does the conversion. It says nothing about what it can't place,
so this compares every setting that went in with what came out, and stops at any difference
that isn't listed here.
"""
import hashlib
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

COMMIT = "fbd674184d8569ccbdaf3a05d836223909a1b9b8"
SOURCE = f"https://raw.githubusercontent.com/prusa3d/PrusaSlicer-settings/{COMMIT}/live/Creality/0.3.0.ini"
SHA256 = "024cd93fa442ff9ad00c9213ebf946cd547a3c863cb7c2a15976e566b6e3b898"

# Left out: nozzles of 0.3, 0.5 and 0.6 mm; the four SPEED print settings that also fit this printer;
# and the 20 of the source's 38 filaments that it doesn't list among the printer's default materials.
PRINTER = "Creality Ender-3 Pro (0.4 mm nozzle)"
MODEL = "ENDER3PRO"
PRINTS = [
    f"{name} (0.4 mm nozzle) @CREALITY"
    for name in (
        "0.08 mm SUPERDETAIL", "0.10 mm HIGHDETAIL", "0.12 mm DETAIL", "0.16 mm OPTIMAL",
        "0.20 mm NORMAL", "0.24 mm DRAFT", "0.28 mm SUPERDRAFT",
    )
]
CONDITION = f'printer.model == "{MODEL}" and tool.nozzle_diameter == 0.4'

# Not in resources/: the app installs and loads every vendor there.
PRESETS = pathlib.Path(__file__).parent / "presets"
REPO, VENDOR, VERSION = "prusacore", "PrusaCoreCreality", "1.0.0"

# Settings that may get lost: with which value (None is any), and why that is fine.
BY_HAND = (None, "3.0 keeps it elsewhere, and this script writes it there")
TOWER = (None, "only for printing with several filaments, and this printer takes one")
NAME = (None, "a name for the profile, which has one")
DROPPED = {
    "nozzle_diameter": BY_HAND,
    "compatible_printers": BY_HAND,
    "compatible_printers_condition": BY_HAND,
    "default_print_profile": BY_HAND,
    "default_filament_profile": BY_HAND,
    "printer_settings_id": NAME,
    "print_settings_id": NAME,
    "filament_settings_id": NAME,
    "wipe_tower_x": TOWER,
    "wipe_tower_y": TOWER,
    "wipe_tower_rotation_angle": TOWER,
    "clip_multipart_objects": ("1", "3.0 has no such option"),
    "infill_only_where_needed": ("0", "3.0 has no such option, and it's off"),
    "max_print_speed": (None, "only for automatic speeds, which 3.0 doesn't have and the source doesn't use"),
    "max_volumetric_speed": ("0", "3.0 limits the flow per filament, and this sets no limit"),
    "external_fill_pattern": (None, "the reader of 2.x files skips this old name, so the default patterns apply"),
    "top_fan_speed": ("0", "nothing reads it, and only ABS has it, whose fan runs on bridges alone, at 30%"),
}
# Settings that may change: from, to, why.
CHANGED = {
    "ensure_vertical_shell_thickness": ("1", "enabled", "now a choice of three"),
    "gcode_label_objects": ("1", "octoprint", "now a choice of three"),
    "support_material": ("0", "none", "now a choice of three"),
}
# Settings that come through, and aren't written.
LEFT_OUT = {
    "printer_variant": "its text, 0.4, can't be read back; nothing uses it here, and Prusa's profiles have none",
    "extruder_colour": "the color of a tool on the screen, which 3.0 keeps with the project",
}
# Settings that the source leaves out and whose default has changed.
DEFAULTS = {
    "brim_type": "was outer_only and is no_brim; the source's brim is 0 mm wide, so neither prints one",
}


class Problem(Exception):
    pass


def read_ini(text):
    """The sections, as {(kind, name): {setting: value}}. Values stay as they are written."""
    sections, current = {}, None
    for number, line in enumerate(text.splitlines(), 1):
        line = line.strip()
        if not line or line[0] in "#;":
            continue
        if line[0] == "[" and line[-1] == "]":
            kind, _, name = line[1:-1].partition(":")
            if (kind, name) in sections:
                raise Problem(f"line {number}: a second section {line}")
            current = sections[kind, name] = {}
            continue
        key, equals, value = line.partition("=")
        if not equals or current is None:
            raise Problem(f"line {number}: not a setting: {line}")
        current[key.strip()] = value.strip()
    return sections


def flatten(sections, kind, name):
    """One profile with everything it inherits. A later parent wins, and the profile itself last."""
    if (kind, name) not in sections:
        raise Problem(f"the source has no {kind} called {name}")
    own = dict(sections[kind, name])
    flat = {}
    for parent in filter(None, (each.strip() for each in own.pop("inherits", "").split(";"))):
        flat.update(flatten(sections, kind, parent))
    own.pop("renamed_from", None)
    flat.update(own)
    return flat


def canonical(value):
    """A value from the converter, as text or a list of texts."""
    if isinstance(value, bool):
        return "1" if value else "0"
    if isinstance(value, (int, float)):
        return repr(float(value))
    if isinstance(value, dict) and set(value) == {"value", "is_percent"}:
        return repr(float(value["value"])) + ("%" if value["is_percent"] else "")
    if isinstance(value, list):
        return [canonical(each) for each in value]
    if value is None:
        return "nil"
    return str(value)


def number(text):
    """'0.20' and '0.2' are the same number, '15%' and '15' are not."""
    match = re.fullmatch(r"(-?\d+(?:\.\d*)?|-?\.\d+)(%?)", text)
    return repr(float(match[1])) + match[2] if match else text


def same(written, value):
    """Whether the source's text says the same as the converter's value."""
    value = canonical(value)
    if isinstance(value, list):
        parts = [each.strip() for each in re.split("[,;]", written)] if written else []
        points = [[number(c) for c in each.split("x")] for each in parts]
        return [number(p) for p in parts] == value or points == value
    if len(written) > 1 and written[0] == written[-1] == '"':
        written = written[1:-1]
    if number(written) == number(value):
        return True
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "r": "\r"}.get(m[1], m[1]), written) == value


def compare(source, result, dropped, changed):
    """Follows every setting of the source. Returns {group: [names in 3.0]} and what is wrong."""
    placed = {group: [] for group in result}
    problems = []
    for key, written in sorted(source.items()):
        found = []
        for group, settings in result.items():
            override = group == "filament" and key.startswith("filament_") and key not in settings
            entry = settings.get(key.removeprefix("filament_") if override else key)
            # The same name also stands among another group's overrides, which nobody set.
            if entry is None or (entry["override"] and not (override and entry["enabled"])):
                continue
            if override != entry["override"]:
                continue
            found.append((group, key.removeprefix("filament_") if override else key, entry["value"]))
        if not found:
            if key not in dropped or dropped[key][0] not in (None, written):
                problems.append(f"{key} = {written}: 3.0's converter dropped it")
            continue
        if key in dropped:
            problems.append(f"{key} = {written}: expected to be dropped, but it came through")
            continue
        for group, name, value in found:
            placed[group].append(name)
            if key in changed:
                before, after, _ = changed[key]
                if not (written == before and same(str(after), value)):
                    problems.append(f"{key} = {written}: became {value!r}, expected {before} to become {after!r}")
            elif not same(written, value):
                problems.append(f"{key} = {written}: became {value!r}")
    return {group: sorted(names) for group, names in placed.items()}, problems


def changed_defaults(source, changed, expected):
    return [
        f"{key}: the source leaves it out, and its default went from {values['2.x']!r} to {values['3.0']!r}"
        for settings in changed.values()
        for key, values in settings.items()
        if key not in source and key not in expected
    ]


def unreadable(values):
    """Text that 3.0's loader takes for a number or a yes or no. It logs that, and skips the setting."""
    pattern = r"[-+.\d][-+.\deE_]*|true|false|yes|no|on|off|null|~"
    return [key for key, value in values.items() if isinstance(value, str) and re.fullmatch(pattern, value, re.I)]


def main(ini, program, presets):
    data = pathlib.Path(ini).read_bytes()
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise Problem(f"{ini} isn't the file this was written for: {SOURCE}")
    sections = read_ini(data.decode())
    entry = sections["printer_model", MODEL]
    filaments = [name.strip() for name in entry["default_materials"].split(";")]
    printer = flatten(sections, "printer", PRINTER)
    for default, known in (("default_print_profile", PRINTS), ("default_filament_profile", filaments)):
        printer[default] = printer[default].strip('"')
        if printer[default] not in known:
            raise Problem(f"{default} is {printer[default]}, which isn't converted")

    with tempfile.TemporaryDirectory() as scratch:
        flat, job = pathlib.Path(scratch, "flat.ini"), pathlib.Path(scratch, "job.json")
        out = pathlib.Path(scratch, REPO, VENDOR)
        out.mkdir(parents=True)

        def convert(print_name, filament_name, write=None):
            settings = dict(printer)
            for kind, name in (("print", print_name), ("filament", filament_name)):
                for key, value in flatten(sections, kind, name).items():
                    if settings.setdefault(key, value) != value and not key.startswith("compatible_"):
                        raise Problem(f"{key} is in two of the profiles, with two values")
            flat.write_text("".join(f"{key} = {value}\n" for key, value in sorted(settings.items())))
            if write:
                job.write_text(json.dumps(write))
            run = subprocess.run([program, flat] + ([job] if write else []), capture_output=True, text=True)
            if run.returncode:
                raise Problem(f"{print_name}, {filament_name}: {run.stderr.strip()}")
            result = json.loads(run.stdout)
            placed, problems = compare(settings, result["settings"], DROPPED, CHANGED)
            problems += changed_defaults(settings, result["changed_defaults"], DEFAULTS)
            if problems:
                raise Problem(f"{print_name}, {filament_name}:\n  " + "\n  ".join(problems))
            return result, placed

        # A setting of one profile must not depend on which other profiles it is used with.
        groups = {"printer": {}, "print": {}, "filament": {}}
        for print_name in PRINTS:
            for filament_name in filaments:
                result, placed = convert(print_name, filament_name)
                for group, name in (("printer", PRINTER), ("print", print_name), ("filament", filament_name)):
                    values = {key: result["settings"][group][key]["value"] for key in placed[group] if key not in LEFT_OUT}
                    if unreadable(values):
                        raise Problem(f"{name}: 3.0's loader can't read back {unreadable(values)}")
                    if groups[group].setdefault(name, values) != values:
                        raise Problem(f"{name} comes out differently with {print_name} and {filament_name}")
                for group in ("tool", "project"):
                    lost = [key for key in placed[group] if key not in LEFT_OUT]
                    if lost:
                        raise Problem(f"no kind of profile holds {group}'s {lost}")

        # Without " @CREALITY", the way 3.0 shows names and Prusa's own profiles give them.
        first_print, first_filament = (printer[f"default_{kind}_profile"].partition(" @")[0] for kind in ("print", "filament"))
        jobs = [("printer", PRINTER, {"default_print": first_print})]
        jobs += [("print", name, {"default_material": first_filament}) for name in PRINTS]
        jobs += [("filament", name, {}) for name in filaments]
        for kind, name, extra in jobs:
            slug = re.sub("[^A-Za-z0-9.]+", "-", name.partition("@")[0]).strip("-")
            file = out / f"{kind}-{slug}.yaml"
            if file.exists():
                raise Problem(f"two profiles would be {file.name}")
            convert(
                name if kind == "print" else printer["default_print_profile"],
                name if kind == "filament" else printer["default_filament_profile"],
                {
                    "kind": kind, "id": name, "name": name, "condition": CONDITION, "set": extra, "file": str(file),
                    "keys": sorted(groups[kind][name]),
                    "features": {"generic": True} if kind == "filament" and name.startswith("Generic ") else {},
                },
            )
            section = f"[{kind}:{name}]"
            file.write_text(HEADER + f"# From {section}\n" + file.read_text())
        (out / "tool-none.yaml").write_text(HEADER + TOOL_YAML)
        (out / "vendor.yaml").write_text(HEADER + VENDOR_YAML)
        (out.parent / f"{VENDOR}.idx").write_text(f"min_slic3r_version = 3.0.0-beta1\n{VERSION} First version.\n")

        target = pathlib.Path(presets, REPO)
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(out.parent, target)
    print(f"{target}: 1 printer, {len(PRINTS)} print settings, {len(filaments)} filaments")


HEADER = f"""\
# SPDX-License-Identifier: AGPL-3.0-only
#
# Made by tools/creality/convert.py; change that, not this. Prusa Research's own settings, from
# {SOURCE}
"""

VENDOR_YAML = f"""\
kind: vendor
id: {VENDOR}
name: Creality (PrusaCore)
version: {VERSION}
features:
  printer:
    supports_tool_preheating:
      default: false
    multi_extruder:
      default: false
    bed_segments_x:
      default: 1
    bed_segments_y:
      default: 1
    auxiliary_travel_anchor_x:
      default: -1
    auxiliary_travel_anchor_y:
      default: -1
  tool:
    nozzle_high_flow:
      default: false
      user_editable: false
    nozzle_diameter:
      default: 0.4
      user_editable: false
  sheet:
    cold:
      default: false
      user_editable: false
  presets:
    material:
      generic:
        default: false
printer_families:
  - label: "Ender-3"
    base_model: ENDER3
    printer_configs_order:
      - ender3pro
---
kind: printer
technology: FFF
name: Creality Ender-3 Pro
id: {MODEL}
model:
  base_model: ENDER3
  model: {MODEL}
tool_count: 1
---
kind: tool
technology: FFF
id: '0.4'
name: '0.4'
condition: printer.base_model == "ENDER3"
features:
  nozzle_diameter:
    default: 0.4
---
kind: sheet
id: standard
name: Standard
type: standard
---
kind: printer_config
id: ender3pro
name: Creality Ender-3 Pro
printer: {MODEL}
legacy_printer_model: [{MODEL}]
tool_count: 1
tools:
- tool: '0.4'
sheet: standard
"""

# The source has nothing like it, but 3.0 stops at a vendor without one. Prusa's MINI has the same.
TOOL_YAML = f"""\
kind: tool_print
id: no tool
variants:
  - condition: {CONDITION}
    id: no tool values
    name: no tool
"""


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    try:
        main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) == 4 else PRESETS)
    except Problem as problem:
        sys.exit(f"error: {problem}")
