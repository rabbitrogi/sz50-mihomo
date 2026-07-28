#!/bin/sh
REDIR_PORT=7892
DNS_PORT=7874
CLIENT_NET=192.168.0.0/24

iptables -t nat -D PREROUTING -s $CLIENT_NET -j MIHOMO 2>/dev/null
iptables -t nat -F MIHOMO 2>/dev/null
iptables -t nat -X MIHOMO 2>/dev/null

iptables -t nat -N MIHOMO

iptables -t nat -A MIHOMO -p udp --dport 53 -j REDIRECT --to-ports $DNS_PORT
iptables -t nat -A MIHOMO -p tcp --dport 53 -j REDIRECT --to-ports $DNS_PORT

for net in 0.0.0.0/8 10.0.0.0/8 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4; do
    iptables -t nat -A MIHOMO -d $net -j RETURN
done

iptables -t nat -A MIHOMO -p tcp -j REDIRECT --to-ports $REDIR_PORT

iptables -t nat -I PREROUTING 1 -s $CLIENT_NET -j MIHOMO

echo "=== MIHOMO rules installed ==="
iptables -t nat -S MIHOMO
echo "=== PREROUTING hook ==="
iptables -t nat -S PREROUTING
