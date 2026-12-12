"""Compare receivers from RSSI logs: laptops (tools/rssi_log.py) and phones (Medic/Steward 'RSSI test' export).

The phone that ran the test plan wrote 'start'/'end' rows per step; every receiver's raw samples inside
a step (after it settles) are compared:
  median  typical level (dBm)          offset  median minus the mean of all receivers' medians in that step
  sd/iqr  noise while nothing moves    rate    packets per second    max_gap  longest silence (s)
'Smoothed' receivers (anchors heard only through the Medic app) are shown too, marked '~'.
    python3 tools/analyze_rssi.py rssi-logs/*.csv [--out summary.csv]
"""
import argparse
import csv
import statistics
import sys
from collections import defaultdict

MAX_SETTLE_SECONDS = 10.0


def load(paths):
    rows = []
    for path in paths:
        with open(path, newline="") as handle:
            for r in csv.DictReader(handle):
                rows.append({**r, "t": float(r["t"])})
    return sorted(rows, key=lambda r: r["t"])


def steps(rows):
    """[(label, start, end)] from the phones' start/end marks, in time order."""
    starts, found = {}, []
    for r in rows:
        if r["kind"] == "start":
            starts[r["label"]] = r["t"]
        elif r["kind"] == "end" and r["label"] in starts:
            found.append((r["label"], starts.pop(r["label"]), r["t"]))
    return found


def iqr(values):
    if len(values) < 4:
        return max(values) - min(values)
    q = statistics.quantiles(values, n=4)
    return q[2] - q[0]


def receiver_stats(times, values, start, end):
    duration = end - start
    edges = [start] + times + [end]
    stats = {"n": len(values), "rate": len(values) / duration if duration > 0 else 0.0,
             "max_gap": max(b - a for a, b in zip(edges, edges[1:]))}
    if values:
        stats.update(median=statistics.median(values), sd=statistics.pstdev(values), iqr=iqr(values))
    return stats


def summarize(rows):
    """One dict per (step, receiver). Raw receivers get offsets; smoothed ones ('~') are shown alongside."""
    receivers = sorted({(r["receiver"], r["kind"]) for r in rows if r["kind"] in ("raw", "smoothed")})
    out = []
    for label, start, end in steps(rows):
        begin = start + min(MAX_SETTLE_SECONDS, (end - start) / 3)
        inside = [r for r in rows if begin <= r["t"] < end and r["kind"] in ("raw", "smoothed")]
        step_rows = []
        for receiver, kind in receivers:
            mine = [r for r in inside if r["receiver"] == receiver and r["kind"] == kind]
            stats = receiver_stats([r["t"] for r in mine], [float(r["rssi"]) for r in mine], begin, end)
            name = receiver if kind == "raw" else f"{receiver}~"
            step_rows.append({"label": label, "receiver": name, "kind": kind, **stats})
        heard = [s["median"] for s in step_rows if s["kind"] == "raw" and s["n"]]
        reference = statistics.mean(heard) if heard else None
        for s in step_rows:
            if s["kind"] == "raw" and s["n"] and reference is not None:
                s["offset"] = s["median"] - reference
        out += step_rows
    return out


def group_offsets(summary, prefix):
    """Mean offset per raw receiver over the steps whose label starts with `prefix`."""
    offsets = defaultdict(list)
    for s in summary:
        if s["label"].startswith(prefix) and "offset" in s:
            offsets[s["receiver"]].append(s["offset"])
    return {k: round(statistics.mean(v), 1) for k, v in sorted(offsets.items())}


def orientation_changes(summary):
    """Per raw receiver: its median at each B- step minus its own median at B-0 (dB)."""
    base = {s["receiver"]: s["median"] for s in summary if s["label"] == "B-0" and s["kind"] == "raw" and s["n"]}
    out = defaultdict(dict)
    for s in summary:
        if s["label"].startswith("B-") and s["kind"] == "raw" and s["n"] and s["receiver"] in base:
            out[s["receiver"]][s["label"]] = s["median"] - base[s["receiver"]]
    return dict(out)


def fmt(value, pattern):
    return pattern.format(value) if value is not None else "–"


def print_table(summary):
    print(f"{'step':<14}{'receiver':<12}{'median':>8}{'offset':>8}{'sd':>6}{'iqr':>6}{'pkt/s':>7}{'max gap':>9}")
    last = None
    for s in summary:
        if s["label"] != last and last is not None:
            print()
        last = s["label"]
        print(f"{s['label']:<14}{s['receiver']:<12}{fmt(s.get('median'), '{:.0f}'):>8}"
              f"{fmt(s.get('offset'), '{:+.1f}'):>8}{fmt(s.get('sd'), '{:.1f}'):>6}{fmt(s.get('iqr'), '{:.0f}'):>6}"
              f"{s['rate']:>7.1f}{s['max_gap']:>8.1f}s")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("logs", nargs="+")
    parser.add_argument("--out", default="")
    args = parser.parse_args()
    rows = load(args.logs)
    if not steps(rows):
        print("No test steps found: include the CSV exported from the phone that ran the RSSI test.", file=sys.stderr)
        return 2
    summary = summarize(rows)
    print_table(summary)
    offsets = group_offsets(summary, "A-")
    if offsets:
        print("\nReceiver offsets, same spot (test A): " + "  ".join(f"{k} {v:+.1f} dB" for k, v in offsets.items()))
    turns = orientation_changes(summary)
    if turns:
        print("\nBoard orientation vs. its own 0° (test B):")
        for receiver, by_angle in sorted(turns.items()):
            print(f"  {receiver}: " + "  ".join(f"{label[2:]}° {change:+.0f} dB" for label, change in by_angle.items()))
    if args.out:
        fields = ["label", "receiver", "kind", "n", "median", "offset", "sd", "iqr", "rate", "max_gap"]
        with open(args.out, "w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fields, extrasaction="ignore")
            writer.writeheader()
            writer.writerows(summary)
        print(f"\nSaved {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
