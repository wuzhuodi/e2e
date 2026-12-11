#!/bin/bash
echo "=== 1. 本地直连 443 反代，测试登录接口 ==="
curl -sk -X POST https://127.0.0.1/api/login \
  -H 'Host: wuzhuodi.dpdns.org' \
  -H 'Content-Type: application/json' \
  -d '{"username":"alice","password":"alice-pass-123"}'
echo ""
echo ""

echo "=== 2. 通过外网 IP 直连 443（绕过 cloudflare）==="
curl -sk -X POST https://43.129.209.195/api/login \
  -H 'Host: wuzhuodi.dpdns.org' \
  -H 'Content-Type: application/json' \
  -d '{"username":"alice","password":"alice-pass-123"}'
echo ""
echo ""

echo "=== 3. 通过域名（走 cloudflare）==="
curl -s --max-time 25 -X POST https://wuzhuodi.dpdns.org/api/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"alice","password":"alice-pass-123"}'
echo ""
