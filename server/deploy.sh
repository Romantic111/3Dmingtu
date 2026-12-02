#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/Romantic111/3Dmingtu.git"
APP_DIR="/opt/yixue-mingtu"
GODOT_VERSION="4.7.2-stable"
GODOT_BIN="/usr/local/bin/godot"
PORT="${YIXUE_PORT:-9178}"

echo "=== [1/5] 安装基础依赖 (git / curl / unzip) ==="
if command -v apt-get >/dev/null 2>&1; then
  apt-get update -y
  apt-get install -y git curl unzip ca-certificates
elif command -v dnf >/dev/null 2>&1; then
  dnf install -y git curl unzip ca-certificates
elif command -v yum >/dev/null 2>&1; then
  yum install -y git curl unzip ca-certificates
fi

echo "=== [2/5] 拉取或更新《异学命途》代码 ==="
if [ -d "$APP_DIR/.git" ]; then
  git -C "$APP_DIR" pull --ff-only
else
  mkdir -p "$APP_DIR"
  git clone --depth 1 "$REPO_URL" "$APP_DIR"
fi

echo "=== [3/5] 安装 Godot ${GODOT_VERSION} Linux 无头运行环境 ==="
if [ ! -x "$GODOT_BIN" ]; then
  ZIP_NAME="Godot_v${GODOT_VERSION}_linux.x86_64.zip"
  DOWNLOAD_URL="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/${ZIP_NAME}"
  TMP_ZIP="/tmp/${ZIP_NAME}"
  echo "正在下载: ${DOWNLOAD_URL}"
  curl -fL --retry 3 --connect-timeout 20 -o "$TMP_ZIP" "$DOWNLOAD_URL"
  unzip -o "$TMP_ZIP" -d /tmp/godot_extract
  mv "/tmp/godot_extract/Godot_v${GODOT_VERSION}_linux.x86_64" "$GODOT_BIN"
  chmod +x "$GODOT_BIN"
  rm -rf "$TMP_ZIP" /tmp/godot_extract
else
  echo "Godot 已存在: $GODOT_BIN"
fi

echo "=== [3.5/5] 生成 Godot 类缓存（--import） ==="
"${GODOT_BIN}" --headless --editor --path "${APP_DIR}" --import || true

echo "=== [4/5] 放行系统防火墙端口 ${PORT}/tcp（若已启用） ==="
if command -v ufw >/dev/null 2>&1 && ufw status | grep -qi "active"; then
  ufw allow "${PORT}/tcp" || true
fi
if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-port="${PORT}/tcp" || true
  firewall-cmd --reload || true
fi

echo "=== [5/5] 配置 systemd 后台常驻服务并启动 ==="
cat > /etc/systemd/system/yixue-server.service <<EOF
[Unit]
Description=Yixue Mingtu Game Server
After=network.target

[Service]
Type=simple
WorkingDirectory=${APP_DIR}
Environment=YIXUE_PORT=${PORT}
Environment=YIXUE_BIND=0.0.0.0
ExecStart=${GODOT_BIN} --headless --path ${APP_DIR} --script res://server/server_main.gd
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now yixue-server
sleep 2
systemctl status yixue-server --no-pager

echo ""
echo "=========================================="
echo "部署完成！服务端监听端口: ${PORT}"
echo "请在阿里云控制台防火墙放行 TCP ${PORT} 端口"
echo "客户端连接地址: ws://$(curl -s --max-time 3 ifconfig.me || echo 8.137.193.142):${PORT}/ws"
echo "查看实时日志: journalctl -u yixue-server -f"
echo "=========================================="
