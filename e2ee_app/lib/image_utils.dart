import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 预处理后准备加密发送的图片数据。
class PreparedImage {
  const PreparedImage({
    required this.bytes,
    required this.mime,
    required this.name,
  });

  final Uint8List bytes;
  final String mime;
  final String name;
}

/// 跨平台图片压缩与格式规范化（在后台 Isolate 执行，避免阻塞 UI）。
///
/// - 小体积 GIF（<= 750 KB）保留原样以支持动图。
/// - 小体积常见静态图（<= 400 KB 的 JPEG/PNG/WebP）直接发送。
/// - 其余图片自动纠正方向、缩放到最长边 <= 1600px 并压为 JPEG（<= 750 KB）。
Future<PreparedImage> prepareImageForSending(
  Uint8List rawBytes, {
  String filename = 'image.jpg',
}) {
  return Isolate.run(() => _prepareSync(rawBytes, filename));
}

const int _passthroughMaxBytes = 400 * 1024;
const int _targetMaxBytes = 750 * 1024;
const int _hardMaxBytes = 1024 * 1024;
const int _maxDimension = 1600;

PreparedImage _prepareSync(Uint8List rawBytes, String filename) {
  if (rawBytes.isEmpty) {
    throw const FormatException('图片文件为空');
  }

  final detectedMime = _detectMime(rawBytes);
  if (detectedMime == 'image/gif' && rawBytes.length <= _targetMaxBytes) {
    return PreparedImage(bytes: rawBytes, mime: 'image/gif', name: filename);
  }

  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    throw const FormatException('不支持的图片格式或文件已损坏');
  }

  final needsResize =
      decoded.width > _maxDimension || decoded.height > _maxDimension;
  final hasRotation = (decoded.exif.imageIfd.orientation ?? 1) != 1;
  if (detectedMime != null &&
      !needsResize &&
      !hasRotation &&
      rawBytes.length <= _passthroughMaxBytes) {
    return PreparedImage(bytes: rawBytes, mime: detectedMime, name: filename);
  }

  final oriented = img.bakeOrientation(decoded);
  var current = _resizeIfNeeded(oriented, _maxDimension);

  var encoded = Uint8List.fromList(img.encodeJpg(current, quality: 82));
  if (encoded.length > _targetMaxBytes) {
    encoded = Uint8List.fromList(img.encodeJpg(current, quality: 65));
  }
  if (encoded.length > _targetMaxBytes) {
    current = _resizeIfNeeded(current, 1024);
    encoded = Uint8List.fromList(img.encodeJpg(current, quality: 65));
  }
  if (encoded.length > _hardMaxBytes) {
    throw const FormatException('图片压缩后仍超过限制，请选择更小的图片');
  }

  return PreparedImage(
    bytes: encoded,
    mime: 'image/jpeg',
    name: _withJpgExtension(filename),
  );
}

img.Image _resizeIfNeeded(img.Image src, int maxDim) {
  if (src.width <= maxDim && src.height <= maxDim) return src;
  if (src.width >= src.height) {
    return img.copyResize(
      src,
      width: maxDim,
      interpolation: img.Interpolation.linear,
    );
  }
  return img.copyResize(
    src,
    height: maxDim,
    interpolation: img.Interpolation.linear,
  );
}

String _withJpgExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name.jpg';
  return '${name.substring(0, dot)}.jpg';
}

String? _detectMime(Uint8List b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A) {
    return 'image/png';
  }
  if (b.length >= 6 &&
      b[0] == 0x47 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x38 &&
      (b[4] == 0x37 || b[4] == 0x39) &&
      b[5] == 0x61) {
    return 'image/gif';
  }
  if (b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return 'image/webp';
  }
  return null;
}
