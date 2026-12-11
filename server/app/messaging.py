"""WebSocket 消息通道：在线管理、消息转发、离线暂存与 ACK 删除。"""
import base64
import json

from fastapi import WebSocket, WebSocketDisconnect

from .db import get_conn


class ConnectionManager:
    """维护 user_id -> WebSocket 的在线映射（单进程内存）。"""

    def __init__(self) -> None:
        self.active: dict[int, WebSocket] = {}

    async def connect(self, user_id: int, ws: WebSocket) -> None:
        await ws.accept()
        self.active[user_id] = ws

    def disconnect(self, user_id: int) -> None:
        self.active.pop(user_id, None)

    def is_online(self, user_id: int) -> bool:
        return user_id in self.active


manager = ConnectionManager()


async def handle_ws(ws: WebSocket, user_id: int, username: str) -> None:
    """单个 WebSocket 连接的生命周期。"""
    await manager.connect(user_id, ws)
    try:
        # 上线先推送离线密文
        await _deliver_pending(user_id, ws)
        while True:
            raw = await ws.receive_text()
            try:
                data = json.loads(raw)
            except json.JSONDecodeError:
                continue
            await _handle_client_message(user_id, username, data)
    except WebSocketDisconnect:
        manager.disconnect(user_id)


async def _handle_client_message(user_id: int, username: str, data: dict) -> None:
    msg_type = data.get("type")
    if msg_type == "message":
        await _handle_send(user_id, username, data)
    elif msg_type == "ack":
        await _handle_ack(data)


async def _handle_send(from_user_id: int, from_username: str, data: dict) -> None:
    """客户端发来密文：在线直接转发，离线落盘暂存。"""
    to_username = data.get("to")
    msg_id = data.get("id")
    ciphertext_b64 = data.get("ciphertext")
    if not to_username or not msg_id or not ciphertext_b64:
        return

    with get_conn() as conn:
        to_row = conn.execute(
            "SELECT id FROM users WHERE username = ?", (to_username,)
        ).fetchone()
    if to_row is None:
        return
    to_user_id = to_row["id"]

    payload = {
        "type": "message",
        "from": from_username,
        "id": msg_id,
        "ciphertext": ciphertext_b64,
    }

    if manager.is_online(to_user_id):
        payload["offline"] = False
        await manager.active[to_user_id].send_text(json.dumps(payload))
    else:
        try:
            ciphertext = base64.b64decode(ciphertext_b64)
        except Exception:
            return
        with get_conn() as conn:
            conn.execute(
                """
                INSERT OR IGNORE INTO pending_messages
                    (msg_id, to_user_id, from_user_id, ciphertext)
                VALUES (?, ?, ?, ?)
                """,
                (msg_id, to_user_id, from_user_id, ciphertext),
            )


async def _deliver_pending(user_id: int, ws: WebSocket) -> None:
    """上线时推送所有未投递密文（推送后不删，等 ACK）。"""
    with get_conn() as conn:
        rows = conn.execute(
            """
            SELECT pm.msg_id, pm.ciphertext, u.username AS from_username
            FROM pending_messages pm JOIN users u ON u.id = pm.from_user_id
            WHERE pm.to_user_id = ?
            ORDER BY pm.id
            """,
            (user_id,),
        ).fetchall()

    for row in rows:
        payload = {
            "type": "message",
            "from": row["from_username"],
            "id": row["msg_id"],
            "ciphertext": base64.b64encode(row["ciphertext"]).decode(),
            "offline": True,
        }
        await ws.send_text(json.dumps(payload))


async def _handle_ack(data: dict) -> None:
    """客户端确认收到离线消息，服务器删除对应密文。"""
    ids = data.get("ids")
    if isinstance(ids, str):
        ids = [ids]
    if not isinstance(ids, list):
        return
    with get_conn() as conn:
        for mid in ids:
            conn.execute("DELETE FROM pending_messages WHERE msg_id = ?", (mid,))
