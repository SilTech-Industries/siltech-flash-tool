#!/usr/bin/env python3
"""SilTech serial monitor (Linux). Same behaviour as monitor.ps1.
Usage: monitor.py <port> [logfile] [device] [mac]
  R + Enter = reset device, Q + Enter = quit, other text + Enter = send to device.
"""
import os, re, select, sys, time
from datetime import datetime
import serial

port_name = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"
log_path = sys.argv[2] if len(sys.argv) > 2 else f"logs/monitor_{datetime.now():%Y-%m-%d}.log"
device = sys.argv[3] if len(sys.argv) > 3 else ""
mac = sys.argv[4] if len(sys.argv) > 4 else ""
BAUD = 115200

RED, YEL, CYN, GRN, RST = "\033[31m", "\033[33m", "\033[36m", "\033[32m", "\033[0m"

time.sleep(2)  # let the device boot after hard reset
os.makedirs(os.path.dirname(log_path) or ".", exist_ok=True)
log = open(log_path, "a", buffering=1, encoding="utf-8")

ser = serial.Serial()
ser.port, ser.baudrate, ser.timeout = port_name, BAUD, 0
ser.dtr = False
ser.rts = False
try:
    ser.open()
except Exception as e:
    print(f"{RED}  [ERROR] Cannot open {port_name}: {e}{RST}")
    time.sleep(2)
    sys.exit(1)

def ts():
    return datetime.now().strftime("%H:%M:%S.%f")[:-3]

print(f"\n{GRN}  ================================================")
print(f"   Serial Monitor - {port_name} @ {BAUD}")
print(f"{YEL}   R + Enter = Reset  |  Q + Enter = Quit{GRN}")
print(f"  ================================================{RST}\n")
log.write(f"\n=== Monitor {datetime.now():%Y-%m-%d %H:%M:%S} on {port_name} device={device} mac={mac} ===\n")

buf = b""
lines = 0
try:
    while True:
        data = ser.read(4096)
        if data:
            buf += data
            while b"\n" in buf:
                raw, buf = buf.split(b"\n", 1)
                line = raw.decode("utf-8", "replace").rstrip("\r")
                if not line:
                    continue
                disp = f"[{ts()}] {line}"
                if re.search(r"\[E\]|\[ERROR\]|ERROR", line):
                    print(RED + disp + RST)
                elif re.search(r"\[W\]|\[WARN\]|WARNING", line):
                    print(YEL + disp + RST)
                elif re.search(r"WiFi|MQTT|connected|IP:|OTA|version|MAC|Serial:", line):
                    print(CYN + disp + RST)
                else:
                    print(disp)
                log.write(disp + "\n")
                lines += 1
        r, _, _ = select.select([sys.stdin], [], [], 0.05)
        if r:
            cmd = sys.stdin.readline().strip()
            if cmd.lower() == "q":
                break
            if cmd.lower() == "r":
                print(f"{YEL}  Resetting device...{RST}")
                ser.dtr = False
                ser.rts = True
                time.sleep(0.1)
                ser.rts = False
                log.write(f"[{ts()}] >> RESET\n")
            elif cmd:
                ser.write((cmd + "\n").encode())
                print(f"{YEL}[{ts()}] >> {cmd}{RST}")
                log.write(f"[{ts()}] >> {cmd}\n")
except KeyboardInterrupt:
    pass
finally:
    ser.close()
    log.write(f"=== Stopped {datetime.now():%Y-%m-%d %H:%M:%S} ({lines} lines) ===\n")
    log.close()
    print(f"\n{CYN}  Monitor stopped. ({lines} lines){RST}\n")
