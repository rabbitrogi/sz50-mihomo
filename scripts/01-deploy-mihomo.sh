#!/bin/bash
# 01-deploy-mihomo.sh — Deploy mihomo binary + geo data + config + rule-providers to SZ50
# Usage: ./01-deploy-mihomo.sh [adb-device-serial]
#   If adb-device-serial omitted, uses default (first available device)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MIHOMO_VER="v1.19.29"
DEVICE_DIR="/mnt/userdata/mihomo"
ADB="adb"
SERIAL="${1:-}"

if [ -n "$SERIAL" ]; then ADB="adb -s $SERIAL"; fi

echo "=== [1/5] Download mihomo binary (linux-arm64, ~16MB gzipped) ==="
cd "$SCRIPT_DIR"
if [ ! -f files/mihomo.gz ]; then
    curl -L -o files/mihomo.gz \
        "https://github.com/MetaCubeX/mihomo/releases/download/${MIHOMO_VER}/mihomo-linux-arm64-${MIHOMO_VER}.gz"
fi
gunzip -kf files/mihomo.gz
echo "Binary: $(ls -lh files/mihomo | awk '{print $5}')"

echo "=== [2/5] Download geo data (country.mmdb only — GEOIP rules use mmdb, not .dat) ==="
if [ ! -f files/country.mmdb ]; then
    curl -L -o files/country.mmdb \
        "https://github.com/MetaCubeX/meta-rules-dat/raw/release/country.mmdb"
fi
echo "MMDB: $(ls -lh files/country.mmdb | awk '{print $5}')"

echo "=== [3/5] Download rule-provider YAML files ==="
RULE_BASE="https://your-subscription-api.example.com/rules"
mkdir -p files/rule_provider
# Rule names → URL suffix mapping (from the original subscription config)
declare -A RULES=(
    [Apple]=A    [Disney]=D   [Netflix]=N  [Google]=G  [YouTube]=Y
    [SteamCN]=SC [Bahamut]=Ba [DMM]=DM     [ChinaMax]=C [OpenAI]=CH [HBO]=H
)
for name in "${!RULES[@]}"; do
    suffix="${RULES[$name]}"
    if [ ! -f "files/rule_provider/${name}.yml" ]; then
        curl -sL -o "files/rule_provider/${name}.yml" "${RULE_BASE}/${suffix}.yml"
        echo "  ${name}.yml: $(wc -c < files/rule_provider/${name}.yml) bytes"
    fi
done

echo "=== [4/5] Create directories on device ==="
$ADB shell "mkdir -p ${DEVICE_DIR}/rule_provider"

echo "=== [5/5] Push all files to device ==="
echo "--- binary ---"
$ADB push files/mihomo "${DEVICE_DIR}/mihomo"
$ADB shell "chmod 755 ${DEVICE_DIR}/mihomo && ${DEVICE_DIR}/mihomo -v"

echo "--- geo data ---"
$ADB push files/country.mmdb "${DEVICE_DIR}/country.mmdb"

echo "--- rule-providers ---"
for f in files/rule_provider/*.yml; do
    $ADB push "$f" "${DEVICE_DIR}/rule_provider/$(basename $f)"
done

echo "--- config (if user provided files/config.yaml) ---"
if [ -f files/config.yaml ]; then
    $ADB push files/config.yaml "${DEVICE_DIR}/config.yaml"
    echo "Config pushed."
else
    echo "WARNING: files/config.yaml not found. Copy files/config-template.yaml and edit it first."
fi

echo ""
echo "=== Deployment complete ==="
echo "mihomo at: ${DEVICE_DIR}/mihomo"
echo "Next: run 02-setup-proxy.sh to set up transparent proxy + autostart"
