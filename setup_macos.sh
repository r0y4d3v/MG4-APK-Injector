#!/bin/bash
# macOS 13+ helper. It checks prerequisites; configure Internet Sharing in System Settings.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

if ! command -v uv >/dev/null 2>&1; then
  echo "[FAIL] uv is required. Install it from https://docs.astral.sh/uv/"
  exit 1
fi

if [[ ! -f pki/chain.pem || ! -f pki/leaf.key.pem ]]; then
  echo "[FAIL] Missing pki/chain.pem or pki/leaf.key.pem"
  exit 1
fi

if [[ ! -f apk/2.apk ]]; then
  echo "[WARN] apk/2.apk is missing; update store_rules.json after adding an APK."
fi

echo "[OK] uv: $(uv --version)"
echo "[OK] Run 'uv sync' to create the virtual environment."
cat <<'EOF'

In System Settings > General > Sharing, enable Internet Sharing and share the
network connection to Wi-Fi. Connect the owned test device to that Wi-Fi.

Find the sharing gateway, then start the proxy and DNS server as root:
  ifconfig | grep -A2 'inet 192.168.'
  sudo env PATH="$PATH" PROXY_GATEWAY=<gateway-ip> PROXY_DNS_BIND=0.0.0.0 \
    PROXY_DNS_PORT=53 uv run python proxy_server.py

In another terminal, validate the HTTPS proxy:
  PROXY_GATEWAY=<gateway-ip> uv run python selftest.py

The DNS server returns the gateway IP only for domains in store_rules.json and
forwards other queries to the configured upstream resolver.
EOF
