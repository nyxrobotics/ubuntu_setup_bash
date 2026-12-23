import sys
import unittest
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
from configure_ibus_shortcuts import is_ctrl_space, parse_gsettings_list  # noqa: E402


class IBusShortcutTests(unittest.TestCase):
    def test_detects_ctrl_space_without_matching_other_shortcuts(self):
        for shortcut in ("Control+space", "Ctrl+Space", "<Control>space"):
            self.assertTrue(is_ctrl_space(shortcut))
        self.assertFalse(is_ctrl_space("Alt+grave"))

    def test_parses_gsettings_shortcut_arrays(self):
        self.assertEqual(parse_gsettings_list("['Control+space', 'Alt+grave']"),
                         ["Control+space", "Alt+grave"])
        self.assertEqual(parse_gsettings_list("@as []"), [])


if __name__ == "__main__":
    unittest.main()
