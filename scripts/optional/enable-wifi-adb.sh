#!/bin/bash
# enable-wifi-adb.sh — Enable wireless adb on SZ50 (RSA key authorization)
# The SZ50's adbd requires RSA key auth for network adb, but has no /data
# partition to store authorized keys. This script creates /data/adb/adb_keys
# with the host machine's adb public key, making network adb work after reboot.
set -euo pipefail
ADB="adb"
SERIAL="${1:-}"
if [ -n "$SERIAL" ]; then ADB="adb -s $SERIAL"; fi

KEYFILE="${HOME}/.android/adbkey.pub"
if [ ! -f "$KEYFILE" ]; then
    echo "ERROR: No adbkey.pub found at $KEYFILE"
    echo "Run 'adb shell id' once via USB first to generate it."
    exit 1
fi

echo "=== Push host adb pubkey to device ==="
$ADB shell "mount -o remount,rw / && mkdir -p /data/adb /data/misc/adb && echo RW_OK"
$ADB push "$KEYFILE" /data/adb/adb_keys
$ADB shell "cp /data/adb/adb_keys /data/misc/adb/adb_keys 2>/dev/null; mount -o remount,ro /"

echo "=== Reboot device to load keys ==="
echo "After reboot, wireless adb will work: adb connect 192.168.0.1:5555"
echo "Rebooting in 3s..."
sleep 3
$ADB reboot
echo "Device rebooting. Wait ~90s, then: adb connect 192.168.0.1:5555"
