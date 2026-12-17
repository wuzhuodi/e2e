import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:libsignal/libsignal.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'crypto.dart';
import 'db.dart';
import 'message_payload.dart';

/// 一条聊天消息（支持纯文本与图片）。
class Message {
  Message({
    required this.peer,
    required this.text,
    required this.outgoing,
    required this.time,
    this.imageBytes,
    this.imageMime,
    this.imageName,
  });

  factory Message.fromPayload({
    required String peer,
    required MessagePayload payload,
    required bool outgoing,
    required DateTime time,
  }) {
    return Message(
      peer: peer,
      text: payload.text,
      outgoing: outgoing,
      time: time,
      imageBytes: payload.imageBytes,
      imageMime: payload.imageMime,
      imageName: payload.imageName,
    );
  }

  final String peer;
  final String text;
  final bool outgoing;
  final DateTime time;
  final Uint8List? imageBytes;
  final String? imageMime;
  final String? imageName;

  bool get isImage => imageBytes != null;
  String get previewText => isImage ? '[图片]' : text;
}

/// 核心业务：登录、密钥、WebSocket、收发消息、会话管理。
///
/// 聊天记录持久化到本地加密库（SQLCipher），密钥存 flutter_secure_storage。
class ChatClient extends ChangeNotifier {
  ChatClient(this.base, this.username);

  final String base;
  final String username;

  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'session_token';
  static const _userKey = 'session_user';
  static const _baseKey = 'server_base';

  Api? _api;
  CryptoSession? _crypto;
  WebSocketChannel? _channel;
  ChatDatabase? _db;

  final Map<String, List<Message>> _conversations = {};
  final List<String> _contacts = [];
  String? _error;
  bool _connected = false;

  /// 待核对身份钥变化的联系人 -> 新安全码（60 位数字）。
  final Map<String, String> _pendingIdentityChange = {};

  /// 有身份钥变化待核对的联系人列表。
  List<String> get pendingIdentityChanges =>
      List.unmodifiable(_pendingIdentityChange.keys);

  bool get connected => _connected;
  String? get error => _error;
  List<String> get contacts => List.unmodifiable(_contacts);
  List<Message> messagesOf(String peer) => _conversations[peer] ?? const [];

  /// 登录：验证 -> 保存登录状态 -> 初始化。
  Future<void> login(String password) async {
    try {
      final api = await Api.login(base, username, password);
      await _storage.write(key: _tokenKey, value: api.token);
      await _storage.write(key: _userKey, value: username);
      await _storage.write(key: _baseKey, value: base);
      await _setup(api);
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  /// 尝试用保存的登录状态自动登录；无有效会话则返回 null。
  static Future<ChatClient?> tryRestore() async {
    final token = await _storage.read(key: _tokenKey);
    final username = await _storage.read(key: _userKey);
    final base = await _storage.read(key: _baseKey);
    if (token == null || username == null || base == null) return null;
    final client = ChatClient(base, username);
    try {
      await client._setup(Api(base, token));
      return client;
    } catch (e) {
      client.dispose();
      return null; // token 失效或网络异常，回退到手动登录
    }
  }

  /// 用已获得的 token 完成初始化（密钥、公钥、数据库、WebSocket）。
  Future<void> _setup(Api api) async {
    _api = api;
    _crypto = await CryptoSession.create(username);
    await api.uploadKeys(await _crypto!.generateBundle());
    _db = await ChatDatabase.open(username);
    await _loadHistory();
    await _connectWs();
    notifyListeners();
  }

  /// 清除保存的登录状态（登出）。
  static Future<void> clearSavedSession() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _userKey);
    await _storage.delete(key: _baseKey);
  }

  Future<void> _connectWs() async {
    final wsBase = base.replaceFirst('http', 'ws');
    final channel = WebSocketChannel.connect(
      Uri.parse('$wsBase/ws?token=${_api!.token}'),
    );
    _channel = channel;
    _connected = true;
    channel.stream.listen(_handleIncoming, onDone: () {
      _connected = false;
      notifyListeners();
    }, onError: (_) {
      _connected = false;
      notifyListeners();
    });
  }

  void _handleIncoming(dynamic data) {
    final msg = jsonDecode(data as String) as Map<String, dynamic>;
    if (msg['type'] == 'message') {
      _decryptAndStore(
        msg['from'] as String,
        msg['ciphertext'] as String,
        msg,
      );
    }
  }

  Future<void> _decryptAndStore(
    String from,
    String ciphertext,
    Map<String, dynamic> raw,
  ) async {
    try {
      final plaintext = await _crypto!.decrypt(from, ciphertext);
      final payload = MessagePayload.decode(plaintext);
      await _add(
        Message.fromPayload(
          peer: from,
          payload: payload,
          outgoing: false,
          time: DateTime.now(),
        ),
        rawForDb: plaintext,
      );
      if (raw['offline'] == true) {
        _channel?.sink.add(jsonEncode({'type': 'ack', 'ids': [raw['id']]}));
      }
    } on LibSignalException catch (e) {
      debugPrint('解密失败 code=${e.code}: ${e.message}');
      if (e.code == LibSignalErrorCode.untrustedIdentity) {
        // 对方身份钥变了：删除旧会话，下次收到 pre-key 消息会重建。
        // 同时提示用户核对安全码。
        await _crypto!.sessionStore.deleteAllSessions(from);
        _addSystemNotice(from, '⚠ 对方安全码已变更，会话已重置。请核对安全码。');
        if (raw['offline'] == true) {
          _channel?.sink.add(jsonEncode({'type': 'ack', 'ids': [raw['id']]}));
        }
      } else {
        // 其他解密失败（可能是旧会话残留）：清掉该会话，提示用户重发
        await _crypto!.sessionStore.deleteAllSessions(from);
        _addSystemNotice(from, '⚠ 收到无法解密的消息（${e.code}），会话已重置，请让对方重发。');
        if (raw['offline'] == true) {
          // 消费掉，避免一直堆积
          _channel?.sink.add(jsonEncode({'type': 'ack', 'ids': [raw['id']]}));
        }
      }
    } catch (e) {
      debugPrint('解密异常: $e');
      _addSystemNotice(from, '⚠ 消息解密异常，无法显示。');
      if (raw['offline'] == true) {
        _channel?.sink.add(jsonEncode({'type': 'ack', 'ids': [raw['id']]}));
      }
    }
  }

  /// 在会话中插入一条系统提示（非加密，仅本地显示，不落库）。
  void _addSystemNotice(String peer, String text) {
    _conversations.putIfAbsent(peer, () => []).add(
          Message(peer: peer, text: text, outgoing: false, time: DateTime.now()),
        );
    if (!_contacts.contains(peer)) _contacts.add(peer);
    notifyListeners();
  }

  /// 发送文本消息（必要时先建立会话）。
  ///
  /// 每次发送前都校验对方身份钥；若变化抛 [IdentityChangedException]，不发送。
  Future<void> send(String to, String text) {
    final msg = Message(
      peer: to,
      text: text,
      outgoing: true,
      time: DateTime.now(),
    );
    return _encryptAndSend(to, text, msg);
  }

  /// 发送图片消息（图片 bytes 将作为加密载荷通过 Signal 会话发送）。
  ///
  /// 每次发送前都校验对方身份钥；若变化抛 [IdentityChangedException]，不发送。
  Future<void> sendImage(
    String to,
    Uint8List imageBytes, {
    String mime = 'image/jpeg',
    String? name,
  }) {
    final wire = MessagePayload.encodeImage(
      bytes: imageBytes,
      mime: mime,
      name: name,
    );
    final msg = Message(
      peer: to,
      text: '[图片]',
      outgoing: true,
      time: DateTime.now(),
      imageBytes: imageBytes,
      imageMime: mime,
      imageName: name,
    );
    return _encryptAndSend(to, wire, msg);
  }

  Future<void> _encryptAndSend(String to, String rawPayload, Message localMsg) async {
    try {
      // 每次发送前拉取对方公钥包，校验身份钥是否变化
      final bundle = await _api!.fetchKeys(to);
      if (!await _crypto!.verifyIdentity(to, bundle)) {
        throw IdentityChangedException(to, bundle);
      }
      if (!await _crypto!.hasSession(to)) {
        await _crypto!.establishSession(to, bundle);
      }
      final b64 = await _crypto!.encrypt(to, rawPayload);
      _channel?.sink.add(jsonEncode({
        'type': 'message',
        'to': to,
        'id': _genId(),
        'ciphertext': b64,
      }));
      await _add(localMsg, rawForDb: rawPayload);
    } on IdentityChangedException catch (e) {
      // 记下待核对状态，供 UI 弹窗
      final peerIdentity = PublicKey.deserialize(
        bytes: base64Decode(e.bundle['identity_pub'] as String),
      );
      _pendingIdentityChange[e.peer] =
          await _crypto!.safetyNumberWithKey(e.peer, peerIdentity);
      notifyListeners();
      rethrow;
    }
  }

  /// 用户核对安全码后接受新身份钥，返回是否成功（并重发原消息）。
  Future<void> acceptIdentityChange(String peer) async {
    final bundle = await _api!.fetchKeys(peer);
    await _crypto!.acceptIdentityChange(peer, bundle);
    _pendingIdentityChange.remove(peer);
    notifyListeners();
  }

  /// 拒绝身份钥变化。
  void rejectIdentityChange(String peer) {
    _pendingIdentityChange.remove(peer);
    notifyListeners();
  }

  /// 某联系人的待核对安全码，无则 null。
  String? pendingSafetyNumber(String peer) => _pendingIdentityChange[peer];

  /// 手动添加联系人（会话列表用）。
  void addContact(String name) {
    if (!_contacts.contains(name)) {
      _contacts.add(name);
      notifyListeners();
    }
  }

  /// 与 [peer] 的安全码（60 位数字），需已建立会话（有对方身份钥）。
  Future<String> safetyNumber(String peer) async {
    final crypto = _crypto!;
    final peerIdentity = await crypto.identityStore.getIdentity(
      ProtocolAddress(name: peer, deviceId: 1),
    );
    if (peerIdentity == null) {
      throw Exception('尚未与该联系人建立会话，无法计算安全码');
    }
    final fp = Fingerprint(
      iterations: 5200,
      version: 2,
      localIdentifier: Uint8List.fromList(utf8.encode(username)),
      localPublicKey: crypto.identity.publicKey,
      remoteIdentifier: Uint8List.fromList(utf8.encode(peer)),
      remotePublicKey: peerIdentity.serialize(),
    );
    return fp.displayString();
  }

  Future<void> _add(Message m, {String? rawForDb}) async {
    _conversations.putIfAbsent(m.peer, () => []).add(m);
    if (!_contacts.contains(m.peer)) _contacts.add(m.peer);
    await _db?.insertMessage(
      peer: m.peer,
      outgoing: m.outgoing,
      text: rawForDb ?? m.text,
    );
    notifyListeners();
  }

  /// 从加密库加载历史消息与会话列表。
  Future<void> _loadHistory() async {
    final peers = await _db!.getPeers();
    for (final peer in peers) {
      final stored = await _db!.loadMessages(peer);
      if (!_contacts.contains(peer)) _contacts.add(peer);
      _conversations[peer] = stored
          .map((m) => Message.fromPayload(
                peer: m.peer,
                payload: MessagePayload.decode(m.text),
                outgoing: m.outgoing,
                time: m.time,
              ))
          .toList();
    }
  }

  @override
  void dispose() {
    _channel?.sink.close();
    _db?.close();
    super.dispose();
  }

  String _genId() {
    final r = Random.secure();
    return '${DateTime.now().microsecondsSinceEpoch}-${r.nextInt(0xFFFFFF)}';
  }
}
