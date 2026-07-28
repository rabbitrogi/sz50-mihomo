#!/bin/bash
# block-autoshutdown.sh — Block fyapp vendor auto-shutdown on SZ50
# Replaces /sbin/poweroff (symlink only) with a logging no-op wrapper.
# Survives config rewrites + cloud pushes (execution path, not config-dependent).
# Reversible.
set -euo pipefail
ADB="adb"
SERIAL="${1:-}"
if [ -n "$SERIAL" ]; then ADB="adb -s $SERIAL"; fi

cat <<'WRAPPER' | $ADB shell "cat > /mnt/data/fy/poweroff_wrapper.sh && chmod +x /mnt/data/fy/poweroff_wrapper.sh"
#!/bin/sh
REAL=/sbin/poweroff.sysvinit
LOG=/mnt/data/fy/poweroff_block.log
{
  echo "===== $(date '+%Y-%m-%d %H:%M:%S') ====="
  echo "argv: $*"
  echo "caller pid: $PPID"
  ps 2>/dev/null | grep -E "fyapp| $PPID "
  [ -f /mnt/data/fy/config/commoncfg ] && { echo "-- cfg --"; grep -E "shutdown_time|wifiidle|offline_time|boot_time" /mnt/data/fy/config/commoncfg; }
  echo -n "wificlients: "; cat /mnt/data/fy/config/wificlients 2>/dev/null
  echo -n "battery: "; cat /sys/class/power_supply/battery/capacity 2>/dev/null; echo -n "% @ "; cat /sys/class/power_supply/battery/voltage_now 2>/dev/null; echo -n " uV, cur="; cat /sys/class/power_supply/battery/current_now 2>/dev/null
  echo -n "uptime(s): "; cut -d. -f1 /proc/uptime 2>/dev/null
} >> "$LOG" 2>&1
if [ -e /mnt/data/fy/allow_poweroff ]; then
  echo "ALLOW: real poweroff" >> "$LOG"
  rm -f /mnt/data/fy/allow_poweroff
  exec "$REAL" "$@"
fi
echo "BLOCKED: device stays up" >> "$LOG"
exit 0
WRAPPER

$ADB shell "mount -o remount,rw / && rm -f /sbin/poweroff && ln -s /mnt/data/fy/poweroff_wrapper.sh /sbin/poweroff && mount -o remount,ro /"
echo "Poweroff wrapper installed."
echo "To revert: adb shell 'mount -o remount,rw / && rm /sbin/poweroff && ln -s /sbin/poweroff.sysvinit /sbin/poweroff && mount -o remount,ro /'"
