# Lessons Learned — SZ50 mihomo Deployment

## 1. OOM from Repeated mihomo Restarts (CRITICAL)

**Symptom**: Device loses cellular + WiFi hotspot after repeated mihomo restarts; requires physical power-cycle.

**Root cause**: mihomo's startup has a memory spike (~100MB+) from parsing large rule files (ChinaMax 3MB YAML, 11 rule-providers, 7.6MB country.mmdb). On 209MB RAM, a second instance during the spike exceeds available memory → kernel OOM killer → kills ofonod (cellular) and/or connmand (hotspot) → device loses all connectivity.

**Fix**: `boot-start.sh` has a `pidof` single-instance guard at the top. If mihomo is already running, it exits immediately. NEVER restart mihomo without checking first. Use `/etc/init.d/mihomo restart` (which goes through the pidof guard), not manual `killall mihomo; mihomo &`.

**Recovery**: Physical power-cycle the device. On boot, the init script starts a single mihomo instance cleanly.

---

## 2. USB Gadget RNDIS+ECM Dual-Mode → Reboot Loop

**Symptom**: Device enters boot loop after adding ECM function alongside RNDIS.

**Root cause**: The UNISOC dwc3 USB controller has limited endpoint resources. RNDIS uses 3 endpoints (2 bulk + 1 interrupt), ECM uses 2 bulk. Combined (5+ endpoints) exceeds the controller's allocation → "No Resource" error → endpoint STALL → kernel panic or watchdog reboot. The conflict is triggered when a USB host connects and the gadget tries to enumerate both functions simultaneously.

**Evidence**: `dmesg` shows `dwc3_send_gadget_ep_cmd cmd status error: No Resource` followed by `dwc3_ep0_stall_and_restart`.

**Resolution**: Use RNDIS-only (default). ECM-only works for data but connmand re-adds RNDIS on USB connect → conflict → reboot. There is no way to run both simultaneously on this hardware.

---

## 3. Power Supply — USB 2.0 Port Insufficient

**Symptom**: Battery stuck at ~51%, net-discharging, device auto-shuts-down every few days.

**Root cause**: USB 2.0 data ports enumerate at 500mA max. The 5G modem + WiFi AP draws 500mA-2A depending on activity. 500mA input < average consumption → net battery drain → eventually hits low-voltage threshold → fyapp triggers shutdown.

**Evidence**: `input_current_limit = 500000` (500mA), `current_now = -41000` (-41mA discharge), battery capacity falling from 51% → 31%.

**Fix**: Use a dedicated ≥5V/2A charger (or USB-C PD source). After switching: `ac online=1`, `input_current_limit=2200000` (2.2A), `charge_type=Fast`, battery recovering.

**Key insight**: The SZ50's USB controller is USB 2.0 (high-speed), so it ALWAYS enumerates at 500mA regardless of cable/port. Only a dedicated charger (which provides power independent of USB enumeration) solves this. Changing cables or ports does NOT help.

**Update — software fix for USB-tethered use (`scripts/optional/charge-boost.sh`)**: the 500mA cap turns out to be a firmware *policy*, not a hardware limit. `input_current_limit` is a writable sysfs node (root adb). Raising it on an SDP port keeps net battery current positive even under full mihomo load (measured on device):

| input limit | battery current, idle | battery current, full mihomo load (245MB download through crypto) |
|---|---|---|
| 500mA (stock) | -80 ~ -130mA | -100 ~ -140mA (net drain) |
| 700mA | — | -56 ~ -79mA (still draining) |
| 800mA | +430mA (charger IC caps at ~480mA) | **+38 ~ +72mA (net positive)** |
| 1.5A (splitter/charger) | +455mA | +377 ~ +391mA |

Full mihomo load draws ~1.1A @ 3.8V (mihomo crypto + 5G modem + WiFi AP). 800mA is the sweet spot for PC ports: PC board designs per USB-IF guidance rate single-port overcurrent protection at ≥1.5A trip (typical polyfuse: 750mA hold / 1.5A trip), so 800mA is physically safe on typical boards — though it exceeds the BC1.2 "polite" 500mA envelope.

The installed daemon re-raises the limit every 20s **only while the charger IC detects the port as SDP/Unknown** (`usb_type` bracket field). On DCP (dedicated charger) or CDP (BC1.2 charging hub) it does not interfere with the driver's own higher negotiation. Cold-boot autostart via `/etc/rc5.d/S98charge-daemon` (verified: limit corrected 500→800mA within 20s of boot). The dedicated charger remains the best option when you don't need USB data; charge-boost covers the USB-tethered-to-PC case.

---

## 4. fyapp Auto-Shutdown (Idle + Timer)

**Symptom**: Device shuts down when no WiFi clients for 30+ minutes, or on a scheduled timer.

**Root cause**: The vendor daemon `fyapp` (in `/mnt/data/fy/`) has:
- `HOTSPOT | wifi idle mode, shutdown` — fires when `wificlients` is empty for `cfg_common_wifiidle_time` (1800s = 30min)
- `cfg_common_shutdown_time|1|24` — scheduled shutdown timer
- `SVR_UPDATE_SHUTDOWN` — cloud/provider can push shutdown

**Evidence**: The poweroff wrapper caught `caller pid: fyapp(3089)` calling `/sbin/poweroff` with empty `wificlients` in the config snapshot.

**Fix**: Replace `/sbin/poweroff` symlink with a logging no-op wrapper (`scripts/optional/block-autoshutdown.sh`). This blocks the software shutdown at the execution chokepoint. All triggers (idle, timer, cloud, battery) funnel through `poweroff`.

**Limitation**: The wrapper only blocks the `/sbin/poweroff` command. If fyapp escalates to `reboot()` syscall directly, the wrapper can't intercept it. Observed: fyapp did call poweroff (logged), but the device still went down via another path (likely reboot syscall). The most robust prevention is ensuring the device is well-powered (no low-battery trigger) + keeping clients connected (no idle trigger).

---

## 5. Wireless adb — RSA Key Authorization Required

**Symptom**: `adb connect 192.168.0.1:5555` → port open but device stays "offline".

**Root cause**: adbd on the SZ50 has secure mode enabled (`send_auth_request`, "Key was rejected by service"). Network adb requires the host's RSA key to be in `/data/adb/adb_keys`. But the device has no `/data` partition (read-only UBIFS rootfs only) → no authorized keys stored → every network connection rejected.

**Fix**: Create `/data/adb/adb_keys` (and `/data/misc/adb/adb_keys` as backup) on the rootfs with the host's `~/.android/adbkey.pub`. Reboot device → adbd loads keys at boot → network adb authorized.

**Warning**: Do NOT run `adb tcpip 5555` on this device — it puts adbd into a broken TCP mode that kills both USB and network adb, requiring a power-cycle to recover. The adbd already listens on 0.0.0.0:5555 by default; the only issue is key authorization, which is solved by placing adb_keys.

---

## 6. No Persistent Logs

**Symptom**: Cannot find shutdown/crash history after a reboot.

**Root cause**: `/var/log/` is on a volatile mount (recreated at boot). There is no persistent syslog. The only persistent log is `/mnt/data/yocto.log` (4KB rotating, mostly AtRouter spam).

**Workaround**: For shutdown diagnosis, the poweroff wrapper logs to `/mnt/data/fy/poweroff_block.log` (persistent on UBIFS). For mihomo, logs go to `/mnt/userdata/mihomo/mihomo.log` (persistent, log-level=warning to minimize growth).

---

## 7. connmand is Set-and-Forget for USB Gadget

**Symptom**: Manually adding a gadget function (ECM) survives, but connmand doesn't re-apply its RNDIS setup after a UDC rebind.

**Implication**: If you rebind the UDC (to apply gadget config changes), connmand won't re-add usb0 to the tether bridge. You must re-bridge manually in your script.

**Evidence**: After UDC rebind, `tether/brif/` loses `usb0`. The ECM setup script had to explicitly `ip link set usb0 master tether` after rebind.

---

## 8. Storage — Very Tight but Workable

**Spec**: `/mnt/userdata` = 44.2MB UBIFS (with LZO compression). 
**Usage**: mihomo binary 42MB (compresses to ~14MB on UBIFS) + country.mmdb 7.6MB (compresses to ~5MB) + 11 rule-providers 3.1MB + config 24KB + zashboard UI 4MB.
**Free after full deployment**: ~1.7-3.5MB.

**Tips**:
- UBIFS LZO compression gives ~2.5-3x on Go binaries (highly compressible) but ~1.3x on already-compressed data (mmdb, PNGs).
- geoip.dat and geosite.dat are NOT needed if using country.mmdb (GEOIP rules use mmdb in default mode).
- zashboard no-fonts version is same size as full (dominated by JS bundle, not fonts).
- log-level should be `warning` (not `info`) to prevent log filling the partition.

---

## 9. No ipset / nftables / xt_geoip — China IP Bypass at iptables Level Not Possible

**Symptom**: Want to bypass mihomo for China IP traffic at the iptables level (using ipset + chnroute), so domestic traffic doesn't go through mihomo's redirect port.

**Root cause**: The SZ50's Linux kernel (4.14.98, UNISOC build) does NOT include:
- `ipset` binary or kernel module (`ipset: command not found`, no `/lib/modules/*/net/netfilter/ipset/`)
- `nft` / nftables (`NO_NFT`)
- `iptables -m set` match module (RC=1, not available)
- `xt_geoip` module (not present)

Without set-based matching, the only alternative is adding ~8788 individual `-d CIDR -j RETURN` iptables rules (one per China CIDR from chnroute.txt). On this ARM CPU, linear traversal of 8788 rules per packet is impractical — it would severely degrade throughput.

**Current best alternative**: mihomo's `GEOIP,CN,DIRECT` rule uses country.mmdb for O(1) hash-based China IP lookup. China traffic still passes through mihomo's redir-port (kernel → mihomo → kernel), adding ~1-2ms latency, but mmdb lookup is microsecond-level. This is the most efficient China IP routing available on this hardware.

**DNS optimization note**: The config already splits DNS — `nameserver: [223.5.5.5, 223.6.6.6]` (AliDNS) resolves China domains, `fallback: [1.1.1.1, 8.8.8.8]` handles non-China. The `fallback-filter: geoip: CN` ensures the correct resolver is chosen per domain. Using the carrier's own DNS would be marginally faster but its IP is hidden behind connmand's stub resolver (`resolv.conf → 127.0.0.1`) and not easily discoverable.

**IPv6 DNS**: Enabled (`ipv6: true` at both global and DNS level). Essential for CMCC (China Mobile) — the carrier's IPv4 path to domestic CDNs (Tencent, etc.) is broken; only IPv6 works. Combined with `fake-ip` DNS mode, clients get fake IPv4 addresses (no client-side IPv6 issues) while mihomo internally uses IPv6 for DIRECT connections to China CDNs.

---

## 10. Re-deploying Over a Running mihomo → Truncates the Live Binary (CRITICAL)

**Symptom**: `adb push files/mihomo /mnt/userdata/mihomo/mihomo` fails with `No space left on device` on a device that *already has* a running deployment; afterwards `pidof mihomo` still shows a process, but the binary file is gone and the device will not survive a reboot.

**Root cause (three stacked traps)**:
1. `adb push` opens the destination with O_TRUNC — pushing over a binary that the running process is executing **truncates the live binary first**, then fails partway (ENOSPC or not).
2. `rm` of the leftover partial removes the directory entry, but the running process holds the deleted inode open: the proxy **keeps working** (lucky) — and the deleted inode **still occupies ~14MB of UBIFS flash** until the process exits, so `df` shows space you cannot free by deleting files.
3. A deployment interrupted mid-`adb shell "cat > file"` can leave a stuck write fd on the device: subsequent `exec` of that file fails with `Text file busy` (ETXTBSY).

**Diagnosis**: `ls -la /proc/$(pidof mihomo)/exe` → path ending in `(deleted)` is the telltale.

**Recovery (verified on device)**:
```sh
adb shell "/etc/init.d/mihomo stop"        # process exits → inode releases → +14MB flash, iptables torn down cleanly
adb push files/mihomo /mnt/userdata/mihomo/mihomo
adb shell "chmod 755 /mnt/userdata/mihomo/mihomo && /etc/init.d/mihomo start"
```
For an ETXTBSY file: rewrite to a fresh inode (`cat f > f.new && rm f && mv f.new f && chmod 755`).

**Rule**: never `adb push` a binary over a running one on this space-constrained UBIFS. Stop first, push, start — downtime ~30s, and ZeroTier/UDP traffic is unaffected (only the TCP redirect is down).

---

## 11. Firmware Variant 2dee:4d42 — No USB adb, Use Network adb

**Symptom**: a second SZ50 enumerates as `2dee:4d42` (vs `2dee:4d51` on the unit this project was built on): only 2 USB interfaces (RNDIS control + data). **No adb interface over USB at all** — `adb devices` stays empty while the device works fine as a router.

**Access**: this variant's adbd listens on `0.0.0.0:5555` and accepts connections **without RSA auth**:
```sh
adb connect 192.168.0.1:5555              # if it shows "offline": adb kill-server, then reconnect
./scripts/01-deploy-mihomo.sh 192.168.0.1:5555   # all deploy scripts take the serial arg
```

**Fresh-unit checklist** (learned migrating to a 4d42 unit that already carried a July deployment minus binary):
- **Storage**: a factory unit has ~5MB free — not enough for the 43MB binary (~14MB flash). Safe to delete: `/mnt/userdata/data/fy/log/syslog.tar.gz` (4.3MB), `data/yocto.log`, truncated `mihomo.log`. Do NOT touch `data/ofono` (SMS), `data/fy/fyapp`, `var/lib`.
- **fyapp idle shutdown is ARMED on fresh units** (`wifiidle_time=1800`, no clients connected): `scripts/optional/block-autoshutdown.sh 192.168.0.1:5555` is a must-deploy for 24/7 use, not an option. Verify with a harmless `/sbin/poweroff test-call` → expect a `BLOCKED: device stays up` line in `/mnt/data/fy/poweroff_block.log`.
- Its `adb shell` heredoc writes can hang without EOF (PTY buffering) — if a push/script stalls, expect a stray write fd on device (see lesson #10's ETXTBSY fix).
