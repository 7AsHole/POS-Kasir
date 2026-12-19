import 'dart:typed_data';

import 'package:image/image.dart' as img;

const maxMenuImageBytes = 2 * 1024 * 1024;

/// Compresses a large menu photo to JPEG while preserving its orientation.
/// Image encoding runs in a background isolate when called through [compute].
Uint8List compressMenuImage(Uint8List sourceBytes) {
  final decoded = img.decodeImage(sourceBytes);
  if (decoded == null) {
    throw const FormatException('Format gambar tidak didukung untuk kompresi.');
  }

  var image = img.bakeOrientation(decoded);
  if (image.hasAlpha) {
    final background = img.Image(
      width: image.width,
      height: image.height,
      numChannels: 3,
    );
    img.fill(background, color: img.ColorRgb8(255, 255, 255));
    image = img.compositeImage(background, image);
  }

  var quality = 86;

  for (var attempt = 0; attempt < 40; attempt++) {
    final encoded = img.encodeJpg(image, quality: quality);
    if (encoded.length <= maxMenuImageBytes) return Uint8List.fromList(encoded);

    if (quality > 50) {
      quality -= 9;
      continue;
    }

    final nextWidth = (image.width * 0.75).round();
    if (nextWidth < 320 || nextWidth >= image.width) break;
    image = img.copyResize(image, width: nextWidth);
    quality = 80;
  }

  throw const FormatException(
    'Gambar terlalu besar untuk dikompres hingga 2 MB.',
  );
}
