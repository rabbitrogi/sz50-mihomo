# sz50-mihomo

Install [mihomo](https://github.com/MetaCubeX/mihomo) (Clash.Meta) as a **transparent proxy** on a UNISOC SZ50 mobile WiFi hotspot, so that any device connecting to the hotspot's WiFi can access proxied sites (e.g. github.com) with **zero client-side configuration**.

## What This Does

- Deploys mihomo on the SZ50 (embedded Linux, UNISOC udx710, aarch64)
- Sets up iptables transparent proxy: hotspot clients' TCP → mihomo redir-port, DNS → mihomo DNS
- Auto-starts on boot with single-instance guard (prevents OOM from duplicate mihomo on 209MB RAM)
- Optional: blocks fyapp vendor auto-shutdown, enables wireless adb, deploys zashboard web UI, raises USB input current on PC data ports (charge-boost)

## Target Device

| Spec | Value |
|---|---|
| Chip | UNISOC udx710 (Marlin) |
| Arch | aarch64 (ARMv8) |
| OS | Embedded Linux 4.14.98, BusyBox v1.27.2 |
| RAM | 209MB + 131MB swap |
| Rootfs | UBIFS read-only (`mount -o remount,rw /` works, persists) |
| Persistent RW | `/mnt/userdata` (44MB, shared with /mnt/data /home /var) |
| Network | `tether` bridge 192.168.0.1/24 (wlan0 + usb0 + sipa_usb0); uplink `sipa_eth0` (cellular) |
| DHCP | Served by modem firmware (AT+SPDHCPCFG), NOT a userspace daemon |
| Access | adb (USB or network 192.168.0.1:5555) |

## Prerequisites

1. **adb access** to the SZ50 (USB cable or wireless adb on 192.168.0.1:5555)
2. A **mihomo/clash config** (your proxy subscription) — see `files/config-template.yaml`
3. A Linux/Mac machine to run the deployment scripts from

## Quick Start

```bash
git clone git@github.com:rabbitrogi/sz50-mihomo.git
cd sz50-mihomo

# 1. Check device is ready
adb shell "uname -m"   # should say aarch64

# 2. Put your clash config in place
cp files/config-template.yaml files/config.yaml
# Edit files/config.yaml: add your proxy nodes, set external-controller secret

# 3. Deploy everything
./scripts/01-deploy-mihomo.sh
./scripts/02-setup-proxy.sh

# 4. Verify
./scripts/03-verify.sh
```

After deployment, any device connecting to the SZ50's WiFi can transparently access sites routed through mihomo — github.com works out of the box.

## Repo Structure

```
scripts/
  01-deploy-mihomo.sh      Download + push binary, geo data, config, rule-providers
  02-setup-proxy.sh        Install iptables transparent proxy + boot autostart
  03-verify.sh             End-to-end verification (github 200, memory, stress test)
  optional/
    block-autoshutdown.sh  Block fyapp vendor auto-shutdown (poweroff wrapper)
    enable-wifi-adb.sh     Enable wireless adb (RSA key authorization)
    deploy-ui.sh           Deploy zashboard web dashboard
    charge-boost.sh        Raise USB input current on PC data ports (SDP 500mA → 800mA)
files/
  config-template.yaml     mihomo config template (fill in your subscription)
  iptables-setup.sh        Transparent proxy iptables rules (MIHOMO chain)
  boot-start.sh            Boot script with pidof guard + uplink wait
  init.mihomo              SysV init thin wrapper
  charge-daemon.sh         Charge-boost daemon (usb_type-gated, single-instance)
  init.charge              SysV init thin wrapper for charge-daemon
docs/
  device-architecture.md   UNISOC udx710 internals, UBIFS, connmand, modem DHCP
  lessons-learned.md       Pitfalls: OOM, gadget endpoint exhaustion, charger power
  wireless-adb.md          How to enable persistent wireless adb
```

## Lessons Learned

See [`docs/lessons-learned.md`](docs/lessons-learned.md) for the full list of pitfalls encountered during development, including:
- **OOM**: never restart mihomo repeatedly on 209MB RAM — the startup memory spike kills system daemons
- **USB gadget**: RNDIS+ECM dual-mode exhausts dwc3 endpoints ("No Resource" → STALL → reboot loop)
- **Power**: USB 2.0 data port (500mA) can't sustain a 5G modem — use a dedicated ≥2A charger, or install charge-boost to raise SDP input to 800mA while USB-tethered
- **fyapp**: vendor daemon auto-shuts-down on WiFi idle (30min no clients) or scheduled timer
- **Re-deploy**: never adb-push a binary over a running mihomo — it truncates the live binary and the deleted inode holds ~14MB flash (see lesson #10)
- **Firmware variants**: 4d42 units have no USB adb — use `adb connect 192.168.0.1:5555` (see lesson #11)
