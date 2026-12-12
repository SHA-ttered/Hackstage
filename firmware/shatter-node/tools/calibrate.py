"""Path-loss calibration from an anchor's serial log.

capture: stand the attendee phone (SOS active, app open, screen on) DISTANCE metres from the anchor.
  First half of the window facing the anchor, then turn around and stay back-turned for the second half.
  Prints both medians and appends them to the results file.
    ~/.platformio/penv/bin/python tools/calibrate.py capture DISTANCE [--seconds 32] [--out FILE] [--port PORT]

fit: least-squares fit of rssi = p0 - 10 n log10(d) on the facing medians, plus the body loss
  (median of facing - back) to compare with the solver's bias.
    ~/.platformio/penv/bin/python tools/calibrate.py fit [--out FILE]
"""
import argparse
import glob
import json
import math
import re
import statistics
import sys
import time

import serial

BAUD = 115200
DEFAULT_OUT = "calibration.jsonl"
# Smoothed RSSI lags ~1 s; ignore the first seconds of each half and the turn in the middle.
SETTLE_SECONDS = 3.0
LINE = re.compile(r"\b(target|no-target) rssi=(-?\d+) n=(\d+)")


def find_port():
    ports = sorted(glob.glob("/dev/cu.usbserial-*") + glob.glob("/dev/cu.SLAB_USBtoUART*"))
    return ports[0] if ports else None


def read_log(port, seconds):
    """(t, rssi) for every log line that has the SOS as target."""
    link = serial.Serial()
    link.port, link.baudrate, link.timeout = port, BAUD, 0.5
    link.dtr = False  # asserted DTR/RTS hold the ESP32 in reset
    link.rts = False
    samples, idle_lines = [], 0
    with link:
        start = time.monotonic()
        while (now := time.monotonic() - start) < seconds:
            match = LINE.search(link.readline().decode("utf-8", errors="replace"))
            if not match:
                continue
            if match.group(1) == "target":
                samples.append((now, int(match.group(2))))
            else:
                idle_lines += 1
    return samples, idle_lines


def summarize(values):
    if len(values) < 3:
        return None
    q = statistics.quantiles(values, n=4)
    return {"median": statistics.median(values), "iqr": q[2] - q[0], "count": len(values)}


def capture(args):
    port = args.port or find_port()
    if port is None:
        print("No ESP32 serial port found: plug the anchor into this Mac with a data cable.", file=sys.stderr)
        return 2
    half = args.seconds / 2
    print(f"# {port}: {args.distance} m, facing 0-{half:.0f} s, back-turned {half:.0f}-{args.seconds:.0f} s", file=sys.stderr)
    samples, idle = read_log(port, args.seconds)
    facing = summarize([r for t, r in samples if SETTLE_SECONDS <= t < half])
    back = summarize([r for t, r in samples if t >= half + SETTLE_SECONDS])
    if facing is None and back is None:
        print(f"No SOS heard ({idle} no-target lines). Is the SOS active and the app open?", file=sys.stderr)
        return 1
    row = {"distance": args.distance, "facing": facing, "back": back}
    with open(args.out, "a") as out:
        out.write(json.dumps(row) + "\n")
    print(json.dumps(row))
    return 0


def fit(args):
    try:
        with open(args.out) as results:
            rows = [json.loads(line) for line in results if line.strip()]
    except FileNotFoundError:
        print(f"No results in {args.out} yet.", file=sys.stderr)
        return 1
    points = [(r["distance"], r["facing"]["median"]) for r in rows if r.get("facing")]
    if len(points) < 2:
        print("Need facing medians at 2 or more distances.", file=sys.stderr)
        return 1
    xs = [-10 * math.log10(d) for d, _ in points]
    ys = [rssi for _, rssi in points]
    mx, my = statistics.fmean(xs), statistics.fmean(ys)
    n = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sum((x - mx) ** 2 for x in xs)
    p0 = my - n * mx
    residuals = [y - (p0 + n * x) for x, y in zip(xs, ys)]
    rms = math.sqrt(statistics.fmean([e * e for e in residuals]))
    losses = [r["facing"]["median"] - r["back"]["median"] for r in rows if r.get("facing") and r.get("back")]
    for d, rssi in sorted(points):
        print(f"  {d:>5.1f} m  facing {rssi:6.1f} dBm  model {p0 - 10 * n * math.log10(d):6.1f}")
    print(f"p0 = {p0:.1f} dBm at 1 m, n = {n:.2f}, fit RMS = {rms:.1f} dB")
    if losses:
        print(f"body loss (facing - back): median {statistics.median(losses):.1f} dB over {len(losses)} distances")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    cap = sub.add_parser("capture")
    cap.add_argument("distance", type=float)
    cap.add_argument("--seconds", type=float, default=32)
    cap.add_argument("--out", default=DEFAULT_OUT)
    cap.add_argument("--port")
    fitter = sub.add_parser("fit")
    fitter.add_argument("--out", default=DEFAULT_OUT)
    args = parser.parse_args()
    return capture(args) if args.command == "capture" else fit(args)


if __name__ == "__main__":
    sys.exit(main())
