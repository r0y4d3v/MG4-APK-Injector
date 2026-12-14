#!/usr/bin/env bash
set -euo pipefail

IFACE="${PROXY_IFACE:-bridge100}"
GATEWAY="${PROXY_GATEWAY:-192.168.2.1}"
SUBNET="${PROXY_SUBNET:-192.168.2.0/24}"
ANCHOR="${PROXY_PF_ANCHOR:-com.apple/mg4dns}"
RULES_FILE="${PROXY_RULES:-$(cd "$(dirname "$0")" && pwd)/store_rules.json}"
DNS_SERVERS=("114.114.114.114" "223.5.5.5" "119.29.29.29")

if [[ "${1:-}" == "--restore" ]]; then
  sudo pfctl -a "$ANCHOR" -F all
  echo "已清空 pfctl anchor: $ANCHOR"
  exit 0
fi

DOMAINS=()
while IFS= read -r host; do
  [[ -n "$host" ]] && DOMAINS+=("$host")
done < <(
  python3 - "$RULES_FILE" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    raw = json.load(f)
hosts = sorted({
    rule["host"].strip().lower()
    for rule in raw.get("serve", []) + raw.get("patch", [])
    if rule.get("host")
})
for host in hosts:
    print(host)
PY
)

if [[ ${#DOMAINS[@]} -eq 0 ]]; then
  echo "未在 $RULES_FILE 中找到需要劫持的域名" >&2
  exit 1
fi

CIDRS=()
for domain in "${DOMAINS[@]}"; do
  for dns in "${DNS_SERVERS[@]}"; do
    while IFS= read -r ip; do
      if [[ "$ip" =~ ^([0-9]+\.[0-9]+\.[0-9]+)\.[0-9]+$ ]]; then
        CIDRS+=("${BASH_REMATCH[1]}.0/24")
      fi
    done < <(dig +short +time=2 +tries=1 "$domain" "@$dns" 2>/dev/null || true)
  done
done

UNIQUE_CIDRS=()
while IFS= read -r cidr; do
  [[ -n "$cidr" ]] && UNIQUE_CIDRS+=("$cidr")
done < <(printf '%s\n' "${CIDRS[@]}" | sort -u)

if [[ ${#UNIQUE_CIDRS[@]} -eq 0 ]]; then
  echo "未能解析出任何目标 IP，请检查网络连接" >&2
  exit 1
fi

CIDR_LIST=$(IFS=", "; echo "${UNIQUE_CIDRS[*]}")

echo "接口: $IFACE | 网关: $GATEWAY | 网段: $SUBNET"
echo "劫持域名: ${DOMAINS[*]}"
echo "拦截 443 网段: $CIDR_LIST"

sudo pfctl -a "$ANCHOR" -f - <<EOF
rdr pass on $IFACE inet proto udp from $SUBNET to any port 53 -> $GATEWAY port 53
rdr pass on $IFACE inet proto tcp from $SUBNET to { $CIDR_LIST } port 443 -> $GATEWAY port 443
block return on $IFACE inet6
EOF

sudo pfctl -k "$SUBNET" >/dev/null 2>&1 || true
echo "pfctl 规则已刷新并清理旧连接状态。"
