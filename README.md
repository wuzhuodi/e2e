# E2EE Chat（端到端加密聊天 · 个人学习版）

基于 Signal 协议（X3DH + Double Ratchet）的端到端加密 1 对 1 文字聊天，3~4 人场景。

## 架构

```
[Flutter App] ── HTTPS/WSS ──> Cloudflare CDN ──> Nginx (443) ──> FastAPI (127.0.0.1:8000)
    (Android/iOS)                                                    └─ SQLite（账号/公钥/离线密文）
```

服务器**不保存明文、私钥、聊天历史**，只存账号、公钥包、未投递密文（投递后删除，7 天兜底清理）。

## 目录结构

| 目录 | 说明 |
|---|---|
| `server/` | FastAPI 服务端（登录/会话/公钥包/WebSocket 消息/离线消息/限流） |
| `server/deploy/` | 部署产物（systemd、Nginx、部署脚本、README） |
| `e2ee_app/` | Flutter 客户端（Android + iOS） |
| `e2ee_client/` | 命令行版客户端（加密层原型 + 自动化测试） |
| `e2ee_prototype/` | 早期加密层验证原型 |
| `.github/` | CI（iOS 构建 workflow）+ 文档 |

## 技术栈

- **客户端**：Flutter（Dart），一套代码 Android + iOS
- **加密**：`libsignal`（官方 Rust libsignal 的 Dart FFI 绑定），X3DH + Double Ratchet + Kyber 后量子
- **客户端本地存储**：SQLCipher（聊天记录）+ flutter_secure_storage（密钥、token）
- **服务端**：Python + FastAPI + SQLite，Argon2id 密码哈希
- **部署**：Nginx + Cloudflare CDN + systemd

## 安全特性

- Signal 协议（X3DH 密钥协商 + Double Ratchet 前向保密）
- 身份钥变更 → 安全码核对（60 位数字）→ 用户确认后才信任（防中间人）
- 客户端所有持久化数据加密（聊天记录 SQLCipher，密钥 Keystore/Keychain）
- 服务端零明文、登录限流、令牌只存哈希
- 服务器只暂存未投递密文，ACK 后删除

## 部署

服务端部署见 [`server/deploy/README.md`](server/deploy/README.md)。

已部署公网地址：`https://wuzhuodi.dpdns.org`

## 客户端构建

- **Android**：`cd e2ee_app && flutter build apk`
- **iOS**：GitHub Actions 构建未签名 IPA + 侧载，见 [`.github/docs/ios-side-load.md`](.github/docs/ios-side-load.md)

## 已知限制

- 元数据可见：服务器知道谁给谁发、何时发、消息大小
- iOS 无后台推送、免费证书 7 天过期
- 无历史同步、无群聊、无多设备
- 个人学习项目，未经专业安全审计
