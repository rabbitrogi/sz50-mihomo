#!/bin/sh
D=/mnt/userdata/mihomo
LOG=$D/boot.log

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

# Single-instance guard: this device has only 209MB RAM. A second mihomo
# during the startup memory spike (parsing ChinaMax 3MB + 11 providers + mmdb)
# triggers the OOM killer, which takes down ofonod/connmand and drops the
# cellular/hotspot link. Never start a second instance.
if pidof mihomo >/dev/null 2>&1; then
    log "mihomo already running ($(pidof mihomo)), skip"
    exit 0
fi

# Wait for the cellular uplink before launching mihomo (it needs sipa_eth0 to reach proxies).
i=0
while [ $i -lt 90 ]; do
    ip addr show sipa_eth0 2>/dev/null | grep -q 'inet ' && break
    sleep 1; i=$((i+1))
done
echo "uplink ready after ${i}s" >> "$LOG"
sleep 3

setsid "$D/mihomo" -d "$D" -f "$D/config.yaml" </dev/null >>"$D/mihomo.log" 2>&1 &
echo "mihomo launched pid=$!" >> "$LOG"
sleep 6
sh "$D/iptables-setup.sh" >> "$LOG" 2>&1
echo "=== $(date) boot-start done ===" >> "$LOG"
