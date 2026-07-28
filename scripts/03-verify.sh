#!/bin/bash
# 03-verify.sh — End-to-end verification of mihomo transparent proxy
set -euo pipefail

ADB="adb"
SERIAL="${1:-}"
if [ -n "$SERIAL" ]; then ADB="adb -s $SERIAL"; fi
D="/mnt/userdata/mihomo"

echo "=== [1/5] mihomo process ==="
$ADB shell "pidof mihomo || echo NOT_RUNNING"

echo "=== [2/5] Explicit proxy test (device-side curl) ==="
$ADB shell "curl -x http://user:password@127.0.0.1:7893 -s -o /dev/null -w 'github=%{http_code} t=%{time_total}s\n' -m 20 https://github.com" 2>/dev/null || echo "curl failed"

echo "=== [3/5] iptables MIHOMO rules ==="
$ADB shell "iptables -t nat -S PREROUTING 2>/dev/null | grep MIHOMO; iptables -t nat -S MIHOMO 2>/dev/null | grep -c REDIRECT"

echo "=== [4/5] Memory health ==="
$ADB shell "free -m 2>/dev/null | grep -E 'Mem|Swap'; grep VmRSS /proc/\$(pidof mihomo)/status 2>/dev/null"

echo "=== [5/5] Autostart persistence ==="
$ADB shell "ls -la /etc/rc5.d/S99mihomo 2>/dev/null; ls -la /etc/init.d/mihomo 2>/dev/null"

echo ""
echo "=== Verification complete ==="
echo "If github=200 above, the transparent proxy is working."
echo "Connect a device to the SZ50 WiFi and try https://github.com — it should load without any proxy config."
