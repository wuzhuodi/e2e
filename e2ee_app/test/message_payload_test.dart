import 'dart:convert';
import 'dart:typed_data';

import 'package:e2ee_app/message_payload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MessagePayload', () {
    test('plain text roundtrip preserves text', () {
      final p = MessagePayload.decode('你好，世界');
      expect(p.isImage, isFalse);
      expect(p.text, '你好，世界');
      expect(p.imageBytes, isNull);
    });

    test('arbitrary user JSON without envelope stays plain text', () {
      const raw = '{"type":"image","text":"not an envelope"}';
      final p = MessagePayload.decode(raw);
      expect(p.isImage, isFalse);
      expect(p.text, raw);
    });

    test('image encode and decode roundtrip preserves bytes and metadata', () {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      final wire = MessagePayload.encodeImage(
        bytes: bytes,
        mime: 'image/jpeg',
        name: 'photo.jpg',
      );
      final decoded = MessagePayload.decode(wire);

      expect(decoded.isImage, isTrue);
      expect(decoded.text, '[图片]');
      expect(decoded.imageBytes, bytes);
      expect(decoded.imageMime, 'image/jpeg');
      expect(decoded.imageName, 'photo.jpg');
    });

    test('rejects invalid or empty image payload cleanly', () {
      final emptyData = jsonEncode({
        MessagePayload.envelopeKey: MessagePayload.version,
        'type': 'image',
        'data': '',
      });
      final decoded = MessagePayload.decode(emptyData);
      expect(decoded.isImage, isFalse);
      expect(decoded.text, '[图片消息无效]');
    });
  });
}
