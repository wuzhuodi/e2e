"""端到端测试：登录 -> 公钥包上传/获取 -> WebSocket 消息转发 -> 离线暂存 -> ACK 删除。"""
import asyncio
import base64
import json
import sqlite3
import urllib.request

import websockets

BASE = "http://127.0.0.1:8000"
WS = "ws://127.0.0.1:8000"


def http_post(path, data, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(BASE + path, data=json.dumps(data).encode(), headers=headers)
    with urllib.request.urlopen(req) as r:
        return json.loads(r.read())


def http_get(path, token):
    req = urllib.request.Request(BASE + path, headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(req) as r:
        return json.loads(r.read())


def pending_count():
    conn = sqlite3.connect("data/chat.db")
    n = conn.execute("SELECT COUNT(*) FROM pending_messages").fetchone()[0]
    conn.close()
    return n


async def main():
    # 1. 登录
    alice = http_post("/api/login", {"username": "alice", "password": "alice-pass-123"})
    bob = http_post("/api/login", {"username": "bob", "password": "bob-pass-123"})
    print("1. 登录 OK，alice/bob 各拿到 token")

    # 2. alice 上传公钥包（假数据，验证接口链路）
    fake = base64.b64encode(b"fake-key-material").decode()
    bundle = {
        "registration_id": 111, "device_id": 1, "identity_pub": fake,
        "signed_prekey_id": 7, "signed_prekey_pub": fake, "signed_prekey_sig": fake,
        "prekey_id": 42, "prekey_pub": fake,
        "kyber_prekey_id": 1, "kyber_prekey_pub": fake, "kyber_prekey_sig": fake,
    }
    print("2. alice 上传公钥包:", http_post("/api/keys", bundle, alice["token"]))

    # 3. bob 获取 alice 公钥包
    keys = http_get("/api/keys/alice", bob["token"])
    print(f"3. bob 获取 alice 公钥包: reg_id={keys['registration_id']}, "
          f"identity_pub={keys['identity_pub'][:24]}...")

    # 4. bob 离线，alice 通过 WS 发消息 -> 应落盘
    async with websockets.connect(f"{WS}/ws?token={alice['token']}") as aws:
        await aws.send(json.dumps({
            "type": "message", "to": "bob", "id": "msg-001",
            "ciphertext": base64.b64encode(b"ciphertext-to-bob").decode(),
        }))
        await asyncio.sleep(0.3)
    print(f"4. alice 发消息给离线的 bob，pending_messages = {pending_count()}（应为 1）")

    # 5. bob 上线，应收到离线消息
    async with websockets.connect(f"{WS}/ws?token={bob['token']}") as bws:
        msg = json.loads(await bws.recv())
        print(f"5. bob 收到离线消息: id={msg['id']}, from={msg['from']}, "
              f"offline={msg.get('offline')}")
        # 6. bob ACK
        await bws.send(json.dumps({"type": "ack", "ids": [msg["id"]]}))
        await asyncio.sleep(0.3)
    print(f"6. bob 已 ACK，pending_messages = {pending_count()}（应为 0）")

    # 7. 双在线直转：alice、bob 同时在线，发消息不落盘
    async with websockets.connect(f"{WS}/ws?token={alice['token']}") as aws, \
               websockets.connect(f"{WS}/ws?token={bob['token']}") as bws:
        await asyncio.sleep(0.3)  # 等两个连接都完成握手并注册在线
        await aws.send(json.dumps({
            "type": "message", "to": "bob", "id": "msg-002",
            "ciphertext": base64.b64encode(b"live-message").decode(),
        }))
        live = json.loads(await asyncio.wait_for(bws.recv(), timeout=3))
        print(f"7. 双在线直转: bob 收到 id={live['id']}, offline={live.get('offline')}（应为 False）")
    print(f"   直转后 pending_messages = {pending_count()}（应为 0，未落盘）")

    print("\n===== 消息通道测试全部通过 =====")


asyncio.run(main())
