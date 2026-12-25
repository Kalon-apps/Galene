# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
COPYRIGHT = "Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM"
OLD = re.compile(r"omni|stillwm|raymarch|\bdbar", re.IGNORECASE)
ALLOWED = {
    "README.md": "says what Galene is made from, and thanks its authors",
    "docs/guide.md": "says what is different from the original",
    "SECURITY.md": "says where to report a problem of the original too",
    "docs/init-luau.md": "says where the text comes from",
    "Sources/Galene/UI/AboutSettingsPage.swift": "names the original and its authors",
    "Tests/GaleneTests/AboutSettingsPageTests.swift": "the test of that",
    "Sources/Galene/App/LaunchConflictChecker.swift": "the original is another window manager that may be running",
    "Tests/GaleneTests/LaunchConflictCheckerTests.swift": "the test of that",
    "Tests/DevToolingTests/test_old_name.py": "this list",
}


class OldNameTests(unittest.TestCase):
    def test_the_old_name_is_only_left_where_it_must_be(self) -> None:
        listed = subprocess.run(["git", "ls-files", "-z"], cwd=ROOT, check=True, capture_output=True, text=True)
        paths = [path for path in listed.stdout.split("\0") if path and (ROOT / path).is_file()]
        self.assertGreater(len(paths), 1000)
        found = [f"{path} (its own name)" for path in paths if OLD.search(path)]
        for path in paths:
            if path in ALLOWED:
                continue
            text = (ROOT / path).read_bytes().decode("utf-8", errors="ignore").replace(COPYRIGHT, "")
            found += [
                f"{path}:{number}: {line.strip()[:100]}"
                for number, line in enumerate(text.splitlines(), start=1) if OLD.search(line)
            ]
        self.assertEqual(found, [], f"{len(found)} places still have the old name")

    def test_every_exception_is_still_needed(self) -> None:
        unneeded = [path for path in ALLOWED if not OLD.search((ROOT / path).read_text(encoding="utf-8"))]
        self.assertEqual(unneeded, [])


if __name__ == "__main__":
    unittest.main()
