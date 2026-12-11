#!/bin/bash
set -e
cd /opt/chat
venv/bin/python manage.py create_user alice --password "alice-pass-123"
venv/bin/python manage.py create_user bob --password "bob-pass-123"
echo "=== 验证数据库 users 表 ==="
venv/bin/python -c "import sqlite3; c=sqlite3.connect('data/chat.db'); print(c.execute('SELECT id,username FROM users').fetchall())"
