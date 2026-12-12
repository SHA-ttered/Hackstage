"""Record every connected ESP32 into one CSV until Ctrl-C (for receiver comparison).

Each anchor logs every SOS advert it hears ("raw anchor id=1 rssi=-61") and once a second its smoothed
value. Rows: t (unix seconds, this laptop's clock), receiver (A1, A2, D1), kind (raw | smoothed), rssi.
Start it before the test and leave it running; the Medic phone's RSSI test marks when each step ran,
and tools/analyze_rssi.py lines both up by time.
    ~/.platformio/penv/bin/python tools/rssi_log.py [--out rssi-logs/laptop1.csv]
"""
import argparse
import csv
import glob
import os
import re
import sys
import threading
import time

BAUD = 115200
FIELDS = ["t", "receiver", "kind", "rssi", "label"]
RAW = re.compile(r"\braw (anchor|drone) id=(\d+) rssi=(-?\d+)")
STATUS = re.compile(r"\b(anchor|drone) id=(\d+) .*\btarget rssi=(-?\d+)")


def parse(line):
    """(receiver, kind, rssi) for a raw or a with-target status line, else None."""
    match = RAW.search(line)
    kind = "raw"
    if not match:
        if "no-target" in line:
            return None
        match = STATUS.search(line)
        kind = "smoothed"
    if not match:
        return None
    name = ("A" if match.group(1) == "anchor" else "D") + match.group(2)
    return name, kind, int(match.group(3))


def ports():
    return sorted(glob.glob("/dev/cu.usbserial-*") + glob.glob("/dev/cu.SLAB_USBtoUART*"))


def record(port, writer, lock, stop, counts):
    import serial  # only needed when recording, not for the tests

    link = serial.Serial()
    link.port, link.baudrate, link.timeout = port, BAUD, 0.5
    link.dtr = False  # asserted DTR/RTS hold the ESP32 in reset
    link.rts = False
    with link:
        while not stop.is_set():
            parsed = parse(link.readline().decode("utf-8", errors="replace"))
            if not parsed:
                continue
            receiver, kind, rssi = parsed
            with lock:
                writer.writerow({"t": f"{time.time():.3f}", "receiver": receiver, "kind": kind, "rssi": rssi, "label": ""})
                counts[receiver] = counts.get(receiver, 0) + (kind == "raw")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", default=time.strftime("rssi-logs/laptop-%H%M%S.csv"))
    args = parser.parse_args()
    found = ports()
    if not found:
        print("No ESP32 connected.", file=sys.stderr)
        return 2
    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    lock, stop, counts = threading.Lock(), threading.Event(), {}
    with open(args.out, "w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=FIELDS)
        writer.writeheader()
        threads = [threading.Thread(target=record, args=(p, writer, lock, stop, counts), daemon=True) for p in found]
        for t in threads:
            t.start()
        print(f"Recording {', '.join(found)} -> {args.out}  (Ctrl-C to stop)")
        try:
            while True:
                time.sleep(5)
                with lock:
                    handle.flush()
                    status = "  ".join(f"{k}: {v} pkts" for k, v in sorted(counts.items())) or "nothing heard yet"
                print(time.strftime("%H:%M:%S"), status)
        except KeyboardInterrupt:
            stop.set()
            for t in threads:
                t.join(timeout=2)
    print(f"Saved {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
