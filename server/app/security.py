"""密码哈希、会话令牌、登录限流。"""
import hashlib
import secrets
import time
from collections import defaultdict, deque

from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError

# Argon2id 哈希器（argon2-cffi 默认即为 Argon2id）。
_hasher = PasswordHasher()


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(password_hash: str, password: str) -> bool:
    try:
        return _hasher.verify(password_hash, password)
    except VerifyMismatchError:
        return False
    except Exception:
        # 任何异常都按验证失败处理，避免泄露具体错误。
        return False


def generate_token() -> str:
    """随机 32 字节 -> 64 位十六进制字符串。"""
    return secrets.token_hex(32)


def hash_token(token: str) -> str:
    """令牌只存哈希，数据库泄露也无法冒用。"""
    return hashlib.sha256(token.encode()).hexdigest()


# ---- 登录限流：每个用户名每分钟最多 MAX_ATTEMPTS 次 ----
# 内存实现，单进程足够（预设 3~4 个用户）。生产可换 Redis。
MAX_ATTEMPTS = 5
WINDOW_SECONDS = 60
_attempts: dict[str, deque[float]] = defaultdict(deque)


def is_rate_limited(username: str) -> bool:
    now = time.time()
    q = _attempts[username]
    while q and now - q[0] > WINDOW_SECONDS:
        q.popleft()
    return len(q) >= MAX_ATTEMPTS


def record_failure(username: str) -> None:
    _attempts[username].append(time.time())


def reset_attempts(username: str) -> None:
    _attempts.pop(username, None)
