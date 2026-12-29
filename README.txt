SilTech Industries - Flash Tool
================================

Production firmware flashing tool for factory workers.
Just select a device, then press ENTER to flash. Repeat.


HOW TO USE
----------
1. Put device firmware folders in firmware\ folder
   Each folder needs: firmware.bin + bootloader.bin + partitions.bin

   Example:
     firmware\
       BusLog_4G_v2\
         bootloader.bin
         partitions.bin
         firmware.bin
       BusLog_4G_Lite\
         bootloader.bin
         partitions.bin
         firmware.bin

2. Double-click flash.bat
3. Select device type (number)
4. Connect device via USB
5. Press ENTER to flash
6. Watch serial output for errors
7. Press Q + Enter to stop monitor
8. Disconnect, connect next device
9. Press ENTER to flash again
10. Repeat!


WHAT IT DOES
------------
- Detects USB adapter automatically
- Flashes bootloader + partitions + app (if all files present)
- Flashes app-only if bootloader/partitions missing
- Hard resets device after flash
- Starts serial monitor automatically
- Counts successful/failed flashes
- Logs everything to logs\ folder


REQUIREMENTS
------------
- Windows 10/11
- CH340 or CP2102 USB-to-serial adapter
- USB driver installed (CH340: wch-ic.com/downloads)


TROUBLESHOOTING
---------------
"No USB adapter detected"
  -> Install CH340 driver
  -> Try different USB port

"Flash failed"
  -> Hold BOOT button while flashing
  -> Check TX/RX/GND wires
  -> Try again

"Monitor shows garbage"
  -> Normal on first boot sometimes
  -> Wait for device to finish init

RASPBERRY PI / LINUX
--------------------
Same flow as flash.bat, using flash.sh + monitor.py and the same firmware\ folder.

Setup (once):  pip install esptool pyserial   (user must be in the dialout group)
Run:           ./flash.sh        (opens inside tmux if installed)

- ENTER = flash next device, M = monitor only (no flash/reset), X = exit
- Q + Enter stops the monitor, R + Enter resets the device
- Scroll back: Ctrl+B then [  (PageUp/arrows, q to exit)
- Chip (ESP32 / ESP32-S3) is read from bootloader.bin, same as flash.bat
- Logs: logs/flash_DATE.log, logs/batch_DATE.csv (one row per unit with MAC),
        logs/units/<MAC>_<date>_<time>.log (full serial log per unit)
