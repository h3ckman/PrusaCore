# SPDX-License-Identifier: AGPL-3.0-only
"""Tests of check_holders.py: python3 tools/test_check_holders.py"""
import pathlib
import re
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import check_holders

MIT = "Permission is hereby granted, free of charge, to any person obtaining a copy"
BOOST = "Distributed under the Boost Software License, Version 1.0."


def named(text):
    return check_holders.notices(text)[0]


class Notices(unittest.TestCase):
    def test_the_ways_to_write_a_notice(self):
        for text, holder in {
            "// Copyright (c) 2016 Tino Reichardt": "tino reichardt",
            "/* Copyright 2016 Martin Raiber\n * All Rights Reserved. */": "martin raiber",
            "* (C) Copyright Paul Moore 1999. Permission to copy, use, modify": "paul moore",
            "# SPDX-FileCopyrightText: 2016 - 2021 Evan Nemerson <evan@nemerson.com>": "evan nemerson",
            "// Copyright © 2018 Björn Hoehrmann": "bjorn hoehrmann",
            "/*\n * Copyright (c) 1994\n * Hewlett-Packard Company\n */": "hewlett packard company",
            '#define TEXT "Copyright (C) 1999 Ken Murchison\\n" \\': "ken murchison",
            "* Copyright (C) 2009-2011 Nokia Corporation and/or its subsidiary(-ies).": "nokia corporation",
            "// original source Copyright Björn Fahller 2015, Boost Software License": "bjorn fahller",
        }.items():
            self.assertEqual([name for name, _ in named(text)], [holder], text)

    def test_every_holder_in_a_list_counts(self):
        text = "  Copyright (c) 2014, 2017, Randolph Voorhies, Shane Grant, Juan Pedro\n  Bolivar Puente. All rights reserved."
        self.assertEqual([name for name, _ in named(text)][:2], ["randolph voorhies", "shane grant"])
        self.assertIn("juan pedro bolivar puente", [name for name, _ in named(text)])

    def test_the_word_alone_is_no_notice(self):
        for text in ("the above copyright notice", "COPYRIGHT HOLDERS AND CONTRIBUTORS", "f(c) = 1", "png_get_copyright PNG_get", "no copyright is claimed"):
            self.assertEqual(named(text), [], text)

    def test_a_notice_goes_with_the_terms_below_it(self):
        text = f"// Copyright 2001 Ann Early\n// {BOOST}\n// Based on code with this notice:\n// Copyright 1999 Bob Late\n// {MIT}\n"
        self.assertEqual(named(text), [("ann early", "Boost"), ("bob late", "MIT")])

    def test_code_is_no_term(self):
        self.assertEqual(check_holders.notices("class View : public Domain::Config { int cc0 = 1; };")[1], {})

    def test_the_advertising_clause_is_a_term_of_its_own(self):
        text = "Redistribution and use in source and binary forms\n3. All advertising materials mentioning features"
        self.assertEqual(set(check_holders.notices(text)[1]), {"BSD", "advertising"})

    def test_terms_that_run_over_a_line_are_found(self):
        self.assertIn("Apple", check_holders.notices("/*\n * as defined in the Apple Public\n * Source License Version 2.0\n */")[1])


class Check(unittest.TestCase):
    def check(self, source, texts, entries=(), library="Fake"):
        with tempfile.TemporaryDirectory() as folder:
            file, licenses = pathlib.Path(folder, "code.h"), pathlib.Path(folder, "licenses")
            file.write_text(source)
            for name, text in texts.items():
                path = licenses / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text)
            missing, unused, _ = check_holders.check({file: library}, licenses, list(entries))
            return [finding for _, finding in missing], unused

    def test_a_holder_that_the_librarys_text_names_passes(self):
        self.assertEqual(self.check(f"// Copyright 2016 Ann Early\n// {MIT}", {"Fake/LICENSE": f"Copyright 2016 Ann Early\n{MIT}"}), ([], []))

    def test_the_text_of_another_library_does_not_count(self):
        missing, _ = self.check("// Copyright (C) 2001 Intel Corporation", {"Fake/LICENSE": MIT, "TBB/LICENSE": "Copyright (c) 2005 Intel Corporation"})
        self.assertEqual(missing, ["intel corporation (no terms)"])

    def test_a_part_of_the_library_counts(self):
        self.assertEqual(self.check("// Copyright 2016 Ann Early", {"Fake/LICENSE": MIT, "fake-parts.txt": "Copyright 2016 Ann Early"}), ([], []))

    def test_boosts_license_asks_for_nothing_with_a_library(self):
        self.assertEqual(self.check(f"// Copyright 2001 Ann Early\n// {BOOST}", {"Fake/LICENSE": BOOST}), ([], []))

    def test_other_terms_than_the_text_has_are_found_without_a_holder(self):
        missing, _ = self.check("// This file is dual licensed under the MIT and the University of Illinois Open\n// Source Licenses.", {"Fake/LICENSE": BOOST})
        self.assertEqual(missing, ["terms: Illinois"])

    def test_forbidden_terms_are_found_even_when_a_text_has_them(self):
        apple = "the Apple Public Source License Version 2.0"
        self.assertEqual(self.check(f"// {apple}", {"Fake/LICENSE": apple})[0], ["terms: Apple"])
        self.assertEqual(self.check("// do not sell the software", {"Fake/LICENSE": "do not sell"})[0], ["terms: no selling"])

    def test_the_list_covers_a_finding_and_must_not_hold_more(self):
        entry = ("Fake", "ann early (no terms)", "*/code.h", "a reason")
        old = ("Fake", "bob late (no terms)", "*", "a reason")
        self.assertEqual(self.check("// Copyright 2016 Ann Early", {"Fake/LICENSE": MIT}, [entry, old]), ([], [old]))

    def test_a_page_that_our_code_was_taken_from_has_to_be_named(self):
        source = "// Ported from this page: https://example.com/clip.html\n"
        self.assertEqual(self.check(source, {"prusaslicer-web.txt": "nothing"}, library="PrusaSlicer")[0], ["from: https://example.com/clip.html"])
        self.assertEqual(self.check(source, {"prusaslicer-web.txt": "https://example.com/clip.html"}, library="PrusaSlicer")[0], [])


class Slices(unittest.TestCase):
    def test_an_entry_that_one_slice_needs_is_in_use(self):
        entry, old = ("Fake", "ann early (no terms)", "*", "a reason"), ("Fake", "bob late (no terms)", "*", "a reason")
        with tempfile.TemporaryDirectory() as folder:
            slices = []
            for name, text in {"mac": "// Copyright 2016 Ann Early", "ios": "int answer;"}.items():
                (pathlib.Path(folder, name, "package", "share", "licenses")).mkdir(parents=True)
                pathlib.Path(folder, name, "code.h").write_text(text)
                slices.append(pathlib.Path(folder, name))
            read = lambda folder: {folder / "code.h": "Fake"}
            with mock.patch.object(check_holders, "files_read", read), mock.patch("builtins.print") as said:
                with mock.patch.object(check_holders, "read_list", lambda path: [entry]):
                    check_holders.main(slices)
                with mock.patch.object(check_holders, "read_list", lambda path: [entry, old]), self.assertRaises(SystemExit):
                    check_holders.main(slices)
        errors = [call.args[0] for call in said.call_args_list if call.args[0].startswith("error")]
        self.assertEqual(len(errors), 1)
        self.assertIn("bob late", errors[0])


class List(unittest.TestCase):
    def test_every_entry_has_a_reason(self):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder, "holders.txt")
            path.write_text("# comment\nFake | ann early | *\n")
            with self.assertRaisesRegex(SystemExit, "holders.txt:2"):
                check_holders.read_list(path)
        self.assertTrue(check_holders.read_list(check_holders.LIST))

    def test_a_text_that_a_reason_points_to_names_the_file(self):
        texts = check_holders.LIST.parent.parent / "licenses"
        for entry in check_holders.read_list(check_holders.LIST):
            text = re.match(r"Named in (\S+\.txt)", entry[3])
            if text:
                self.assertIn(pathlib.Path(entry[2]).name, (texts / text[1]).read_text(), entry)


if __name__ == "__main__":
    unittest.main()
