# SPDX-License-Identifier: AGPL-3.0-only
"""Tests of the comparison in convert.py: python3 tools/creality/test_convert.py"""
import pathlib
import sys
import unittest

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


if __name__ == "__main__":
    unittest.main()
