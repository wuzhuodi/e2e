#!/bin/bash
echo "=== 用 tcpdump 抓 443 回源流量（15秒），同时触发域名访问 ==="
# 后台抓包
sudo timeout 20 tcpdump -i any -n 'tcp port 443' 2>/tmp/tcpdump.log &
TCPDUMP_PID=$!
sleep 2

# 触发 Cloudflare 回源
echo "触发访问:"
curl -s --max-time 15 -o /dev/null -w "  HTTP %{http_code}\n" https://wuzhuodi.dpdns.org/api/me

sleep 6
sudo kill $TCPDUMP_PID 2>/dev/null

echo ""
echo "=== 抓到的 443 连接（对端 IP）==="
grep -E 'IP .* > ' /tmp/tcpdump.log | head -30 || echo "无连接"
echo ""
echo "=== 是否有 Cloudflare IP 段（173.245 / 104.16 / 172.67 / 104.21 等）==="
grep -E '173\.245|104\.1[0-9]|104\.2[0-9]|172\.6[0-9]|104\.16|104\.24' /tmp/tcpdump.log | head -20 || echo "无 Cloudflare 回源连接"
