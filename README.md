# E2EE Chat（端到端加密聊天 · 个人学习版）

基于 Signal 协议（X3DH + Double Ratchet）的端到端加密 1 对 1 文字聊天，3~4 人场景。

## 架构

```
[Flutter App] ── HTTPS/WSS ──> Cloudflare CDN ──> Nginx (443) ──> FastAPI (127.0.0.1:8000)
  (Android/iOS/Windows)                                             └─ SQLite（账号/公钥/离线密文）
```

服务器**不保存明文、私钥、聊天历史**，只存账号、公钥包、未投递密文（投递后删除，7 天兜底清理）。

## 目录结构

| 目录 | 说明 |
|---|---|
| `server/` | FastAPI 服务端（登录/会话/公钥包/WebSocket 消息/离线消息/限流/清理） |
| `server/deploy/` | 部署产物（systemd、Nginx、部署脚本、README） |
| `e2ee_app/` | Flutter 客户端（Android + iOS + Windows） |
| `e2ee_client/` | 命令行版客户端（加密层原型 + 自动化测试） |
| `e2ee_prototype/` | 早期加密层验证原型 |
| `.github/workflows/` | CI 构建（Android / iOS / Windows 三平台） |
| `.github/docs/` | iOS 侧载文档 |

## 技术栈

- **客户端**：Flutter（Dart），一套代码三平台（Android / iOS / Windows）
- **加密**：`libsignal`（官方 Rust libsignal 的 Dart FFI 绑定），X3DH + Double Ratchet + Kyber 后量子
- **客户端本地存储**：SQLCipher（聊天记录）+ flutter_secure_storage（密钥、token）
- **服务端**：Python + FastAPI + SQLite，Argon2id 密码哈希
- **部署**：Nginx + Cloudflare CDN + systemd

## 安全特性

- Signal 协议（X3DH 密钥协商 + Double Ratchet 前向保密）
- 身份钥变更 → 安全码核对（60 位数字）→ 用户确认后才信任（防中间人攻击）
- 客户端所有持久化数据加密（聊天记录 SQLCipher，密钥 Keystore/Keychain）
- 服务端零明文、登录限流、令牌只存哈希
- 服务器只暂存未投递密文，ACK 后删除

## 部署

服务端部署见 [`server/deploy/README.md`](server/deploy/README.md)。

已部署公网地址：`https://wuzhuodi.dpdns.org`

## 客户端构建（三个平台）

### 方式一：GitHub Actions 一键构建（推荐）

仓库已配好三个平台的 CI workflow（都在 `.github/workflows/`）：

| 平台 | Workflow | 产物 |
|---|---|---|
| Android | `android.yml` | `app-release.apk` |
| iOS | `ios.yml` | `e2ee_app-unsigned.ipa`（需侧载签名） |
| Windows | `windows.yml` | `e2ee_app-windows.zip`（解压即用） |

**触发方式**：
1. 手动：GitHub 仓库 → `Actions` → 选平台 workflow → `Run workflow`
2. 或打 tag：`git tag v0.1.0 && git push origin v0.1.0`（三个 workflow 同时构建）

产物在每次运行的 `Artifacts` 下载。

### 方式二：本地构建

**Android**（需 Android SDK + NDK）：
```bash
cd e2ee_app
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

**Windows**（需 Visual Studio C++ 工作负载）：
```bash
cd e2ee_app
flutter build windows --release
# 产物：build/windows/x64/runner/Release/
```

**iOS**（需 macOS + Xcode，本机可无）：
- 本机：`flutter build ios --release --no-codesign`
- 无 Mac 场景走 GitHub Actions（见上），再侧载。

## 客户端使用

三个平台 app 登录时，服务器地址统一填：

```
https://wuzhuodi.dpdns.org
```

账号为管理员在服务器预创建（`manage.py create_user`），无注册入口。

## iOS 侧载

见 [`.github/docs/ios-side-load.md`](.github/docs/ios-side-load.md)。免费 Apple ID 证书 7 天过期，需定期重签。

## 已知限制

- 元数据可见：服务器知道谁给谁发、何时发、消息大小
- iOS 无后台推送、免费证书 7 天过期
- 无历史同步、无群聊、无多设备
- 个人学习项目，未经专业安全审计
