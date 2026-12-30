import importlib
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.dirname(HERE)]

from fake_obspython import Data, FakeObs, ScrollFilter, Source  # noqa: E402


class ScriptTestCase(unittest.TestCase):
    def setUp(self):
        self.obs = FakeObs()
        sys.modules["obspython"] = self.obs
        self.addCleanup(sys.modules.pop, "obspython", None)
        sys.modules.pop("scroll_control", None)
        self.script = importlib.import_module("scroll_control")

        self.filter = ScrollFilter()
        self.source = self.obs.add_source(Source("Prompter", [self.filter]))

        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = os.path.join(folder.name, "prompter.txt")

    def tearDown(self):
        self.assertEqual(self.obs.leaked(), [], "OBS references were not released")

    def write(self, content):
        with open(self.path, "wb") as file:
            file.write(content)

    def configure(self, speed=50, source="Prompter"):
        self.script.script_update(
            Data({"script_path": self.path, "scroll_speed": speed, "source": source})
        )

    def load_text(self):
        self.script.load_scriptfile(None, None)


class SpeedTests(ScriptTestCase):
    def test_settings_apply_the_speed(self):
        self.configure(speed=50)
        self.assertEqual(self.filter.speed_y, 50)

    def test_default_speed_is_100(self):
        settings = Data({"source": "Prompter"})
        self.script.script_defaults(settings)
        self.script.script_update(settings)
        self.assertEqual(self.filter.speed_y, 100)

    def test_hotkeys_change_the_speed_by_ten(self):
        self.configure(speed=50)
        self.script.increase_speed(True)
        self.assertEqual(self.filter.speed_y, 60)
        self.script.decrease_speed(True)
        self.assertEqual(self.filter.speed_y, 50)

    def test_releasing_a_hotkey_does_nothing(self):
        self.configure(speed=50)
        self.script.increase_speed(False)
        self.script.decrease_speed(False)
        self.script.toggle_scroll(False)
        self.assertEqual(self.filter.speed_y, 50)

    def test_toggling_twice_resumes_at_the_same_speed(self):
        self.configure(speed=50)
        self.script.toggle_scroll(True)
        self.script.toggle_scroll(True)
        self.assertEqual(self.filter.speed_y, 50)

    def test_pausing_keeps_the_scroll_position(self):
        self.configure(speed=50)
        self.filter.offset_y = 0.5
        self.script.toggle_scroll(True)
        self.obs.tick()
        self.assertEqual(self.filter.offset_y, 0.5)
        self.assertLess(abs(self.filter.speed_y), 0.001)

    def test_changing_settings_while_paused_stays_paused(self):
        self.configure(speed=50)
        self.script.toggle_scroll(True)
        self.configure(speed=80)
        self.assertLess(abs(self.filter.speed_y), 0.001)
        self.script.toggle_scroll(True)
        self.assertEqual(self.filter.speed_y, 80)

    def test_slowing_to_zero_keeps_the_scroll_position(self):
        self.configure(speed=10)
        self.filter.offset_y = 0.5
        self.script.decrease_speed(True)
        self.obs.tick()
        self.assertEqual(self.filter.offset_y, 0.5)
        self.assertLess(abs(self.filter.speed_y), 0.001)

    def test_missing_source_or_filter_is_ignored(self):
        self.configure(source="Missing")
        self.obs.add_source(Source("No filter"))
        self.configure(source="No filter")


class ReturnToTopTests(ScriptTestCase):
    def return_to_top(self):
        self.filter.offset_y = 0.5
        self.script.return_to_top(True)
        self.obs.tick()
        self.assertEqual(self.filter.offset_y, 0)
        self.obs.run_timers()
        self.obs.tick()

    def test_keeps_scrolling_if_it_was_scrolling(self):
        self.configure(speed=50)
        self.return_to_top()
        self.assertEqual(self.filter.speed_y, 50)

    def test_stays_paused_if_it_was_paused(self):
        self.configure(speed=50)
        self.script.toggle_scroll(True)
        self.return_to_top()
        self.assertLess(self.filter.speed_y, 0.001)
        self.script.toggle_scroll(True)
        self.assertEqual(self.filter.speed_y, 50)

    def test_pressing_twice_quickly_leaves_no_timer_running(self):
        self.configure(speed=50)
        self.script.return_to_top(True)
        self.return_to_top()
        self.assertEqual(self.obs.timers, [])

    def test_releasing_the_hotkey_does_nothing(self):
        self.configure(speed=50)
        self.script.return_to_top(False)
        self.assertEqual(self.filter.speed_y, 50)
        self.assertEqual(self.obs.timers, [])


class HotkeyTests(ScriptTestCase):
    def test_every_hotkey_is_registered_and_keeps_its_keys(self):
        saved = {
            "hotkey_toggle": "A",
            "hotkey_increase": "B",
            "hotkey_decrease": "C",
            "hotkey_return_to_top": "D",
        }
        self.script.script_load(Data(saved))
        self.assertEqual(
            {name: hotkey["bindings"] for name, hotkey in self.obs.hotkeys.items()},
            {
                "toggle_scroll": "A",
                "increase_scroll": "B",
                "decrease_scroll": "C",
                "return_to_top": "D",
            },
        )
        settings = Data()
        self.script.script_save(settings)
        self.assertEqual(settings.values, saved)


class LoadTextTests(ScriptTestCase):
    def test_loads_the_file_into_the_source(self):
        self.write(b"Hello")
        self.configure()
        self.load_text()
        self.assertEqual(self.source.settings.values["text"], "Hello")

    def test_loads_unchanged_text_into_a_different_source(self):
        self.write(b"Hello")
        self.configure()
        self.load_text()
        other = self.obs.add_source(Source("Other", [ScrollFilter()]))
        self.configure(source="Other")
        self.load_text()
        self.assertEqual(other.settings.values.get("text"), "Hello")

    def test_reads_utf8_whatever_the_system_encoding(self):
        text = "It\u2019s a caf\u00e9"
        for encoding in ("utf-8", "utf-8-sig"):
            with self.subTest(encoding=encoding):
                self.write(text.encode(encoding))
                self.configure()
                self.load_text()
                self.assertEqual(self.source.settings.values["text"], text)

    def test_file_that_is_not_utf8_is_logged(self):
        self.write("caf\u00e9".encode("cp1252"))
        self.configure()
        self.load_text()
        self.assertEqual(len(self.obs.logs), 1)
        self.assertIn("UTF-8", self.obs.logs[0][1])
        self.assertNotIn("text", self.source.settings.values)

    def test_missing_file_is_logged(self):
        self.configure()
        self.load_text()
        self.assertEqual(len(self.obs.logs), 1)
        self.assertIn(self.path, self.obs.logs[0][1])
        self.assertNotIn("text", self.source.settings.values)


class PropertiesTests(ScriptTestCase):
    def test_speed_label_gives_the_right_unit(self):
        props = self.script.script_properties()
        self.assertEqual(props["scroll_speed"], "Scroll speed (pixels per second)")


if __name__ == "__main__":
    unittest.main()
