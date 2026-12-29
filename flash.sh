#!/bin/bash
# ============================================================
#  SilTech Industries - Flash Tool (Raspberry Pi / Linux)
#  Same flow as flash.bat on Windows:
#   - Select device once, then ENTER to flash repeatedly
#   - Full flash: bootloader + partitions + app
#   - Auto hard-reset + serial monitor after each flash
#   - Q + Enter stops the monitor, ENTER flashes the next device
#  Logs: logs/flash_YYYY-MM-DD.log      (one line per flash)
#        logs/batch_YYYY-MM-DD.csv      (date,time,device,port,mac,result,monitor_log)
#        logs/units/<MAC>_<time>.log    (full serial log per unit)
# ============================================================

cd "$(dirname "$(readlink -f "$0")")" || exit 1

# Run inside tmux so the operator can scroll back (Ctrl+B then [ ; q to exit)
if [ -z "$TMUX" ] && command -v tmux >/dev/null; then
    exec tmux new-session -A -s flashtool "$(readlink -f "$0")"
fi
ESPTOOL="python3 -m esptool"
G='\033[1;32m'; R='\033[1;31m'; Y='\033[1;33m'; C='\033[1;36m'; N='\033[0m'

find_port() {
    PORTS=( $(ls /dev/ttyUSB* /dev/ttyACM* 2>/dev/null) )
    if [ ${#PORTS[@]} -eq 0 ]; then PORT=""; return; fi
    if [ ${#PORTS[@]} -eq 1 ]; then PORT=${PORTS[0]}; return; fi
    # More than one adapter: keep the one already chosen if still present
    for p in "${PORTS[@]}"; do [ "$p" = "$PORT" ] && return; done
    echo -e "   ${Y}More than one USB adapter found:${N}"
    local i=1; for p in "${PORTS[@]}"; do echo "     $i. $p"; i=$((i+1)); done
    read -rp "   Select adapter number: " n
    PORT=${PORTS[$((n-1))]}
}

pause() { read -rp "   Press ENTER to continue..." _; }

# ── Startup ─────────────────────────────────────────────────
while true; do
    clear
    echo
    echo "  ===================================================="
    echo "   SilTech Industries - Flash Tool"
    echo "  ===================================================="
    echo
    PORT=""
    find_port
    if [ -z "$PORT" ]; then
        echo -e "   ${R}[ERROR] No USB adapter detected!${N}"
        echo "   Plug in the CH340/CP2102 cable and try again."
        echo; pause; continue
    fi
    echo -e "   ${G}[OK] USB Adapter: $PORT${N}"
    echo
    echo "   Available Devices:"
    echo "   ------------------"
    DEVS=()
    for d in firmware/*/; do
        d=${d%/}; name=${d#firmware/}
        [ -f "$d/firmware.bin" ] || continue
        DEVS+=("$name")
        tag=""
        [ -f "$d/bootloader.bin" ] && tag+="B" || tag+=" "
        [ -f "$d/partitions.bin" ] && tag+="P" || tag+=" "
        printf "     %2d. %s  [%sA]\n" ${#DEVS[@]} "$name" "$tag"
    done
    echo
    echo "   [B]=bootloader [P]=partitions [A]=app"
    echo
    if [ ${#DEVS[@]} -eq 0 ]; then
        echo -e "   ${R}[ERROR] No firmware found in firmware/${N}"; exit 1
    fi
    read -rp "   Select device number: " DEVNUM
    if ! [[ "$DEVNUM" =~ ^[0-9]+$ ]] || [ "$DEVNUM" -lt 1 ] || [ "$DEVNUM" -gt ${#DEVS[@]} ]; then
        echo -e "   ${R}[ERROR] Invalid selection!${N}"; sleep 2; continue
    fi
    DEVNAME=${DEVS[$((DEVNUM-1))]}
    break
done

FW=firmware/$DEVNAME
if [ -f "$FW/bootloader.bin" ] && [ -f "$FW/partitions.bin" ]; then FLASH_TYPE=FULL; else FLASH_TYPE=APP; fi

# Chip from bootloader header byte 12: 0 = ESP32 (bootloader at 0x1000), 9 = ESP32-S3 (at 0x0)
CHIP=auto; BL_OFFSET=0x1000
if [ -f "$FW/bootloader.bin" ]; then
    CHIP_ID=$(od -An -tu1 -j12 -N1 "$FW/bootloader.bin" | tr -d ' ')
    case "$CHIP_ID" in
        0) CHIP=esp32 ;;
        9) CHIP=esp32s3; BL_OFFSET=0x0 ;;
        *) echo -e "   ${R}[ERROR] Unknown chip in $FW/bootloader.bin (ID $CHIP_ID)${N}"; exit 1 ;;
    esac
fi

# 16 MB devices (same list as flash.bat)
FLASH_SIZE=detect
case "$DEVNAME" in
    BusLog_4G_v2|BusLog_4G_Lite|BusLog4G_Bat_C|BusLog4G_Bat_IO|BusLog4G_Bat_IO_v2|BusLog4G_Bat_IO_v3|BusLog_IO_UNI_v1) FLASH_SIZE=16MB ;;
esac

mkdir -p logs/units
COUNT=0; FAIL_COUNT=0

# ── Production loop ─────────────────────────────────────────
while true; do
    clear
    echo
    echo "  ===================================================="
    echo "   SilTech Flash Tool"
    echo "  ===================================================="
    echo
    echo "   Device:     $DEVNAME"
    echo "   Flash Mode: $FLASH_TYPE"
    echo "   Chip:       $CHIP"
    echo "   USB Port:   $PORT"
    echo
    echo -e "   Session:    ${G}$COUNT OK${N}  /  ${R}$FAIL_COUNT FAILED${N}"
    echo
    echo "  ===================================================="
    echo
    echo "     ENTER = Flash next device"
    echo "     M     = Monitor only (no flashing)"
    echo "     X     = Exit"
    echo
    echo "     Scroll up anytime: Ctrl+B then [   (PageUp/arrows, q to exit)"
    echo
    read -rp "   Press ENTER to flash: " ACTION
    [[ "$ACTION" =~ ^[xX]$ ]] && { echo; echo "   Session ended: $COUNT OK / $FAIL_COUNT FAILED"; exit 0; }

    if [[ "$ACTION" =~ ^[mM]$ ]]; then
        find_port
        if [ -z "$PORT" ]; then
            echo; echo -e "   ${R}[ERROR] No USB adapter detected!${N}"; echo; pause; continue
        fi
        DAY=$(date +%F); NOW=$(date +%H:%M:%S)
        CSV=logs/batch_$DAY.csv
        [ -f "$CSV" ] || echo "date,time,device,port,mac,result,monitor_log" > "$CSV"
        UNITLOG=logs/units/monitor_${DAY}_${NOW//:/}.log
        echo "$DAY,$NOW,$DEVNAME,$PORT,,MONITOR_ONLY,$UNITLOG" >> "$CSV"
        echo
        echo "   Monitor only - device is NOT flashed or reset."
        echo "   Q + Enter to stop, R + Enter to reset device"
        echo "  --------------------------------------------------------"
        python3 monitor.py "$PORT" "$UNITLOG" "$DEVNAME" ""
        continue
    fi

    find_port
    if [ -z "$PORT" ]; then
        echo; echo -e "   ${R}[ERROR] USB adapter disconnected! Plug it back in.${N}"; echo; pause; continue
    fi

    DAY=$(date +%F); NOW=$(date +%H:%M:%S)
    FLASHLOG=logs/flash_$DAY.log
    CSV=logs/batch_$DAY.csv
    [ -f "$CSV" ] || echo "date,time,device,port,mac,result,monitor_log" > "$CSV"
    TMP=$(mktemp)

    echo
    echo "  --------------------------------------------------------"
    echo -e "   ${Y}FLASHING $DEVNAME ... Do NOT unplug!${N}"
    echo "  --------------------------------------------------------"
    echo
    if [ "$FLASH_TYPE" = FULL ]; then
        $ESPTOOL --port "$PORT" --baud 460800 --chip $CHIP --after hard-reset \
          write-flash --flash-mode dio --flash-size $FLASH_SIZE \
          $BL_OFFSET  "$FW/bootloader.bin" \
          0x8000  "$FW/partitions.bin" \
          0x10000 "$FW/firmware.bin" 2>&1 | tee "$TMP"
    else
        $ESPTOOL --port "$PORT" --baud 460800 --chip $CHIP --after hard-reset \
          write-flash 0x10000 "$FW/firmware.bin" 2>&1 | tee "$TMP"
    fi
    RC=${PIPESTATUS[0]}
    MAC=$(grep -m1 -oiE 'MAC: *([0-9a-f]{2}:){5}[0-9a-f]{2}' "$TMP" | grep -oiE '([0-9a-f]{2}:){5}[0-9a-f]{2}' | tr 'A-F' 'a-f')
    [ -z "$MAC" ] && MAC=unknown
    rm -f "$TMP"

    if [ $RC -ne 0 ]; then
        FAIL_COUNT=$((FAIL_COUNT+1))
        echo
        echo -e "   ${R}########################################${N}"
        echo -e "   ${R}#         FLASH FAILED!                #${N}"
        echo -e "   ${R}#   Check cable and try again.         #${N}"
        echo -e "   ${R}########################################${N}"
        echo
        echo "[$DAY $NOW] FAIL #$FAIL_COUNT - $DEVNAME on $PORT MAC $MAC" >> "$FLASHLOG"
        echo "$DAY,$NOW,$DEVNAME,$PORT,$MAC,FLASH_FAIL," >> "$CSV"
        pause
        continue
    fi

    COUNT=$((COUNT+1))
    echo
    echo -e "   ${G}========================================${N}"
    echo -e "   ${G} FLASH OK!   #$COUNT   MAC $MAC${N}"
    echo -e "   ${G}========================================${N}"
    echo
    UNITLOG=logs/units/${MAC//:/}_${DAY}_${NOW//:/}.log
    echo "[$DAY $NOW] OK #$COUNT - $DEVNAME on $PORT MAC $MAC" >> "$FLASHLOG"
    echo "$DAY,$NOW,$DEVNAME,$PORT,$MAC,FLASH_OK,$UNITLOG" >> "$CSV"

    echo "   Starting monitor... (Q + Enter to stop, R + Enter to reset)"
    echo "  --------------------------------------------------------"
    echo
    python3 monitor.py "$PORT" "$UNITLOG" "$DEVNAME" "$MAC"
done
