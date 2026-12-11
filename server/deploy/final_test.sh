#!/bin/bash
echo "=== 通过域名登录（正确 JSON）==="
curl -s --max-time 25 -X POST https://wuzhuodi.dpdns.org/api/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"alice","password":"alice-pass-123"}'
echo ""
echo ""
echo "=== /api/me 无令牌（应 401）==="
curl -s --max-time 25 -o /dev/null -w "HTTP %{http_code}\n" https://wuzhuodi.dpdns.org/api/me
