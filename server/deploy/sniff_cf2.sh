#!/bin/bash
echo "=== 抓包检测 Cloudflare 回源（12秒）==="
sudo timeout 12 tcpdump -i any -n 'tcp port 443 and (src net 103.21.244.0/22 or src net 173.245.48.0/20 or src net 104.16.0.0/13 or src net 172.64.0.0/13 or src net 52.0.0.0/8 or src net 52.41.90.0/24)' 2>/tmp/tcpdump2.log &
TPID=$!
sleep 2
curl -s --max-time 12 -o /dev/null -w "访问域名 HTTP %{http_code}\n" https://wuzhuodi.dpdns.org/api/me
sleep 8
sudo kill $TPID 2>/dev/null
echo ""
echo "=== 抓包结果（前30行）==="
grep -E 'IP ' /tmp/tcpdump2.log | head -30 || echo "无匹配流量"
