#!/usr/bin/env python3
import struct, sys, time, select

dev = sys.argv[1] if len(sys.argv) > 1 else "/dev/input/event0"
dur = float(sys.argv[2]) if len(sys.argv) > 2 else 40.0
FMT = "llHHi"
SZ = struct.calcsize(FMT)

names = {
    0x00: "SYN", 0x01: "KEY", 0x03: "ABS",
}
abs_names = {
    0x00: "ABS_X", 0x01: "ABS_Y", 0x2f: "MT_SLOT",
    0x35: "MT_POS_X", 0x36: "MT_POS_Y",
    0x37: "MT_TRACKING_ID", 0x39: "MT_TRACKING",
    0x30: "MT_TOUCH_MAJOR", 0x31: "MT_TOUCH_MINOR",
    0x3a: "MT_PRESSURE", 0x28: "MT_WIDTH_MAJOR",
    0x3c: "BTN_TOOL", 0x3d: "BTN_TOOL2",
}
key_names = {0x14a: "BTN_TOUCH", 0x145: "BTN_TOOL_FINGER", 0x110: "BTN_LEFT"}

f = open(dev, "rb")
print("capture start %s for %.0fs" % (dev, dur), flush=True)
end = time.time() + dur
slot = 0
count = 0
while time.time() < end:
    r, _, _ = select.select([f], [], [], 0.5)
    if not r:
        continue
    data = f.read(SZ)
    if not data or len(data) < SZ:
        continue
    sec, usec, typ, code, val = struct.unpack(FMT, data)
    count += 1
    t = sec + usec / 1e6
    if typ == 3:
        if code == 0x2f:
            slot = val
        print("%.3f ABS slot=%d %-14s = %d" % (t, slot, abs_names.get(code, hex(code)), val), flush=True)
    elif typ == 1:
        print("%.3f KEY %-18s = %d" % (t, key_names.get(code, hex(code)), val), flush=True)
    elif typ == 0:
        print("%.3f SYN" % t, flush=True)
print("capture done, %d events" % count, flush=True)
