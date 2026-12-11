#!/bin/bash
# 重置用户：清空现有用户，创建 Wu 和 Shao，随机密码
set -e
cd /opt/chat

venv/bin/python - <<'PYEOF'
import sqlite3, secrets, string, sys
sys.path.insert(0, '/opt/chat')
from app.security import hash_password

DB = '/opt/chat/data/chat.db'
ALPHABET = string.ascii_letters + string.digits
USERS = ['Wu', 'Shao']

def gen_password(n=16):
    return ''.join(secrets.choice(ALPHABET) for _ in range(n))

conn = sqlite3.connect(DB)
conn.execute('PRAGMA foreign_keys = ON')

# 清空相关表（依赖顺序：先子表）
conn.execute('DELETE FROM pending_messages')
conn.execute('DELETE FROM key_bundles')
conn.execute('DELETE FROM sessions')
conn.execute('DELETE FROM users')
conn.commit()

results = []
for name in USERS:
    pwd = gen_password()
    conn.execute(
        'INSERT INTO users (username, password_hash) VALUES (?, ?)',
        (name, hash_password(pwd)),
    )
    results.append((name, pwd))
conn.commit()

print('=== 用户已重建 ===')
for name, pwd in results:
    print(f'{name}\t{pwd}')

# 写入文件供下载
with open('/tmp/accounts.txt', 'w', encoding='utf-8') as f:
    f.write('E2EE Chat 账号信息\n')
    f.write('=' * 40 + '\n')
    f.write('服务器: https://wuzhuodi.dpdns.org\n\n')
    for name, pwd in results:
        f.write(f'用户名: {name}\n密码: {pwd}\n\n')
print('\n已写入 /tmp/accounts.txt')
print('当前用户：', conn.execute('SELECT id, username FROM users').fetchall())
conn.close()
PYEOF
