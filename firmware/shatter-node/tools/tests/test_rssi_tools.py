"""Tests for rssi_log.py and analyze_rssi.py: python3 -m unittest discover -s tools/tests"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import analyze_rssi  # noqa: E402
import rssi_log  # noqa: E402


def row(t, receiver, kind, rssi="", label=""):
    return {"t": float(t), "receiver": receiver, "kind": kind, "rssi": rssi, "label": label}


class ParseLineTests(unittest.TestCase):
    def test_raw_line(self):
        line = "I (1234) shatter-node: raw anchor id=2 rssi=-61"
        self.assertEqual(rssi_log.parse(line), ("A2", "raw", -61))

    def test_status_line_with_target_is_smoothed(self):
        line = "I (99) shatter-node: anchor id=1 wp=0 led=on target rssi=-70 n=40 spread=3 age=0.1s seq=4"
        self.assertEqual(rssi_log.parse(line), ("A1", "smoothed", -70))

    def test_status_without_target_and_noise_are_ignored(self):
        self.assertIsNone(rssi_log.parse("I (99) shatter-node: anchor id=1 wp=0 led=off no-target rssi=0 n=0"))
        self.assertIsNone(rssi_log.parse("garbage"))

    def test_drone_is_named_d(self):
        self.assertEqual(rssi_log.parse("raw drone id=1 rssi=-50"), ("D1", "raw", -50))


class SummarizeTests(unittest.TestCase):
    def setUp(self):
        # One 60 s step; the first 10 s are settling and must be ignored.
        self.rows = [row(0, "Medic", "start", label="A-3m-p1"), row(60, "Medic", "end", label="A-3m-p1")]
        for second in range(60):
            self.rows.append(row(second + 0.5, "A1", "raw", -40 if second < 10 else -60))
            self.rows.append(row(second + 0.5, "A2", "raw", -50))
            self.rows.append(row(second + 0.7, "A2", "raw", -50))

    def stats(self, receiver):
        return next(s for s in analyze_rssi.summarize(self.rows) if s["receiver"] == receiver)

    def test_settling_time_is_skipped(self):
        self.assertEqual(self.stats("A1")["median"], -60)

    def test_offset_is_relative_to_the_mean_of_all_receivers(self):
        self.assertEqual(self.stats("A1")["offset"], -5)
        self.assertEqual(self.stats("A2")["offset"], 5)

    def test_packet_rate_over_the_measured_window(self):
        self.assertAlmostEqual(self.stats("A2")["rate"], 2.0, places=1)

    def test_longest_gap_counts_window_edges(self):
        self.rows = [r for r in self.rows if not (r["receiver"] == "A1" and 30 <= r["t"] < 45)]
        self.assertAlmostEqual(self.stats("A1")["max_gap"], 16.0, places=1)  # 29.5 s -> 45.5 s

    def test_receiver_silent_in_a_step_is_reported_with_zero_packets(self):
        self.rows.append(row(70, "Steward-3", "raw", -70))
        self.assertEqual(self.stats("Steward-3")["n"], 0)

    def test_averaged_offsets_over_a_test_group(self):
        table = analyze_rssi.group_offsets(analyze_rssi.summarize(self.rows), prefix="A-")
        self.assertEqual(table, {"A1": -5.0, "A2": 5.0})


class OrientationTests(unittest.TestCase):
    def test_each_board_is_compared_with_itself_at_0_degrees(self):
        summary = [
            {"label": "B-0", "receiver": "A1", "kind": "raw", "n": 5, "median": -60},
            {"label": "B-90", "receiver": "A1", "kind": "raw", "n": 5, "median": -67},
            {"label": "B-0", "receiver": "A2", "kind": "raw", "n": 5, "median": -50},
            {"label": "B-90", "receiver": "A2", "kind": "raw", "n": 0},
        ]
        self.assertEqual(analyze_rssi.orientation_changes(summary), {"A1": {"B-0": 0, "B-90": -7}, "A2": {"B-0": 0}})


if __name__ == "__main__":
    unittest.main()
