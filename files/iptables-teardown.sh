#!/bin/sh
# iptables-teardown.sh — Remove MIHOMO transparent proxy rules
CLIENT_NET=192.168.0.0/24
iptables -t nat -D PREROUTING -s $CLIENT_NET -j MIHOMO 2>/dev/null
iptables -t nat -F MIHOMO 2>/dev/null
iptables -t nat -X MIHOMO 2>/dev/null
echo "MIHOMO rules removed"
