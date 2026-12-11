import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';

/// 一条持久化的聊天消息。
class StoredMessage {
  StoredMessage({
    required this.peer,
    required this.outgoing,
    required this.text,
    required this.time,
  });

  final String peer;
  final bool outgoing;
  final String text;
  final DateTime time;
}

/// 加密本地数据库：聊天记录持久化（SQLCipher 4.x）。
///
/// 数据库密钥随机生成后存于 flutter_secure_storage（Android Keystore / iOS Keychain）。
/// 每个用户一个数据库文件，密钥全局一份（该设备上）。
class ChatDatabase {
  ChatDatabase._(this._db);

  final Database _db;
  static const _storage = FlutterSecureStorage();
  static const _dbKeyName = 'db_key';

  /// 打开（或创建）加密数据库，并初始化表结构。
  static Future<ChatDatabase> open(String username) async {
    // 1. 获取或生成数据库密钥
    var key = await _storage.read(key: _dbKeyName);
    if (key == null) {
      key = _randomHex(32);
      await _storage.write(key: _dbKeyName, value: key);
    }

    // 2. 打开加密数据库
    final path = p.join(await getDatabasesPath(), 'chat_$username.db');
    final db = await openDatabase(
      path,
      password: key,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE messages (
            id        INTEGER PRIMARY KEY AUTOINCREMENT,
            peer_id   TEXT NOT NULL,
            direction INTEGER NOT NULL,
            plaintext TEXT NOT NULL,
            timestamp INTEGER NOT NULL
          )
        ''');
      },
    );

    return ChatDatabase._(db);
  }

  /// 插入一条消息。
  Future<void> insertMessage({
    required String peer,
    required bool outgoing,
    required String text,
  }) async {
    await _db.insert('messages', {
      'peer_id': peer,
      'direction': outgoing ? 0 : 1,
      'plaintext': text,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// 读取与 [peer] 的全部历史消息（按时间升序）。
  Future<List<StoredMessage>> loadMessages(String peer) async {
    final rows = await _db.query(
      'messages',
      where: 'peer_id = ?',
      whereArgs: [peer],
      orderBy: 'timestamp ASC',
    );
    return rows
        .map((r) => StoredMessage(
              peer: r['peer_id'] as String,
              outgoing: (r['direction'] as int) == 0,
              text: r['plaintext'] as String,
              time: DateTime.fromMillisecondsSinceEpoch(r['timestamp'] as int),
            ))
        .toList();
  }

  /// 所有有聊天记录的联系人（按最近消息时间倒序）。
  Future<List<String>> getPeers() async {
    final rows = await _db.rawQuery(
      'SELECT peer_id FROM messages GROUP BY peer_id ORDER BY MAX(timestamp) DESC',
    );
    return rows.map((r) => r['peer_id'] as String).toList();
  }

  Future<void> close() => _db.close();

  static String _randomHex(int bytes) {
    final r = Random.secure();
    final buf = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      buf.write(r.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }
}
