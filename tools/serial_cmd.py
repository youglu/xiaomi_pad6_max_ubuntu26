#!/usr/bin/env python3
"""通过 USB 串口控制台执行一条命令，过滤回显并返回输出。"""
import serial, sys, time

dev = "/dev/ttyACM0"
cmd = sys.argv[1] if len(sys.argv) > 1 else "uname -r"
wait = float(sys.argv[2]) if len(sys.argv) > 2 else 8.0

s = serial.Serial(dev, 115200, timeout=0.2)
time.sleep(0.3)
s.reset_input_buffer()

# 关闭回显，避免串口把输入原样打回来
s.write(b"stty -echo\n")
time.sleep(0.5)
s.read(8192)

s.reset_input_buffer()
s.write((cmd + "\n").encode())
end = time.time() + wait
buf = b""
while time.time() < end:
    data = s.read(4096)
    if data:
        buf += data
s.write(b"stty echo\n")
time.sleep(0.2)
s.close()

text = buf.decode(errors="replace")
# 去掉 ANSI/光标控制序列
import re
text = re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", text)
text = re.sub(r"\x1b\][^\x07]*\x07", "", text)
print(text)
