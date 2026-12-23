import sys
import tempfile
import unittest
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
from configure_mozc_us_layout import rewrite_mozc_jp_layout  # noqa: E402
from keyboard_devices import (  # noqa: E402
    Keyboard,
    choose_layouts,
    detect_base_layout,
    discover_keyboards,
    read_state,
    write_staging,
)


class KeyboardSetupTests(unittest.TestCase):
    def test_selects_each_physical_keyboard_and_preserves_disconnected_one(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for event, name, vendor, product, bus in (
                ("event3", "AT Translated Set 2 keyboard", "0001", "0001", "0011"),
                ("event7", "DELL Technologies Keyboard", "0d62", "6abc", "0003"),
                ("event8", "ATEN KVM", "0557", "2213", "0003"),
                ("event25", "keyd virtual keyboard", "0fac", "0ade", "0003"),
            ):
                device = root / event / "device"
                (device / "id").mkdir(parents=True)
                (device / "name").write_text(name)
                (device / "id/vendor").write_text(vendor)
                (device / "id/product").write_text(product)
                (device / "id/bustype").write_text(bus)
            keyboards = discover_keyboards(
                root, properties=lambda _: {"ID_INPUT_KEYBOARD": "1"}
            )
            self.assertEqual([k.device_id for k in keyboards], ["0001:0001", "0d62:6abc", "0557:2213"])

            answers = iter(["j", "j", "u"])
            selected = choose_layouts(
                keyboards,
                {"abcd:1234": ("jp", "Disconnected keyboard")},
                ask=lambda _: next(answers),
            )
            write_staging(root / "output", selected)
            config = (root / "output/jis.conf").read_text()
            self.assertIn("k:0001:0001", config)
            self.assertIn("k:0d62:6abc", config)
            self.assertIn("k:abcd:1234", config)
            self.assertNotIn("k:0557:2213", config)
            self.assertIn("0557:2213\tus", (root / "output/layouts.tsv").read_text())

    def test_legacy_jis_conf_infers_us_for_unlisted_external_keyboard(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            state_file = root / "ubuntu-setup-layouts.tsv"
            legacy_conf = root / "jis.conf"
            legacy_conf.write_text(
                "[ids]\nk:0001:0001\n0d62:6abc\n\n[main]\ngrave = C-space\n"
            )
            keyboards = [
                Keyboard("event3", "AT Translated Set 2 keyboard", "0001:0001", "0011"),
                Keyboard("event7", "DELL Technologies Keyboard", "0d62:6abc", "0003"),
                Keyboard("event8", "ATEN KVM", "0557:2213", "0003"),
            ]
            previous = read_state(state_file, legacy_conf, keyboards=keyboards, base_layout="us")
            self.assertEqual(previous["0001:0001"][0], "jp")
            self.assertEqual(previous["0d62:6abc"][0], "jp")
            self.assertEqual(previous["0557:2213"][0], "us")

            # Pressing Enter on every keyboard keeps all detected layouts cleanly.
            selected = choose_layouts(keyboards, previous, ask=lambda _: "", base_layout="us")
            self.assertEqual(selected["0001:0001"][0], "jp")
            self.assertEqual(selected["0d62:6abc"][0], "jp")
            self.assertEqual(selected["0557:2213"][0], "us")

    def test_skip_and_new_external_keyboard_use_saved_or_base_layout(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            keyboards = [
                Keyboard("event3", "Built-in", "0001:0001", "0011"),
                Keyboard("event9", "New External USB", "1234:5678", "0003"),
            ]
            # First run: choose skip for built-in, Enter (accepting base_layout='us') for new external
            answers = iter(["s", ""])
            selected = choose_layouts(keyboards, {}, ask=lambda _: next(answers), base_layout="us")
            self.assertEqual(selected["0001:0001"][0], "skip")
            self.assertEqual(selected["1234:5678"][0], "us")

            write_staging(root / "output", selected)
            reloaded = read_state(root / "output/layouts.tsv", root / "missing.conf")
            self.assertEqual(reloaded["0001:0001"][0], "skip")
            self.assertEqual(reloaded["1234:5678"][0], "us")
            self.assertFalse((root / "output/jis.conf").exists())

    def test_detect_base_layout_from_gnome_and_etc_default(self):
        with tempfile.TemporaryDirectory() as temp:
            kb_default = Path(temp) / "keyboard"
            kb_default.write_text('XKBLAYOUT="jp"\n')
            self.assertEqual(
                detect_base_layout(kb_default, gsettings_get=lambda: "[('xkb', 'us'), ('ibus', 'mozc-jp')]"),
                "us",
            )
            self.assertEqual(
                detect_base_layout(kb_default, gsettings_get=lambda: ""),
                "jp",
            )

    def test_mozc_layout_change_preserves_other_settings(self):
        old = 'engines {\n  name : "mozc-jp"\n  layout : "jp"\n}\nactive_on_launch: True\n'
        new = rewrite_mozc_jp_layout(old)
        self.assertIn('layout : "us"', new)
        self.assertIn("active_on_launch: True", new)
        self.assertEqual(rewrite_mozc_jp_layout(new), new)


if __name__ == "__main__":
    unittest.main()
