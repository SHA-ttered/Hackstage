"""Print a node's serial log for a few seconds (non-interactive, unlike `pio device monitor`).

Usage: ~/.platformio/penv/bin/python tools/serial_capture.py [seconds] [port]
Defaults: 10 seconds, the first /dev/cu.usbserial-* or /dev/cu.SLAB_USBtoUART port.
Exit code 2 when no board is connected.
"""
import glob
import sys
import time

import serial

BAUD = 115200


def find_port():
    ports = sorted(glob.glob("/dev/cu.usbserial-*") + glob.glob("/dev/cu.SLAB_USBtoUART*"))
    return ports[0] if ports else None


def main():
    seconds = float(sys.argv[1]) if len(sys.argv) > 1 else 10.0
    port = sys.argv[2] if len(sys.argv) > 2 else find_port()
    if port is None:
        print("No ESP32 serial port found (is the board plugged in with a data USB cable?)", file=sys.stderr)
        return 2
    print(f"# {port} @ {BAUD} for {seconds:.0f}s", file=sys.stderr)
    link = serial.Serial()
    link.port = port
    link.baudrate = BAUD
    link.timeout = 0.5
    # Opening with DTR/RTS asserted holds the ESP32 in reset (auto-reset circuit); keep both released.
    link.dtr = False
    link.rts = False
    with link:
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            line = link.readline().decode("utf-8", errors="replace").rstrip()
            if line:
                print(line, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
