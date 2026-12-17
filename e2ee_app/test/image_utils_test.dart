import 'dart:typed_data';

import 'package:e2ee_app/image_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  group('prepareImageForSending', () {
    test('resizes oversized image and converts to compact JPEG', () async {
      final large = img.Image(width: 2400, height: 1800);
      for (var y = 0; y < large.height; y++) {
        for (var x = 0; x < large.width; x++) {
          large.setPixelRgb(x, y, (x * 7) % 256, (y * 11) % 256, (x + y) % 256);
        }
      }
      final rawPng = Uint8List.fromList(img.encodePng(large));

      final prepared = await prepareImageForSending(rawPng, filename: 'big.png');

      expect(prepared.mime, 'image/jpeg');
      expect(prepared.name, 'big.jpg');
      expect(prepared.bytes.length, lessThanOrEqualTo(750 * 1024));

      final outImg = img.decodeImage(prepared.bytes);
      expect(outImg, isNotNull);
      expect(outImg!.width, 1600);
      expect(outImg.height, 1200);
    });

    test('passes through small PNG without re-encoding', () async {
      final small = img.Image(width: 32, height: 32);
      final rawPng = Uint8List.fromList(img.encodePng(small));

      final prepared = await prepareImageForSending(rawPng, filename: 'icon.png');

      expect(prepared.mime, 'image/png');
      expect(prepared.name, 'icon.png');
      expect(prepared.bytes, rawPng);
    });

    test('throws FormatException on empty or invalid bytes', () async {
      await expectLater(
        () => prepareImageForSending(Uint8List(0)),
        throwsFormatException,
      );
      await expectLater(
        () => prepareImageForSending(Uint8List.fromList([1, 2, 3, 4, 5])),
        throwsFormatException,
      );
    });
  });
}
