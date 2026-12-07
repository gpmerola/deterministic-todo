import unittest

import device_startup as tool


class DeviceConditionsTest(unittest.TestCase):
    def test_a_cool_unlocked_phone(self):
        self.assertEqual(
            tool.device_conditions(
                "  level: 80\n  temperature: 312\n",
                "Thermal Status: 0\n",
                "mShowingDream=false mDreamingLockscreen=false\n",
            ),
            {
                "battery_celsius": 31.2,
                "thermal_status": 0,
                "throttled": False,
                "locked": False,
            },
        )

    def test_a_hot_locked_phone(self):
        conditions = tool.device_conditions(
            "  temperature: 415\n  Sending level:90, temperature:396\n",
            "IsStatusOverride: false\nThermal Status: 3\n",
            "mDreamingLockscreen=true\n",
        )
        self.assertEqual(conditions["battery_celsius"], 41.5)
        self.assertTrue(conditions["throttled"])
        self.assertTrue(conditions["locked"])

    def test_missing_readings_are_reported_as_unknown(self):
        self.assertEqual(
            tool.device_conditions("", "", ""),
            {
                "battery_celsius": None,
                "thermal_status": None,
                "throttled": False,
                "locked": False,
            },
        )


if __name__ == "__main__":
    unittest.main()
