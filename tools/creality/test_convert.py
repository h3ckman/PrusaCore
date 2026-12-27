# SPDX-License-Identifier: AGPL-3.0-only
"""Tests of convert.py and of the profiles it made: python3 tools/creality/test_convert.py"""
import hashlib
import json
import pathlib
import re
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import convert

INI = """
[print:*common*]
layer_height = 0.3
perimeters = 3
[print:*fast*]
perimeter_speed = 60
perimeters = 2
[print:0.20 mm]
inherits = *common*; *fast*
renamed_from = "0.2"
layer_height = 0.20
"""


def report(**boxes):
    return {box: {key: {"value": value, "override": False} for key, value in items.items()} for box, items in boxes.items()}


class Flatten(unittest.TestCase):
    def test_later_parents_win_and_the_section_wins_over_both(self):
        sections = convert.read_ini(INI)
        self.assertEqual(
            convert.flatten(sections, "print", "0.20 mm"),
            {"layer_height": "0.20", "perimeters": "2", "perimeter_speed": "60"},
        )

    def test_a_missing_parent_is_an_error(self):
        with self.assertRaisesRegex(convert.Problem, "gone"):
            convert.flatten(convert.read_ini("[print:a]\ninherits = gone\n"), "print", "a")


class Compare(unittest.TestCase):
    def compare(self, source, result, dropped=None, changed=None):
        return convert.compare(source, result, dropped or {}, changed or {})

    def test_equal_values_pass_however_they_are_written(self):
        source = {
            "layer_height": "0.20", "wipe": "1", "fill_density": "15%", "bed_shape": "3x3,228x3",
            "start_gcode": "G28\\nG92 E0", "filament_colour": "#DDDDDD", "small_perimeter_speed": "25",
        }
        result = report(
            print={"layer_height": 0.2, "fill_density": {"value": 15, "is_percent": True}, "small_perimeter_speed": 25.0},
            printer={"wipe": True, "bed_shape": [[3, 3], [228, 3]], "start_gcode": "G28\nG92 E0"},
            filament={"filament_colour": "#DDDDDD"},
        )
        placed, problems = self.compare(source, result)
        self.assertEqual(problems, [])
        self.assertEqual(placed["printer"], ["bed_shape", "start_gcode", "wipe"])

    def test_a_setting_that_vanished_fails(self):
        _, problems = self.compare({"new_option": "1"}, report(print={}))
        self.assertEqual(len(problems), 1)
        self.assertIn("new_option", problems[0])

    def test_a_setting_that_vanished_as_expected_passes(self):
        _, problems = self.compare({"new_option": "1"}, report(print={}), dropped={"new_option": (None, "3.0 has none")})
        self.assertEqual(problems, [])

    def test_a_loss_that_is_only_fine_for_one_value_fails_for_others(self):
        dropped = {"top_fan_speed": ("0", "off either way")}
        self.assertEqual(self.compare({"top_fan_speed": "0"}, report(filament={}), dropped=dropped)[1], [])
        self.assertEqual(len(self.compare({"top_fan_speed": "50"}, report(filament={}), dropped=dropped)[1]), 1)

    def test_an_expected_loss_that_came_through_fails(self):
        _, problems = self.compare({"a": "1"}, report(print={"a": 1}), dropped={"a": (None, "3.0 has none")})
        self.assertEqual(len(problems), 1)

    def test_a_changed_value_fails(self):
        _, problems = self.compare({"perimeter_speed": "0"}, report(print={"perimeter_speed": 60}))
        self.assertEqual(len(problems), 1)
        self.assertIn("60", problems[0])

    def test_only_the_expected_change_passes(self):
        changed = {"perimeter_speed": ("0", 60, "3.0 has no automatic speed")}
        self.assertEqual(self.compare({"perimeter_speed": "0"}, report(print={"perimeter_speed": 60}), changed=changed)[1], [])
        self.assertEqual(len(self.compare({"perimeter_speed": "0"}, report(print={"perimeter_speed": 80}), changed=changed)[1]), 1)
        self.assertEqual(len(self.compare({"perimeter_speed": "5"}, report(print={"perimeter_speed": 60}), changed=changed)[1]), 1)

    def test_an_unset_override_of_the_filament_counts_as_lost(self):
        result = {"filament": {"retract_length": {"value": 2, "override": True, "enabled": False}}}
        self.assertEqual(len(self.compare({"filament_retract_length": "2"}, result)[1]), 1)
        result["filament"]["retract_length"]["enabled"] = True
        self.assertEqual(self.compare({"filament_retract_length": "2"}, result)[1], [])

    def test_percent_and_number_differ(self):
        _, problems = self.compare({"infill_overlap": "23%"}, report(print={"infill_overlap": {"value": 23, "is_percent": False}}))
        self.assertEqual(len(problems), 1)


class Defaults(unittest.TestCase):
    changed = {"print": {"brim_type": {"2.x": "outer_only", "3.0": "no_brim"}}, "printer": {}}

    def test_a_default_that_changed_fails_unless_it_is_listed(self):
        self.assertEqual(len(convert.changed_defaults({}, self.changed, {})), 1)
        self.assertEqual(convert.changed_defaults({}, self.changed, {"brim_type": "why"}), [])

    def test_a_setting_that_the_source_has_does_not_need_its_default(self):
        self.assertEqual(convert.changed_defaults({"brim_type": "outer_only"}, self.changed, {}), [])


class Unreadable(unittest.TestCase):
    def test_text_that_reads_as_a_number_is_found(self):
        values = {"printer_variant": "0.4", "retract_speed": 40.0, "notes": "", "printer_model": "ENDER3PRO"}
        self.assertEqual(convert.unreadable(values), ["printer_variant"])


class Exceptions(unittest.TestCase):
    def test_what_may_get_lost_only_when_it_is_off(self):
        for key, value in {"infill_only_where_needed": "0", "max_volumetric_speed": "0", "top_fan_speed": "0", "clip_multipart_objects": "1"}.items():
            lost = lambda written: convert.compare({key: written}, {"print": {}}, convert.DROPPED, {})[1]
            self.assertEqual(lost(value), [], key)
            self.assertEqual(len(lost("5")), 1, key)


# Stands in for convert_legacy_settings: a setting's first letters say where it goes.
PROGRAM = """#!/usr/bin/env python3
import json, sys
lines = [line.partition(" = ") for line in open(sys.argv[1]).read().splitlines()]
settings = {group: {} for group in ("printer", "print", "filament", "tool", "project")}
for key, _, value in lines:
    group = next((group for group in ("printer", "print", "filament") if key.startswith(group + "_x")), None)
    if group:
        settings[group][key] = {"value": value, "override": False}
SURPRISE
print(json.dumps({"settings": settings, "changed_defaults": {}}))
if len(sys.argv) > 2:
    job = json.load(open(sys.argv[2]))
    open(job["file"], "w").write(json.dumps({"id": job["id"], "condition": job["condition"], "keys": job["keys"]}))
"""


class Main(unittest.TestCase):
    """The whole of convert.py, with a small source and a stand-in for PrusaSlicer's converter."""

    def convert(self, surprise="", print_value="fast", sha256=None):
        source = "".join(
            f"[print:{name}]\nprint_x = {print_value}\n" for name in convert.PRINTS
        ) + "[filament:PLA]\nfilament_x = warm\n[filament:ABS]\nfilament_x = hot\n" + (
            f"[printer:{convert.PRINTER}]\nprinter_x = big\ndefault_print_profile = {convert.PRINTS[4]}\n"
            f"default_filament_profile = PLA\n[printer_model:{convert.MODEL}]\ndefault_materials = PLA; ABS\n"
        )
        with tempfile.TemporaryDirectory() as folder:
            ini, program = pathlib.Path(folder, "source.ini"), pathlib.Path(folder, "program")
            ini.write_text(source)
            program.write_text(PROGRAM.replace("SURPRISE", surprise))
            program.chmod(0o755)
            with mock.patch.object(convert, "SHA256", sha256 or hashlib.sha256(source.encode()).hexdigest()), mock.patch("builtins.print"):
                convert.main(ini, program, folder)
            written = pathlib.Path(folder, convert.REPO, convert.VENDOR)
            return {path.name: json.loads(path.read_text().rpartition("\n")[2]) for path in written.glob("[pf]*-*.yaml")}

    def test_it_writes_every_profile_for_this_printer_and_nozzle_only(self):
        written = self.convert()
        self.assertEqual(len(written), 1 + len(convert.PRINTS) + 2)
        self.assertEqual({profile["condition"] for profile in written.values()}, {'printer.model == "ENDER3PRO" and tool.nozzle_diameter == 0.4'})

    def test_it_stops_at_another_source(self):
        with self.assertRaisesRegex(convert.Problem, "isn't the file this was written for"):
            self.convert(sha256="0" * 64)

    def test_it_stops_at_text_that_cannot_be_read_back(self):
        with self.assertRaisesRegex(convert.Problem, "can't read back .'print_x'"):
            self.convert(print_value="0.4")

    def test_it_stops_when_a_profile_depends_on_the_others(self):
        # A blank, which compare() doesn't mind, for one of the filaments.
        surprise = 'if settings["filament"]["filament_x"]["value"] == "hot": settings["print"]["print_x"]["value"] = ["fast"]'
        with self.assertRaisesRegex(convert.Problem, "comes out differently"):
            self.convert(surprise)


def read_profile(path):
    """The id, the conditions and the values of a profile that convert.py wrote. Not a reader for all of YAML."""
    values, key = {}, None
    text = path.read_text()
    for line in text.partition("\n    values:\n")[2].splitlines():
        if re.match(" {0,4}[^ ]", line):
            break
        if match := re.fullmatch(r"      (\w+):(?: (.*))?", line):
            key = match[1]
            values[key] = match[2] if match[2] is not None else []
        elif (match := re.fullmatch(r"        - (.*)", line)) and isinstance(values[key], list):
            values[key].append(match[1])
        elif isinstance(values.get(key), str):
            values[key] += "\n" + line.strip()
    return re.search(r"^id: (.*)$", text, re.M)[1], re.findall(r"^ *- condition: (.*)$", text, re.M), values


# Settings of the fan by type of filament: lowest speed and speed for bridges in %, first layers without.
FANS = {"PLA": (100, 100, 1), "PETG": (20, 100, 3), "ABS": (0, 30, 3)}
# From SOURCE, read by hand. A wrong one can harm the printer or spoil every print.
# name: type, first layer and other layers in degrees C, the same for the bed, fan in %, mm3/s
FILAMENTS = {
    "123-3D Jupiter PLA": ("PLA", 205, 200, 60, 60, 100, 15),
    "3DJAKE ecoPLA": ("PLA", 205, 200, 60, 60, 100, 15),
    "3DJAKE ecoPLA Matt": ("PLA", 195, 195, 60, 60, 100, 15),
    "3DJAKE ecoPLA Tough": ("PLA", 215, 215, 60, 60, 100, 15),
    "AzureFilm PLA": ("PLA", 215, 210, 60, 60, 100, 15),
    "Creality PLA": ("PLA", 205, 200, 60, 60, 100, 15),
    "Devil Design PLA": ("PLA", 215, 215, 60, 60, 100, 15),
    "Devil Design PLA Galaxy": ("PLA", 225, 225, 65, 65, 100, 15),
    "Devil Design PLA Matt": ("PLA", 205, 205, 60, 60, 100, 15),
    "Extrudr PLA NX2": ("PLA", 205, 200, 60, 60, 100, 15),
    "Generic ABS": ("ABS", 245, 245, 90, 90, 0, 11),
    "Generic PETG": ("PETG", 240, 240, 70, 70, 50, 8),
    "Generic PLA": ("PLA", 210, 205, 60, 60, 100, 15),
    "Prusament PETG": ("PETG", 245, 245, 70, 70, 50, 8),
    "Prusament PLA": ("PLA", 215, 210, 60, 60, 100, 15),
    "Real Filament PLA": ("PLA", 200, 195, 60, 60, 100, 15),
    "Velleman PLA": ("PLA", 205, 200, 60, 60, 100, 15),
    "Verbatim PLA": ("PLA", 210, 205, 60, 60, 100, 15),
}
PRINTS = {
    "0.08 mm SUPERDETAIL": 0.08, "0.10 mm HIGHDETAIL": 0.10, "0.12 mm DETAIL": 0.12, "0.16 mm OPTIMAL": 0.16,
    "0.20 mm NORMAL": 0.20, "0.24 mm DRAFT": 0.24, "0.28 mm SUPERDRAFT": 0.28,
}


class FinishedFiles(unittest.TestCase):
    """The files that are packed. Whatever the converter does, these values have to be in them."""

    folder = convert.PRESETS / convert.REPO / convert.VENDOR
    condition = '((printer.model == "ENDER3PRO") and (tool.nozzle_diameter == 0.4))'

    def read(self, kind):
        found = {}
        for path in sorted(self.folder.glob(f"{kind}-*.yaml")):
            name, conditions, values = read_profile(path)
            self.assertEqual(conditions, [self.condition], path.name)
            found[name] = values
        return found

    def test_the_apps_own_resources_are_left_alone(self):
        self.assertFalse((pathlib.Path(__file__).parents[2] / "resources" / "presets" / convert.REPO).exists())

    def test_filaments(self):
        keys = (
            "first_layer_temperature", "temperature", "first_layer_bed_temperature", "bed_temperature",
            "max_fan_speed", "filament_max_volumetric_speed",
        )
        found = self.read("filament")
        self.assertEqual(
            {name: (values["filament_type"], *(float(values[key]) for key in keys)) for name, values in found.items()},
            {f"{name} @CREALITY": values for name, values in FILAMENTS.items()},
        )
        for name, values in found.items():
            self.assertEqual((float(values["filament_diameter"]), float(values["extrusion_multiplier"])), (1.75, 1), name)
            fan = tuple(float(values[key]) for key in ("min_fan_speed", "bridge_fan_speed", "disable_fan_first_layers"))
            self.assertEqual(fan, FANS[values["filament_type"]], name)

    def test_print_settings(self):
        found = self.read("print")
        self.assertEqual(
            {name: float(values["layer_height"]) for name, values in found.items()},
            {f"{name} (0.4 mm nozzle) @CREALITY": height for name, height in PRINTS.items()},
        )
        wanted = {
            "first_layer_height": 0.2, "first_layer_speed": 20, "perimeter_speed": 40, "external_perimeter_speed": 25,
            "infill_speed": 50, "travel_speed": 150, "retract_length": 5, "retract_speed": 60, "extrusion_width": 0.44,
            "bridge_speed": 25, "default_acceleration": 500, "bridge_acceleration": 250, "perimeters": 3,
        }
        for name, values in found.items():
            self.assertEqual({key: float(values[key]) for key in wanted}, wanted, name)

    def test_printer(self):
        (name, values), = self.read("printer").items()
        self.assertEqual(name, "Creality Ender-3 Pro (0.4 mm nozzle)")
        self.assertEqual(values["bed_shape"], ["3x3", "228x3", "228x228", "3x228"])
        self.assertEqual((float(values["max_print_height"]), values["gcode_flavor"]), (250, "marlin"))
        clearance = [float(values[f"extruder_clearance_{each}"]) for each in ("height", "radius")]
        self.assertEqual(clearance, [25, 55])
        limits = {
            "machine_max_feedrate_x": 500, "machine_max_feedrate_y": 500, "machine_max_feedrate_z": 10, "machine_max_feedrate_e": 60,
            "machine_max_acceleration_x": 500, "machine_max_acceleration_y": 500, "machine_max_acceleration_z": 100,
            "machine_max_acceleration_e": 5000, "machine_max_acceleration_extruding": 500,
            "machine_max_jerk_x": 8, "machine_max_jerk_y": 8, "machine_max_jerk_z": 0.4, "machine_max_jerk_e": 5,
        }
        self.assertEqual({key: [float(each) for each in values[key]] for key in limits}, {key: [each] for key, each in limits.items()})
        start = ("M140 S{first_layer_bed_temperature[0]}", "G28", "M190 S{first_layer_bed_temperature[0]}", "M109 S{first_layer_temperature[0]}")
        places = [values["start_gcode"].find(command) for command in start]
        self.assertTrue(-1 not in places and places == sorted(places), places)
        for command in ("M140 S0", "M104 S0", "M107", "M84 X Y E"):
            self.assertIn(command, values["end_gcode"])

    def test_the_vendor_has_this_printer_and_only_its_nozzle(self):
        vendor = (self.folder / "vendor.yaml").read_text()
        self.assertEqual(re.findall(r"^kind: tool\n(?:.*\n)*?id: '(.*)'$", vendor, re.M), ["0.4"])
        self.assertEqual(set(re.findall(r"nozzle_diameter:\n +default: (.*)", vendor)), {"0.4"})
        self.assertEqual(re.findall(r"^id: (ENDER.*)$", vendor, re.M), ["ENDER3PRO"])


if __name__ == "__main__":
    unittest.main()
