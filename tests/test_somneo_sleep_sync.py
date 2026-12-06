from __future__ import annotations

import datetime as dt
import importlib.machinery
import importlib.util
import json
import io
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).parents[1] / "dotfiles/bin/somneo-sleep-sync"
LOADER = importlib.machinery.SourceFileLoader("somneo_sleep_sync", str(SCRIPT))
SPEC = importlib.util.spec_from_loader(LOADER.name, LOADER)
assert SPEC is not None
sync = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(sync)


def apple_timestamp(value: dt.datetime) -> float:
    return value.timestamp() - sync.APPLE_EPOCH_OFFSET


class SleepFocusParsingTests(unittest.TestCase):
    def test_finds_confirmed_user_visible_wake_boundary(self) -> None:
        now = dt.datetime(2026, 10, 31, 23, 0, tzinfo=dt.timezone.utc)
        wake = dt.datetime(2026, 11, 1, 7, 0, tzinfo=dt.timezone.utc)
        assertions = {
            "data": [
                {
                    "storeAssertionRecords": [
                        {
                            "assertion": {
                                "assertionDetails": {
                                    "assertionDetailsModeIdentifier": sync.FOCUS_MODE,
                                    "assertionDetailsReason": "schedule",
                                    "assertionDetailsUserVisibleEndDate": apple_timestamp(wake),
                                }
                            }
                        }
                    ]
                }
            ]
        }

        self.assertEqual(
            sync.next_sleep_wake_timestamp(assertions, now.timestamp()), int(wake.timestamp())
        )

    def test_ignores_past_unrelated_and_too_distant_boundaries(self) -> None:
        now = dt.datetime(2026, 11, 1, 12, 0, tzinfo=dt.timezone.utc)

        def details(mode: str, wake: dt.datetime) -> dict[str, object]:
            return {
                "assertionDetailsModeIdentifier": mode,
                "assertionDetailsReason": "schedule",
                "assertionDetailsUserVisibleEndDate": apple_timestamp(wake),
            }

        assertions = {
            "records": [
                details(sync.FOCUS_MODE, now - dt.timedelta(hours=4)),
                details("com.apple.focus.work", now + dt.timedelta(hours=8)),
                details(sync.FOCUS_MODE, now + dt.timedelta(hours=48)),
            ]
        }

        self.assertIsNone(sync.next_sleep_wake_timestamp(assertions, now.timestamp()))

    def test_loads_nested_focus_file(self) -> None:
        now = dt.datetime(2026, 11, 1, 20, 0, tzinfo=dt.timezone.utc)
        wake = now + dt.timedelta(hours=10)
        document = {
            "nested": {
                "assertionDetailsModeIdentifier": sync.FOCUS_MODE,
                "assertionDetailsReason": "schedule",
                "assertionDetailsUserVisibleEndDate": apple_timestamp(wake),
            }
        }
        with tempfile.TemporaryDirectory() as directory:
            focus_file = Path(directory) / "Assertions.json"
            focus_file.write_text(json.dumps(document), encoding="utf-8")
            self.assertEqual(sync.load_next_wake(focus_file, now.timestamp()), int(wake.timestamp()))

    def test_loads_focus_from_app_bridge_standard_input(self) -> None:
        now = dt.datetime(2026, 11, 1, 20, 0, tzinfo=dt.timezone.utc)
        wake = now + dt.timedelta(hours=10)
        document = {
            "assertionDetailsModeIdentifier": sync.FOCUS_MODE,
            "assertionDetailsReason": "user-action",
            "assertionDetailsUserVisibleEndDate": apple_timestamp(wake),
        }
        original_stdin = sync.sys.stdin
        try:
            sync.sys.stdin = io.StringIO(json.dumps(document))
            self.assertEqual(sync.load_next_wake("-", now.timestamp()), int(wake.timestamp()))
        finally:
            sync.sys.stdin = original_stdin

    def test_loads_fresh_minimal_bridge_state(self) -> None:
        now = dt.datetime(2026, 11, 1, 20, 0, tzinfo=dt.timezone.utc)
        wake = now + dt.timedelta(hours=10)
        with tempfile.TemporaryDirectory() as directory:
            wake_file = Path(directory) / "wake.json"
            wake_file.write_text(
                json.dumps({"updated_at": now.timestamp(), "wake_at": wake.timestamp()}),
                encoding="utf-8",
            )
            self.assertEqual(
                sync.load_bridge_wake(wake_file, now.timestamp()), int(wake.timestamp())
            )

    def test_ignores_stale_bridge_state(self) -> None:
        now = dt.datetime(2026, 11, 1, 20, 0, tzinfo=dt.timezone.utc)
        with tempfile.TemporaryDirectory() as directory:
            wake_file = Path(directory) / "wake.json"
            wake_file.write_text(
                json.dumps(
                    {
                        "updated_at": (now - dt.timedelta(hours=1)).timestamp(),
                        "wake_at": (now + dt.timedelta(hours=10)).timestamp(),
                    }
                ),
                encoding="utf-8",
            )
            self.assertIsNone(sync.load_bridge_wake(wake_file, now.timestamp()))


class AlarmPayloadTests(unittest.TestCase):
    def test_default_timing_starts_light_thirty_minutes_before_iphone(self) -> None:
        wake = int(dt.datetime(2026, 11, 2, 8, 0).astimezone().timestamp())
        alarm = sync.alarm_timestamp(wake, lead_minutes=5)
        payload = sync.alarm_payload(
            alarm,
            profile=1,
            sunrise_duration=25,
            sunrise_level=20,
        )

        self.assertEqual(wake - alarm, 5 * 60)
        self.assertEqual(wake - (alarm - payload["durat"] * 60), 30 * 60)
        self.assertEqual((payload["almhr"], payload["almmn"]), (7, 55))
        self.assertEqual(payload["daynm"], 0)
        self.assertTrue(payload["prfen"])
        self.assertTrue(payload["prfvs"])
        self.assertNotIn("snddv", payload)


if __name__ == "__main__":
    unittest.main()
