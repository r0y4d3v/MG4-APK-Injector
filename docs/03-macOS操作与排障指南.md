# macOS 操作与排障指南

在 macOS 上通过「互联网共享」开启 Wi-Fi 热点（通常为 `bridge100`，网关 `192.168.2.1`）时，可使用 `proxy_server.py` 内置 DNS 服务配合 `pfctl` 完成流量劫持。

## 1. 启动代理与内置 DNS

先确认热点网卡与网关 IP（默认多为 `bridge100` / `192.168.2.1`）：

```zsh
ifconfig bridge100 | grep -E "inet |status"
```

先刷新 `pfctl` 规则。该脚本会从 `store_rules.json` 的 `serve` 和 `patch` 规则读取域名，
通过多个公共 DNS 解析其当前 IPv4 地址，按 `/24` 聚合 CDN 网段后接管热点内设备的 DNS 与 HTTPS 流量：

```zsh
./setup_macos_pf.sh
```

使用 `sudo` 监听 53 / 80 / 443 端口：

```zsh
sudo env PATH="$PATH" \
  PROXY_GATEWAY=192.168.2.1 \
  PROXY_DNS_BIND=192.168.2.1 \
  PROXY_DNS_PORT=53 \
  uv run python proxy_server.py
```

验证本机内置 DNS 是否正常劫持：

```zsh
dig +time=2 +tries=1 +short @192.168.2.1 prod-r-platform.z-onesoft.com
# 预期输出: 192.168.2.1
```

`setup_macos_pf.sh` 支持以下环境变量，适用于热点地址不是默认值的场景：

| 变量 | 默认值 | 用途 |
|---|---|---|
| `PROXY_IFACE` | `bridge100` | macOS 互联网共享的热点接口 |
| `PROXY_GATEWAY` | `192.168.2.1` | 热点网关，也是代理监听地址 |
| `PROXY_SUBNET` | `192.168.2.0/24` | 热点客户端所在网段 |
| `PROXY_RULES` | `store_rules.json` | 需要读取的规则文件 |
| `PROXY_PF_ANCHOR` | `com.apple/mg4dns` | 临时 `pfctl` anchor 名称 |

例如热点改为 `192.168.137.1` 时：

```zsh
PROXY_GATEWAY=192.168.137.1 PROXY_SUBNET=192.168.137.0/24 ./setup_macos_pf.sh
```

## 2. 常见踩坑与解决办法

### 坑 1：本机代理软件（Clash Verge 等）开启 TUN 导致热点不走劫持

- 若 Mac 上运行了 Clash Verge（`verge-mih`）等代理软件并开启了 TUN / DNS 接管，会干扰 `bridge100` 的 DNS 与转发。
- **解决**：测试前彻底退出或关闭 TUN 模式，再让车机重连热点。

### 坑 2：车机硬编码外部 DNS（如 `114.114.114.114`）、DNS 缓存或 CDN 多 IP 绕过代理

- 现象：详情页已经成功改写（看到 `[patch] 改写成功`），但点下载时代理没有任何 `prod-dp-public-es33-tos.z-onesoft.com` 的连接日志，车机直接报安装失败。
- 原因：`prod-dp-public-es33-tos.z-onesoft.com` 背后是火山引擎多 IP CDN，解析结果会落在整段 IP 中；如果 `pfctl` 只拦截单个 IP，车机连到同网段其他 IP 就会直连真实服务器，下回原版 APK 导致包名/大小校验失败。
- 车机重启、切换热点或先通过车载蜂窝网络解析后，可能缓存详情域名的真实 IP，直接跳过 DNS 查询。此时即使内置 DNS 正常，也不会出现 `[dns] 劫持` 日志。
- **解决**：优先重新运行自动脚本，它会重新解析所有规则域名、更新网段并清理热点客户端的旧连接：

```zsh
./setup_macos_pf.sh
```

然后在车机端断开并重新连接热点，再重新打开应用商店。若需排查脚本解析结果，可手动查询当前下载域名的真实 CDN 网段：

```zsh
dig +short prod-dp-public-es33-tos.z-onesoft.com @114.114.114.114
dig +short prod-dp-public-es33-tos.z-onesoft.com @223.5.5.5
```

自动脚本不可用时，才手工用 `pfctl` 按网段接管 `bridge100` 的外部 DNS（UDP 53）和目标 CDN 的 443 端口，并清掉旧连接状态：

```zsh
sudo pfctl -a com.apple/mg4dns -f - <<'EOF'
rdr pass on bridge100 inet proto udp from 192.168.2.0/24 to any port 53 -> 192.168.2.1 port 53
rdr pass on bridge100 inet proto tcp from 192.168.2.0/24 to { 183.192.165.43, 223.109.196.140, 223.113.153.213, 36.156.86.0/24, 223.109.53.0/24 } port 443 -> 192.168.2.1 port 443
block return on bridge100 inet6
EOF
sudo pfctl -k 192.168.2.0/24
```

> 如果不同地区/运营商解析出的 CDN 网段不同，把 `dig` 查到的新网段（如 `x.x.x.0/24`）一并加入上面的 `{ ... }` 列表即可。

### 坑 3：替换 APK 后页面仍显示旧应用或安装失败

- 每次替换 APK 时必须同步更新 `store_rules.json` 的 `apk_path`、`apk_size`、两条 `serve[].file`，以及详情页 `patch.set` 中的 `data.appName`、`data.appPackage`、`data.appActualSize`、`data.appDisplaySize`。
- `data.appActualSize` 使用 APK 的向下取整 KiB（`文件字节数 / 1024`），`data.appDisplaySize` 应与其对应的显示容量一致。包名和版本可通过 `aapt` / `apkanalyzer`，或解析 APK 的 `AndroidManifest.xml` 确认。
- 修改规则后必须重启 `proxy_server.py`；仅刷新 `pfctl` 不会重新读取规则文件。
- 使用与已装应用相同包名的 APK 时，只有新 APK 的签名相同且 `versionCode` 不低于已装版本才可以覆盖安装；否则先在车机卸载旧版本。
- 下载链接中同样可能包含图标等 `/ecology/` 资源。当前规则按路径前缀投递 APK，因此应以 APK 下载请求对应的 `[serve]` 日志确认实际下发成功。

## 3. 排障日志核对清单

正常安装流程在代理终端中应依次看到：

1. `[dns] 劫持 prod-r-platform.z-onesoft.com -> 192.168.2.1`
2. `[tls] 已连接 ... SNI=prod-r-platform.z-onesoft.com`
3. `[patch] 详情页 URL: ... appResourceUri=https://prod-dp-public-es33-tos.z-onesoft.com/...`
4. `[patch] 改写成功 4 个字段: ...`
5. `[tls] 已连接 ... SNI=prod-dp-public-es33-tos.z-onesoft.com` 与 `[serve]` 下发本地 APK

若出现 `[tls] 客户端未发 HTTP 请求即断开`，多半是客户端在 TLS 1.3 握手后校验证书失败；若完全没有第 5 步的连接日志，则说明下载流量绕过了代理，需重新检查 `pfctl` 网段和车机缓存。

代理同时监听 HTTP `80` 和 HTTPS `443`：若详情页 `appResourceUri` 是 `http://`，请求会进入明文监听；若为 `https://`，应看到 TLS 和 SNI 日志。详情页日志中的 `[patch] 详情页 URL` 可直接用于判断下载协议、域名和路径。

## 4. 还原 `pfctl` 规则

安装完成后可通过脚本清空临时 anchor：

```zsh
./setup_macos_pf.sh --restore
```

等价的手工命令为：

```zsh
sudo pfctl -a com.apple/mg4dns -F all
```
