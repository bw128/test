#!/bin/bash
# RackNerd Debian 12 一键部署 VLESS+Reality（Tiger 2026-12-18）
# 用法：root 登录后执行 bash deploy-reality.sh
set -e
[ "$(id -u)" = "0" ] || { echo "必须用 root 运行"; exit 1; }

echo "=== 1. 系统更新与基础工具 ==="
apt-get update -y
apt-get install -y curl wget unzip openssl ca-certificates

echo "=== 2. 开 BBR ==="
cat >> /etc/sysctl.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
sysctl -p
sysctl net.ipv4.tcp_congestion_control

echo "=== 3. 安装 Xray-core（官方脚本）==="
bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install
xray version

echo "=== 4. 生成密钥 / UUID / shortId ==="
KEYS=$(xray x25519)
PRIVATE_KEY=$(echo "$KEYS" | grep -iE "private" | awk '{print $NF}')
PUBLIC_KEY=$(echo "$KEYS" | grep -iE "public|password" | awk '{print $NF}')
UUID=$(cat /proc/sys/kernel/random/uuid)
SHORT_ID=$(openssl rand -hex 8)
SERVER_IP=$(curl -s --max-time 10 https://api.ipify.org || true)
[ -n "$SERVER_IP" ] || SERVER_IP=$(hostname -I | awk '{print $1}')
for v in PRIVATE_KEY PUBLIC_KEY UUID SHORT_ID SERVER_IP; do [ -n "${!v}" ] || { echo "错误：$v 为空，中止"; exit 1; }; done
echo "PrivateKey: $PRIVATE_KEY"
echo "PublicKey : $PUBLIC_KEY"
echo "UUID      : $UUID"
echo "ShortId   : $SHORT_ID"
echo "ServerIP  : $SERVER_IP"

echo "=== 5. 写配置 ==="
mkdir -p /usr/local/etc/xray
cat > /usr/local/etc/xray/config.json <<EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [{
    "port": 443,
    "protocol": "vless",
    "settings": {"clients": [{"id": "$UUID", "flow": "xtls-rprx-vision"}], "decryption": "none"},
    "streamSettings": {
      "network": "tcp",
      "security": "reality",
      "realitySettings": {
        "show": false,
        "dest": "dl.google.com:443",
        "xver": 0,
        "serverNames": ["dl.google.com"],
        "privateKey": "$PRIVATE_KEY",
        "shortIds": ["$SHORT_ID"]
      }
    },
    "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}
  }],
  "outbounds": [{"protocol": "freedom", "tag": "direct"}, {"protocol": "blackhole", "tag": "block"}]
}
EOF

echo "=== 6. 防火墙放行 443（有 ufw 才执行）==="
if command -v ufw >/dev/null 2>&1; then ufw allow 443/tcp; ufw allow 22/tcp; fi

echo "=== 7. 启动并自启 ==="
xray run -test -config /usr/local/etc/xray/config.json
systemctl enable xray
systemctl restart xray
sleep 2
systemctl status xray --no-pager | head -5

echo ""
echo "================ 完成，复制下面这行导入 v2rayN ================"
LINK="vless://$UUID@$SERVER_IP:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=dl.google.com&fp=chrome&pbk=$PUBLIC_KEY&sid=$SHORT_ID&type=tcp#RackNerd-Reality"
echo "$LINK" > /root/reality-link.txt
echo "$LINK"
echo "=============================================================="
echo "把上面链接存好。v2rayN 里：服务器 -> 从剪贴板导入批量URL。"
