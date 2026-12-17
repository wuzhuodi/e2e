import 'dart:convert';
import 'dart:typed_data';

/// 解密后的消息内容：纯文本或内嵌图片。
///
/// 图片通过版本化的 JSON 信封序列化后再走 Signal 协议端到端加密，
/// 对服务端和旧版纯文本客户端保持协议层兼容。
class MessagePayload {
  const MessagePayload._({
    required this.isImage,
    required this.text,
    this.imageBytes,
    this.imageMime,
    this.imageName,
  });

  const MessagePayload.text(String text)
      : this._(isImage: false, text: text);

  const MessagePayload.image({
    required Uint8List bytes,
    required String mime,
    String? name,
  }) : this._(
          isImage: true,
          text: '[图片]',
          imageBytes: bytes,
          imageMime: mime,
          imageName: name,
        );

  static const int version = 1;
  static const String envelopeKey = '__e2ee_v';
  static const int maxImageBytes = 2 * 1024 * 1024;

  final bool isImage;
  final String text;
  final Uint8List? imageBytes;
  final String? imageMime;
  final String? imageName;

  /// 将图片序列化为可加密 / 可落库的信封 JSON 字符串。
  static String encodeImage({
    required Uint8List bytes,
    String mime = 'image/jpeg',
    String? name,
  }) {
    return jsonEncode({
      envelopeKey: version,
      'type': 'image',
      'mime': mime,
      if (name != null && name.isNotEmpty) 'name': name,
      'data': base64Encode(bytes),
    });
  }

  /// 解析本地存储或 Signal 解密后的明文字符串。
  static MessagePayload decode(String raw) {
    if (!raw.trimLeft().startsWith('{')) {
      return MessagePayload.text(raw);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return MessagePayload.text(raw);
      }
      if (decoded[envelopeKey] != version || decoded['type'] != 'image') {
        return MessagePayload.text(raw);
      }
      final dataStr = decoded['data'];
      if (dataStr is! String || dataStr.isEmpty) {
        return const MessagePayload.text('[图片消息无效]');
      }
      final bytes = base64Decode(dataStr);
      if (bytes.isEmpty || bytes.length > maxImageBytes) {
        return const MessagePayload.text('[图片消息损坏或过大]');
      }
      final mime = decoded['mime'] is String ? decoded['mime'] as String : 'image/jpeg';
      final name = decoded['name'] is String ? decoded['name'] as String : null;
      return MessagePayload.image(bytes: bytes, mime: mime, name: name);
    } catch (_) {
      return MessagePayload.text(raw);
    }
  }
}
