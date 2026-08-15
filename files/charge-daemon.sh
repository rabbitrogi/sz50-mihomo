#!/bin/sh
# charge-daemon: raise charger input current limit on weak (SDP) USB host ports.
# The SZ50 firmware politely caps input at 500mA when the port enumerates as
# SDP, which cannot sustain the 5G modem + mihomo (~1.1A under load). This
# daemon re-raises the limit so the battery keeps positive net current while
# the mifi is plugged into a PC/data port.
#
# Gating: enforcement ONLY while the charger IC detects the port as
# SDP/Unknown (plain data port). On a dedicated charger (DCP) or a BC1.2
# charging hub port (CDP) the driver already negotiates a higher limit by
# itself and we must NOT pull it back down.
#
# Config: /mnt/userdata/charge-limit.txt (microamps), default 800000
#   (measured: net positive under full mihomo load on a PC USB port)
# Log:   /mnt/userdata/charge-daemon.log
CHG=/sys/class/power_supply/sgm4154x-charger
LIMIT_FILE=/mnt/userdata/charge-limit.txt
LOG=/mnt/userdata/charge-daemon.log
PIDF=/tmp/charge-daemon.pid

# single-instance guard: pidfile pid alive AND not ourselves
if [ -f "$PIDF" ]; then
    P=$(cat "$PIDF" 2>/dev/null)
    if [ -n "$P" ] && [ "$P" != "$$" ] && kill -0 "$P" 2>/dev/null; then
        exit 0
    fi
fi
echo $$ > "$PIDF"

[ -f "$LIMIT_FILE" ] || echo 800000 > "$LIMIT_FILE"

# $1 = usb_type string; return 0 (true) if a real charging port (do not touch)
is_charging_port() {
    UT="$1"
    ACTIVE=$(echo "$UT" | grep -o '\[[A-Za-z0-9]*\]' | tr -d '[]' | sed -n 1p)
    if [ -n "$ACTIVE" ]; then
        case "$ACTIVE" in
            DCP|CDP|Apple|TypeC|PD|HVDCP|ACA) return 0 ;;
        esac
    else
        case "$UT" in *DCP*|*CDP*|*HVDCP*) return 0 ;; esac
    fi
    return 1
}

LAST_MODE=""
while true; do
    TARGET=$(cat "$LIMIT_FILE" 2>/dev/null)
    CUR=$(cat "$CHG/input_current_limit" 2>/dev/null)
    UT=$(cat "$CHG/usb_type" 2>/dev/null)
    if is_charging_port "$UT"; then
        MODE="passthrough"
    else
        MODE="enforce"
    fi
    if [ "$MODE" != "$LAST_MODE" ]; then
        echo "$(date '+%F %T') port='$UT' mode=$MODE" >> "$LOG"
        LAST_MODE="$MODE"
    fi
    if [ "$MODE" = "enforce" ] && [ -n "$TARGET" ] && [ -n "$CUR" ] && [ "$TARGET" != "$CUR" ]; then
        if echo "$TARGET" > "$CHG/input_current_limit" 2>/dev/null; then
            echo "$(date '+%F %T') $CUR -> $TARGET" >> "$LOG"
        fi
    fi
    if [ -f "$LOG" ]; then
        N=$(wc -l < "$LOG")
        if [ "$N" -gt 50 ]; then tail -n 20 "$LOG" > "$LOG.t" && mv "$LOG.t" "$LOG"; fi
    fi
    sleep 20
done
