#!/bin/bash
echo "=== 1. 服务器自己访问自己的公网 IP 443（模拟 NAT 回环）==="
curl -sk --max-time 15 -o /dev/null -w "公网IP 443 HTTP %{http_code}\n" https://43.129.209.195/api/me

echo "=== 2. 服务器自己访问域名（走 Cloudflare）==="
curl -s --max-time 15 -o /dev/null -w "域名 HTTP %{http_code}\n" https://wuzhuodi.dpdns.org/api/me

echo "=== 3. 检查是否有入站 443 到本机的 SYN（Cloudflare 回源探测）==="
echo "监听 10 秒，看有没有外部连到本机 443 的 SYN..."
sudo timeout 10 tcpdump -i eth0 -n 'tcp[tcpflags] & (tcp-syn) != 0 and tcp[tcpflags] & (tcp-ack) == 0 and dst port 443' 2>&1 | head -20
echo "（结束）"
