#!/bin/bash
set -e
# 停掉手动 nohup 起的进程（如果有）
pkill -f "uvicorn app.main" 2>/dev/null || true
sleep 1

# 复制 systemd 服务文件
sudo cp /tmp/deploy/chat.service /etc/systemd/system/chat.service
sudo chown root:root /etc/systemd/system/chat.service

# 确保 chat 用户存在并拥有 /opt/chat
if ! id -u chat >/dev/null 2>&1; then
    sudo useradd --system --create-home --shell /usr/sbin/nologin chat
fi
sudo mkdir -p /opt/chat/data
sudo chown -R chat:chat /opt/chat

# 加载并启动
sudo systemctl daemon-reload
sudo systemctl enable chat
sudo systemctl restart chat
sleep 2
echo "=== 服务状态 ==="
sudo systemctl status chat --no-pager | head -12
echo ""
echo "=== 测试接口（通过 systemd 托管的服务）==="
curl -s -X POST http://127.0.0.1:8000/api/login -H "Content-Type: application/json" -d '{"username":"alice","password":"alice-pass-123"}'
echo ""
