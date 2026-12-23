import sys
import tempfile
import unittest
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
from configure_mozc_us_layout import rewrite_mozc_jp_layout  # noqa: E402
from keyboard_devices import choose_layouts, discover_keyboards, write_staging  # noqa: E402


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

    def test_mozc_layout_change_preserves_other_settings(self):
        old = 'engines {\n  name : "mozc-jp"\n  layout : "jp"\n}\nactive_on_launch: True\n'
        new = rewrite_mozc_jp_layout(old)
        self.assertIn('layout : "us"', new)
        self.assertIn("active_on_launch: True", new)
        self.assertEqual(rewrite_mozc_jp_layout(new), new)


if __name__ == "__main__":
    unittest.main()
