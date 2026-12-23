# G12 protocol

Source: static analysis of the old driver (`PenYee.TabletDriver` 1.0). Items marked ✅ are confirmed on the real tablet. The others still need a hardware test.

## Device
- ✅ USB VID `0x08F2`, PID `0x6811`, product `[G12 ] Driver Inside Tablet`, maker `SZ PING-IT INC.`.
- ✅ Version `0x2007`, so no tilt on this unit.
- ✅ Two HID interfaces. Pen data comes from the one with 64-byte input reports (usage page `0xFFA0`), report ID 6. The 8-byte interface has the feature reports.
- Other models share this ID, so also check the product string.
- On connect, send HID **feature** report ID 8, 8 bytes: `08 03 00 00 00 00 00 00`. Its effect is probably full-area mode.

## Input report (byte offsets, byte 0 is the report ID)
| Bytes | Meaning |
| --- | --- |
| 1-2 | ✅ X, big-endian, 0-4096 |
| 3-4 | Y, big-endian, 0-4096 in the drawing area; above 4096 is the touch-key strip |
| 5-6 | Raw pressure, big-endian; a lower value is more pressure |
| 7-8 | Pressure threshold, big-endian, only if version > `0x2200`; otherwise use 1450. ✅ This unit sends 1741 here, but its hover values are about 1550-1590, so 1741 would cause false clicks |
| 9 | Pen button: 4 = lower ✅, 6 = upper (seen once), 2 = none |
| 11-12 | ✅ Tablet buttons, active low, 12 bits: `b11 \| (b12 & 0x03) << 8 \| (b12 & 0x30) << 6` |
| 12 | Wheel: `((b12 >> 4) & 4) \| ((b12 >> 2) & 3)`, minus 8 if bit 7 is set |
| 13-14 | Tilt, signed, divided by 85, limited to -1..1, only if version > `0x2200` |

- Pressure = `(threshold - raw) / 384`, or `/ 512` if version > `0x2200`; limited to 0..1.
- Strip key = `x * 10 / 4096 + 1` (1-10), when Y > 4096 and `raw < threshold - 100`.
- Tablet buttons are a 2 x 6 block. Row by row (left, right) they are bits 9, 10, 7, 8, 6, 11, 5, 0, 4, 1, 3, 2. Their reports repeat the last pen position, so they must not move the cursor.
- ✅ The pen sends a report every 6 ms in range, and nothing when it leaves. Use a timeout to detect that.
- ✅ Hover raw is about 1480-1600. Light writing flickers around 1450, so the new driver lifts only above 1470.
- ✅ This unit has no touch strip and no wheel, so the new driver does not support them.
- The old driver ignores movement within a 6 pt box after pen down. This keeps a tap still.

## Old settings
In `~/Library/Containers/PenYee.TabletDriver/Data/Library/`. Pen button 1 (`4096`) = right click. Pen button 2 (`8192`) = `⌘Z`. Rotation 0°, area 1352 × 878.

## Rebuild the decompiler
Craft Anything has Ghidra 12.1.4 and JDK 21 in `~/Library/Application Support/craft-anything/engines/`. It has no Apple Silicon decompiler. In a copy, run `make -j6 ghidra_opt ARCH_TYPE="-arch arm64"` in `Ghidra/Features/Decompiler/src/decompile/cpp`, then copy `ghidra_opt` to `Ghidra/Features/Decompiler/os/mac_arm_64/decompile`.
