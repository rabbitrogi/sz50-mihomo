#!/bin/bash
# charge-boost.sh — Raise USB input current limit on PC/data ports (SDP)
# The SZ50 firmware politely caps charger input at 500mA when the USB port
# enumerates as SDP (plain data port). 500mA cannot sustain the 5G modem +
# mihomo (~1.1A under load) → net battery drain while USB-tethered to a PC
# (see docs/lessons-learned.md #3). This installs a small daemon that
# re-raises the input limit ONLY while the port is SDP/Unknown; on a real
# charger (DCP) or BC1.2 charging hub (CDP) it stays out of the way.
#
# Default target: 800000 uA (net-positive battery current under full mihomo
# load, measured). PC USB ports physically tolerate this: USB-IF board design
# guidance rates single-port protection at 1.5A+ trip, typical polyfuse holds
# 750mA — but this exceeds the BC1.2 "polite" 500mA envelope, so use judgement.
#
# Config: /mnt/userdata/charge-limit.txt (microamps)
# Uninstall: adb shell "mount -o remount,rw / && rm /etc/rc5.d/S98charge-daemon
#            /etc/init.d/charge-daemon && mount -o remount,ro /";
#            adb shell "kill \$(cat /tmp/charge-daemon.pid)"
set -euo pipefail
ADB="adb"
SERIAL="${1:-}"
if [ -n "$SERIAL" ]; then ADB="adb -s $SERIAL"; fi
SCRIPT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"

echo "=== [1/3] Push charge-daemon + default config ==="
$ADB push "${SCRIPT_DIR}/files/charge-daemon.sh" /mnt/userdata/charge-daemon.sh
$ADB push "${SCRIPT_DIR}/files/init.charge" /tmp/init.charge
$ADB shell "chmod 755 /mnt/userdata/charge-daemon.sh; [ -f /mnt/userdata/charge-limit.txt ] || echo 800000 > /mnt/userdata/charge-limit.txt"

echo "=== [2/3] Install boot autostart (SysV init, same pattern as init.mihomo) ==="
$ADB shell "mount -o remount,rw / && \
    cp /tmp/init.charge /etc/init.d/charge-daemon && \
    chmod 755 /etc/init.d/charge-daemon && \
    ln -sf ../init.d/charge-daemon /etc/rc5.d/S98charge-daemon && \
    mount -o remount,ro / && \
    echo 'Autostart installed: /etc/rc5.d/S98charge-daemon'"

echo "=== [3/3] Start + verify ==="
$ADB shell "/etc/init.d/charge-daemon start; sleep 3"
PID=$($ADB shell "cat /tmp/charge-daemon.pid" 2>/dev/null | tr -d '\r\n')
if [ -z "$PID" ] || ! $ADB shell "ls /proc/$PID" >/dev/null 2>&1; then
    echo "ERROR: charge-daemon not running. Check /mnt/userdata/charge-daemon.log"
    exit 1
fi
echo "charge-daemon PID: $PID"
$ADB shell "echo port: \$(cat /sys/class/power_supply/sgm4154x-charger/usb_type); \
    echo input_current_limit: \$(cat /sys/class/power_supply/sgm4154x-charger/input_current_limit); \
    tail -2 /mnt/userdata/charge-daemon.log"

echo ""
echo "Charge boost installed. On SDP/Unknown ports the input limit is forced"
echo "to /mnt/userdata/charge-limit.txt (default 800000 uA) every 20s."
echo "Change target: adb shell 'echo 1500000 > /mnt/userdata/charge-limit.txt'"
echo "(e.g. when using a Type-C power/signal splitter fed by a 2A charger)"
