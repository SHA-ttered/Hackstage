# Golden vectors (Swift <-> C)

Shared wire-format fixtures. The Swift tests (`ShatterDemoTests/ObservationRecordTests.swift`)
and the firmware tests (`test/test_record/test_record.c`, run with `pio test -e native`) both
assert these exact bytes; the firmware encoder must reproduce A, B, C and the NodeAdvertisement
below byte for byte. Change the Swift tests, this file and the C tests together. All multi-byte values are little-endian. Spaces below are for readability only.

## ObservationRecord (16 bytes)

Layout: `[0-3] sosID · [4] listenerKind · [5] listenerID · [6] rssi (Int8) · [7] rssiSpread ·
[8] sampleCount · [9] ageDeciseconds · [10-11] xDecimetres · [12-13] yDecimetres ·
[14] waypoint · [15] flags` (flags: bit0 heardViaOverflow, bit1 calibrating, bit2 positionValid).

| Name | Hex | Meaning |
|------|-----|---------|
| A: anchor, explicit position | `44332211 0203C204 0C052300 1400FF04` | sosID 0x11223344, anchor #3, rssi -62, spread 4, 12 samples, age 0.5 s, position (3.5 m, 2.0 m), waypoint n/a, positionValid |
| B: steward, unbound, lookup | `00000000 0107B506 1400FFFF FFFFFF01` | sosID 0 (unbound), steward #7, rssi -75, spread 6, 20 samples, age 0, position unknown, waypoint n/a, heardViaOverflow |
| C: drone in transit | `EFBEADDE 0301A60A 05FFFFFF FFFFFE02` | sosID 0xDEADBEEF, drone #1, rssi -90, spread 10, 5 samples, age 25.5 s, position unknown, waypoint 0xFE (in transit), calibrating |

Same bytes without spaces:

```
A = 443322110203C2040C0523001400FF04
B = 000000000107B5061400FFFFFFFFFF01
C = EFBEADDE0301A60A05FFFFFFFFFFFE02
```

## NodeAdvertisement (manufacturer data, 21 bytes)

`[FF FF] company 0xFFFF · [53] magic 'S' · [01] protocol version · [seq] · [16-byte record]`

```
FFFF53012A + A = FFFF53012A443322110203C2040C0523001400FF04
```

## ObservationList (GATT characteristic payload)

`[01] version · [count] · count x 16-byte records` (max 8 records)

```
01 02 + A + B = 0102443322110203C2040C0523001400FF04000000000107B5061400FFFFFFFFFF01
```
