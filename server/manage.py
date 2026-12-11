"""管理员脚本：创建账号。

用法:
    python manage.py create_user <用户名> [--password 密码]

不带 --password 时交互式输入（隐藏回显）。密码至少 8 位。
"""
import argparse
import getpass
import sqlite3
import sys

from app.db import get_conn, init_db
from app.security import hash_password

MIN_PASSWORD_LEN = 8


def create_user(username: str, password: str | None) -> None:
    init_db()
    if password is None:
        password = getpass.getpass(f"为 {username} 设置密码: ")
        confirm = getpass.getpass("再次输入确认: ")
        if password != confirm:
            print("两次输入不一致，已取消。")
            return
    if len(password) < MIN_PASSWORD_LEN:
        print(f"密码至少 {MIN_PASSWORD_LEN} 位，已取消。")
        return
    with get_conn() as conn:
        try:
            conn.execute(
                "INSERT INTO users (username, password_hash) VALUES (?, ?)",
                (username, hash_password(password)),
            )
        except sqlite3.IntegrityError:
            print(f"用户 {username} 已存在。")
            return
    print(f"用户 {username} 创建成功。")


def main() -> None:
    parser = argparse.ArgumentParser(description="E2EE 聊天服务端管理脚本")
    parser.add_argument("command", help="命令，目前支持 create_user")
    parser.add_argument("username", help="用户名")
    parser.add_argument("--password", default=None, help="密码（不提供则交互输入）")
    args = parser.parse_args()

    if args.command != "create_user":
        parser.print_help()
        sys.exit(1)
    create_user(args.username, args.password)


if __name__ == "__main__":
    main()
