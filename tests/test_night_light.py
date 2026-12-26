import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HELPER = Path(__file__).resolve().parents[1] / "pkgs" / "night_light.py"
SPEC = importlib.util.spec_from_file_location("night_light", HELPER)
night_light = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(night_light)

AUTO = night_light.AUTO_UNIT
WARM = night_light.WARM_UNIT


class NightLightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = mock.patch.dict(
            os.environ,
            {
                "XDG_STATE_HOME": self.temp.name,
                "NIGHT_LIGHT_SUNRISE": "07:00",
                "NIGHT_LIGHT_SUNSET": "19:30",
                "NIGHT_LIGHT_TEMP": "4000",
            },
        )
        self.env.start()
        night_light.SUNRISE = "07:00"
        night_light.SUNSET = "19:30"
        night_light.TEMPERATURE = "4000"
        self.units = {AUTO: True, WARM: False}
        self.is_active_patch = mock.patch.object(
            night_light, "is_active", side_effect=lambda unit: self.units.get(unit, False)
        )
        self.control_patch = mock.patch.object(
            night_light, "control", side_effect=self.control
        )
        self.is_active_patch.start()
        self.control_patch.start()

    def tearDown(self):
        self.is_active_patch.stop()
        self.control_patch.stop()
        self.env.stop()
        self.temp.cleanup()

    def control(self, action, unit):
        if action == "start":
            # The units declare Conflicts=, so systemd stops the other one.
            self.units = {name: name == unit for name in self.units}
        elif action == "stop":
            self.units[unit] = False
        return True

    def at(self, time_text):
        return mock.patch.dict(os.environ, {"NIGHT_LIGHT_NOW": time_text})

    def test_night_window(self):
        night_light.SUNRISE = "07:00"
        night_light.SUNSET = "19:30"
        with self.at("12:00"):
            self.assertFalse(night_light.is_night())
        with self.at("20:00"):
            self.assertTrue(night_light.is_night())
        with self.at("06:59"):
            self.assertTrue(night_light.is_night())
        with self.at("07:00"):
            self.assertFalse(night_light.is_night())

    def test_daytime_auto_is_off_and_toggle_warms_immediately(self):
        with self.at("12:00"):
            status = night_light.collect_status()
            self.assertFalse(status["on"])
            self.assertEqual(status["mode"], "auto-waiting")

            status = night_light.toggle()
            self.assertTrue(status["on"])
            self.assertEqual(status["mode"], "manual")
            self.assertFalse(self.units[AUTO])
            self.assertTrue(self.units[WARM])

            status = night_light.toggle()
            self.assertFalse(status["on"])
            self.assertEqual(status["mode"], "auto-waiting")
            self.assertTrue(self.units[AUTO])
            self.assertFalse(self.units[WARM])

    def test_nighttime_auto_toggles_off_then_on_manually(self):
        with self.at("20:00"):
            status = night_light.collect_status()
            self.assertTrue(status["on"])
            self.assertEqual(status["mode"], "auto")

            status = night_light.toggle()
            self.assertFalse(status["on"])
            self.assertEqual(status["mode"], "off")
            self.assertFalse(self.units[AUTO])
            self.assertFalse(self.units[WARM])

            status = night_light.toggle()
            self.assertTrue(status["on"])
            self.assertEqual(status["mode"], "auto")
            self.assertTrue(self.units[AUTO])
            self.assertFalse(self.units[WARM])

            status = night_light.toggle()
            self.assertFalse(status["on"])
            self.assertEqual(status["mode"], "off")
            self.assertFalse(self.units[AUTO])
            self.assertFalse(self.units[WARM])

    def test_manual_warm_left_on_into_night_turns_off_cleanly(self):
        with self.at("12:00"):
            night_light.toggle()
            self.assertTrue(self.units[WARM])
        with self.at("20:00"):
            status = night_light.toggle()
            self.assertFalse(status["on"])
            self.assertFalse(self.units[AUTO])
            self.assertFalse(self.units[WARM])

    def test_overrides_end_at_the_next_boundary(self):
        # night-light-auto.timer runs restore_auto at sunrise and sunset.
        with self.at("21:00"):
            night_light.toggle()
        with self.at("07:00"):
            night_light.restore_auto()
        with self.at("20:00"):
            self.assertTrue(night_light.collect_status()["on"])
        with self.at("15:00"):
            night_light.toggle()
        with self.at("19:30"):
            self.assertEqual(night_light.restore_auto()["mode"], "auto")
        with self.at("12:00"):
            self.assertFalse(night_light.collect_status()["on"])

    def test_restore_auto(self):
        with self.at("12:00"):
            night_light.toggle()
            status = night_light.restore_auto()
            self.assertFalse(status["on"])
            self.assertEqual(status["mode"], "auto-waiting")
            self.assertTrue(self.units[AUTO])
            self.assertFalse(self.units[WARM])


if __name__ == "__main__":
    unittest.main()
