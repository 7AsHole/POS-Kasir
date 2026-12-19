import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'print_models.dart';

abstract interface class PrinterCommandGenerator {
  Uint8List generate(PrintDocument document, PrinterConfig config);
}

class EscPosCommandGenerator implements PrinterCommandGenerator {
  @override
  Uint8List generate(PrintDocument document, PrinterConfig config) {
    final margin = config.leftMarginDots.clamp(0, 65535);
    final output = <int>[
      0x1b,
      0x40,
      0x1d,
      0x4c,
      margin & 0xff,
      (margin >> 8) & 0xff,
    ];
    for (final element in document.elements) {
      switch (element) {
        case PrintText(
          :final text,
          :final alignment,
          :final bold,
          :final scale,
        ):
          if (scale < 1 || scale > 8) {
            throw const FormatException('Skala font ESC/POS harus 1–8.');
          }
          output.addAll([0x1b, 0x61, _alignmentCode(alignment)]);
          output.addAll([0x1b, 0x45, bold ? 1 : 0]);
          output.addAll([0x1d, 0x21, ((scale - 1) << 4) | (scale - 1)]);
          output.addAll(utf8.encode(text));
          output.add(0x0a);
        case PrintImage image:
          if (image.xMm != 0 || image.yMm != 0) {
            throw const FormatException(
              'Posisi gambar ESC/POS belum didukung; gunakan posisi 0,0.',
            );
          }
          output.addAll(_escPosRaster(image, config));
        case PrintQrCode qr:
          if (qr.xMm != 0 || qr.yMm != 0) {
            throw const FormatException(
              'Posisi QR ESC/POS belum didukung; gunakan posisi 0,0.',
            );
          }
          output.addAll(_escPosQr(qr));
        case PrintBarcode barcode:
          if (barcode.xMm != 0 || barcode.yMm != 0) {
            throw const FormatException(
              'Posisi barcode ESC/POS belum didukung; gunakan posisi 0,0.',
            );
          }
          output.addAll(_escPosBarcode(barcode, config));
        case PrintPdfPage():
          throw const FormatException(
            'PDF harus dirender sebelum membuat perintah printer.',
          );
      }
    }
    output.addAll([0x1b, 0x64, 3]);
    if (config.cutPaper) output.addAll([0x1d, 0x56, 0]);
    return Uint8List.fromList(output);
  }

  List<int> _escPosRaster(PrintImage element, PrinterConfig config) {
    final decoded = img.decodeImage(element.bytes);
    if (decoded == null) throw const FormatException('Gambar tidak valid.');
    final width = config.dotsForMm(element.widthMm);
    final height = config.dotsForMm(element.heightMm);
    final resized = img.copyResize(decoded, width: width, height: height);
    final rowBytes = (width + 7) ~/ 8;
    final raster = Uint8List(rowBytes * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = resized.getPixel(x, y);
        final luminance = (0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b);
        if (luminance < 180) {
          raster[y * rowBytes + x ~/ 8] |= 0x80 >> (x % 8);
        }
      }
    }
    return [
      0x1d,
      0x76,
      0x30,
      0,
      rowBytes & 0xff,
      (rowBytes >> 8) & 0xff,
      height & 0xff,
      (height >> 8) & 0xff,
      ...raster,
      0x0a,
    ];
  }

  List<int> _escPosQr(PrintQrCode qr) {
    if (qr.data.isEmpty || qr.size < 1 || qr.size > 16) {
      throw const FormatException('Data/ukuran QR tidak valid.');
    }
    final data = utf8.encode(qr.data);
    final length = data.length + 3;
    return [
      0x1d,
      0x28,
      0x6b,
      4,
      0,
      49,
      65,
      50,
      0,
      0x1d,
      0x28,
      0x6b,
      3,
      0,
      49,
      67,
      qr.size,
      0x1d,
      0x28,
      0x6b,
      3,
      0,
      49,
      69,
      48,
      0x1d,
      0x28,
      0x6b,
      length & 0xff,
      (length >> 8) & 0xff,
      49,
      80,
      48,
      ...data,
      0x1d,
      0x28,
      0x6b,
      3,
      0,
      49,
      81,
      48,
      0x0a,
    ];
  }

  List<int> _escPosBarcode(PrintBarcode barcode, PrinterConfig config) {
    if (barcode.data.isEmpty ||
        !RegExp(r'^[\x20-\x7E]+$').hasMatch(barcode.data)) {
      throw const FormatException('Barcode harus berisi ASCII yang valid.');
    }
    final height = config.dotsForMm(barcode.heightMm).clamp(1, 255);
    final data = utf8.encode('{B${barcode.data}');
    return [
      0x1d,
      0x68,
      height,
      0x1d,
      0x77,
      2,
      0x1d,
      0x6b,
      73,
      data.length,
      ...data,
      0x0a,
    ];
  }
}

class TsplCommandGenerator implements PrinterCommandGenerator {
  @override
  Uint8List generate(PrintDocument document, PrinterConfig config) {
    if (config.directionDegrees != 0 && config.directionDegrees != 180) {
      throw const FormatException('TSPL mendukung arah 0 atau 180 derajat.');
    }
    final output = BytesBuilder(copy: false);
    void addCommand(String value) => output.add(utf8.encode(value));
    addCommand(
      'SIZE ${config.paperWidthMm} mm, ${config.paperHeightMm} mm\r\n',
    );
    addCommand('GAP 0 mm, 0 mm\r\n');
    addCommand(
      'DIRECTION ${config.directionDegrees == 0 ? 0 : 1}\r\n'
      'CODEPAGE UTF-8\r\nCLS\r\n',
    );
    var cursorYDots = 0;

    for (final element in document.elements) {
      switch (element) {
        case PrintText text:
          final x = config.dotsForMm(text.xMm) + config.leftMarginDots;
          final y = text.yMm > 0
              ? config.dotsForMm(text.yMm)
              : cursorYDots;
          final scale = text.scale.clamp(1, 8);
          final escaped = text.text.replaceAll('"', '\\"');
          addCommand('TEXT $x,$y,"0",0,$scale,$scale,"$escaped"\r\n');
          cursorYDots = y + (config.tsplLineSpacingDots * scale);
        case PrintImage image:
          final x = config.dotsForMm(image.xMm) + config.leftMarginDots;
          final y = image.yMm > 0
              ? config.dotsForMm(image.yMm)
              : cursorYDots;
          final width = config.dotsForMm(image.widthMm);
          final height = config.dotsForMm(image.heightMm);
          final data = _monochrome(image.bytes, width, height);
          final rowBytes = (width + 7) ~/ 8;
          addCommand('BITMAP $x,$y,$rowBytes,$height,0,');
          output.add(data);
          addCommand('\r\n');
          cursorYDots = y + height + config.tsplLineSpacingDots;
        case PrintQrCode qr:
          final x = config.dotsForMm(qr.xMm) + config.leftMarginDots;
          final y = qr.yMm > 0 ? config.dotsForMm(qr.yMm) : cursorYDots;
          final size = qr.size.clamp(1, 16);
          final escaped = qr.data.replaceAll('"', '\\"');
          addCommand('QRCODE $x,$y,L,$size,A,0,M2,S7,"$escaped"\r\n');
          cursorYDots = y + (size * 5) + config.tsplLineSpacingDots;
        case PrintBarcode barcode:
          final x = config.dotsForMm(barcode.xMm) + config.leftMarginDots;
          final y = barcode.yMm > 0
              ? config.dotsForMm(barcode.yMm)
              : cursorYDots;
          final height = config.dotsForMm(barcode.heightMm);
          final escaped = barcode.data.replaceAll('"', '\\"');
          addCommand('BARCODE $x,$y,"128",$height,1,0,2,2,"$escaped"\r\n');
          cursorYDots = y + height + config.tsplLineSpacingDots;
        case PrintPdfPage():
          throw const FormatException(
            'PDF harus dirender sebelum membuat perintah printer.',
          );
      }
    }
    addCommand('PRINT 1,1\r\n');
    return output.takeBytes();
  }

  Uint8List _monochrome(Uint8List bytes, int width, int height) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('Gambar tidak valid.');
    final resized = img.copyResize(decoded, width: width, height: height);
    final rowBytes = (width + 7) ~/ 8;
    final raster = Uint8List(rowBytes * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = resized.getPixel(x, y);
        final luminance = 0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b;
        if (luminance < 180) {
          raster[y * rowBytes + x ~/ 8] |= 0x80 >> (x % 8);
        }
      }
    }
    return raster;
  }
}

class RawTextCommandGenerator implements PrinterCommandGenerator {
  @override
  Uint8List generate(PrintDocument document, PrinterConfig config) {
    final output = BytesBuilder(copy: false);
    for (final element in document.elements) {
      if (element case PrintText(:final text)) {
        output.add(utf8.encode('$text\r\n'));
      } else {
        throw const FormatException('Mode raw hanya mendukung konten teks.');
      }
    }
    return output.takeBytes();
  }
}

PrinterCommandGenerator commandGeneratorFor(PrinterProtocol protocol) =>
    switch (protocol) {
      PrinterProtocol.escPos => EscPosCommandGenerator(),
      PrinterProtocol.tspl => TsplCommandGenerator(),
      PrinterProtocol.raw => RawTextCommandGenerator(),
    };

int _alignmentCode(PrintAlignment alignment) => switch (alignment) {
  PrintAlignment.left => 0,
  PrintAlignment.center => 1,
  PrintAlignment.right => 2,
};
