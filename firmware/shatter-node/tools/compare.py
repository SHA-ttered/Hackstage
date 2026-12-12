"""Record two (or more) anchors at once and compare what they hear.

Every connected ESP32 is read in parallel for SECONDS; prints each anchor's median RSSI and the difference
between the first two, and appends a row to the results file under LABEL (e.g. "A1+1m", "middle").
    ~/.platformio/penv/bin/python tools/compare.py LABEL [--seconds 20] [--out FILE]
"""
import argparse
import glob
import json
import re
import statistics
import sys
import threading
import time

import serial

BAUD = 115200
SETTLE_SECONDS = 3.0
LINE = re.compile(r"(anchor|drone) id=(\d+).*\b(target|no-target) rssi=(-?\d+) n=(\d+)")


def ports():
    return sorted(glob.glob("/dev/cu.usbserial-*") + glob.glob("/dev/cu.SLAB_USBtoUART*"))


def read_port(port, seconds, results):
    link = serial.Serial()
    link.port, link.baudrate, link.timeout = port, BAUD, 0.5
    link.dtr = False  # asserted DTR/RTS hold the ESP32 in reset
    link.rts = False
    node, samples = None, []
    with link:
        start = time.monotonic()
        while (now := time.monotonic() - start) < seconds:
            match = LINE.search(link.readline().decode("utf-8", errors="replace"))
            if not match:
                continue
            node = f"{'A' if match.group(1) == 'anchor' else 'D'}{match.group(2)}"
            if match.group(3) == "target" and now >= SETTLE_SECONDS:
                samples.append(int(match.group(4)))
    results[port] = (node, samples)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("label")
    parser.add_argument("--seconds", type=float, default=20)
    parser.add_argument("--out", default="compare.jsonl")
    args = parser.parse_args()
    found = ports()
    if not found:
        print("No ESP32 connected.", file=sys.stderr)
        return 2
    results = {}
    threads = [threading.Thread(target=read_port, args=(p, args.seconds, results)) for p in found]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    row = {"label": args.label, "nodes": {}}
    for port in found:
        node, samples = results.get(port, (None, []))
        name = node or port
        median = statistics.median(samples) if samples else None
        row["nodes"][name] = {"median": median, "count": len(samples)}
        heard = f"{median:.1f} dBm ({len(samples)} readings)" if samples else "SOS not heard"
        print(f"  {name:>4}: {heard}", file=sys.stderr)
    medians = [v["median"] for v in row["nodes"].values()]
    if len(medians) >= 2 and None not in medians[:2]:
        names = list(row["nodes"])
        row["difference"] = medians[0] - medians[1]
        print(f"  {names[0]} - {names[1]} = {row['difference']:+.1f} dB", file=sys.stderr)
    with open(args.out, "a") as out:
        out.write(json.dumps(row) + "\n")
    print(json.dumps(row))
    return 0


if __name__ == "__main__":
    sys.exit(main())
