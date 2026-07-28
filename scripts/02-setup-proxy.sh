#!/bin/bash
# 02-setup-proxy.sh — Install transparent proxy iptables rules + boot autostart
# Requires: 01-deploy-mihomo.sh completed
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE_DIR="/mnt/userdata/mihomo"
ADB="adb"
SERIAL="${1:-}"
if [ -n "$SERIAL" ]; then ADB="adb -s $SERIAL"; fi

echo "=== [1/4] Push iptables setup script ==="
$ADB push "${SCRIPT_DIR}/files/iptables-setup.sh" "${DEVICE_DIR}/iptables-setup.sh"
$ADB shell "chmod 755 ${DEVICE_DIR}/iptables-setup.sh"

echo "=== [2/4] Push boot-start script (pidof guard + uplink wait) ==="
$ADB push "${SCRIPT_DIR}/files/boot-start.sh" "${DEVICE_DIR}/boot-start.sh"
$ADB shell "chmod 755 ${DEVICE_DIR}/boot-start.sh"

echo "=== [3/4] Start mihomo (single instance, detached) ==="
$ADB shell "setsid ${DEVICE_DIR}/mihomo -d ${DEVICE_DIR} -f ${DEVICE_DIR}/config.yaml </dev/null >>${DEVICE_DIR}/mihomo.log 2>&1 &"
sleep 8
PID=$($ADB shell "pidof mihomo" 2>/dev/null | tr -d '\r\n')
if [ -z "$PID" ]; then
    echo "ERROR: mihomo not running. Check ${DEVICE_DIR}/mihomo.log"
    exit 1
fi
echo "mihomo PID: $PID"

echo "=== [4/4] Apply iptables transparent proxy rules ==="
$ADB shell "sh ${DEVICE_DIR}/iptables-setup.sh"

echo ""
echo "=== [5/5] Install boot autostart (SysV init) ==="
$ADB push "${SCRIPT_DIR}/files/init.mihomo" /mnt/userdata/mihomo/init.mihomo
$ADB shell "mount -o remount,rw / && \
    cp /mnt/userdata/mihomo/init.mihomo /etc/init.d/mihomo && \
    chmod 755 /etc/init.d/mihomo && \
    ln -sf ../init.d/mihomo /etc/rc5.d/S99mihomo && \
    mount -o remount,ro / && \
    echo 'Autostart installed: /etc/rc5.d/S99mihomo'"

echo ""
echo "=== Proxy setup complete ==="
echo "Next: run 03-verify.sh to confirm github works through the proxy"
