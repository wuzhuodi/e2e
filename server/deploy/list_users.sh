#!/bin/bash
# 查看现有用户
cd /opt/chat
venv/bin/python - <<'PYEOF'
import sqlite3
c = sqlite3.connect('data/chat.db')
print("现有用户：", c.execute('SELECT id, username, created_at FROM users').fetchall())
PYEOF
