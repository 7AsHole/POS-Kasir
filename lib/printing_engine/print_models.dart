import 'dart:typed_data';

enum PrintAlignment { left, center, right }

enum PrinterProtocol { escPos, tspl, raw }

enum PrinterConnectionType { bluetooth, usb, network }

sealed class PrintElement {
  const PrintElement();
}

class PrintText extends PrintElement {
  const PrintText(
    this.text, {
    this.alignment = PrintAlignment.left,
    this.bold = false,
    this.scale = 1,
    this.xMm = 0,
    this.yMm = 0,
  });

  final String text;
  final PrintAlignment alignment;
  final bool bold;
  final int scale;
  final double xMm;
  final double yMm;
}

class PrintImage extends PrintElement {
  const PrintImage(
    this.bytes, {
    required this.widthMm,
    required this.heightMm,
    this.xMm = 0,
    this.yMm = 0,
  });

  final Uint8List bytes;
  final double widthMm;
  final double heightMm;
  final double xMm;
  final double yMm;
}

class PrintQrCode extends PrintElement {
  const PrintQrCode(this.data, {this.xMm = 0, this.yMm = 0, this.size = 6});

  final String data;
  final double xMm;
  final double yMm;
  final int size;
}

class PrintBarcode extends PrintElement {
  const PrintBarcode(
    this.data, {
    this.xMm = 0,
    this.yMm = 0,
    this.heightMm = 12,
  });

  final String data;
  final double xMm;
  final double yMm;
  final double heightMm;
}

class PrintPdfPage extends PrintElement {
  const PrintPdfPage(this.pdfBytes, {this.page = 0});

  final Uint8List pdfBytes;
  final int page;
}

class PrintDocument {
  const PrintDocument({required this.title, required this.elements});

  final String title;
  final List<PrintElement> elements;
}

class PrinterConfig {
  const PrinterConfig({
    this.connectionType = PrinterConnectionType.bluetooth,
    this.protocol = PrinterProtocol.escPos,
    this.paperWidthMm = 80,
    this.paperHeightMm = 100,
    this.contentWidthMm = 60,
    this.contentHeightMm = 75,
    this.directionDegrees = 0,
    this.tsplLineSpacingDots = 40,
    this.leftMarginDots = 12,
    this.dotsPerInch,
    this.printDensity,
    this.cutPaper = true,
  });

  final PrinterConnectionType connectionType;
  final PrinterProtocol protocol;
  final double paperWidthMm;
  final double paperHeightMm;
  final double contentWidthMm;
  final double contentHeightMm;
  final int directionDegrees;
  final int tsplLineSpacingDots;
  final int leftMarginDots;

  final int? dotsPerInch;
  final int? printDensity;
  final bool cutPaper;

  int dotsForMm(double millimeters) {
    if (millimeters == 0) return 0;
    final dpi = dotsPerInch;
    if (dpi == null || dpi <= 0) {
      throw StateError(
        'Atur DPI printer sebelum memakai ukuran dalam milimeter.',
      );
    }
    return (millimeters * dpi / 25.4).round();
  }
}

enum PrintFailureStage {
  render,
  commandGeneration,
  encoding,
  transport,
  printer,
}

class PrintEngineException implements Exception {
  const PrintEngineException(this.stage, this.message, {this.cause});

  final PrintFailureStage stage;
  final String message;
  final Object? cause;

  @override
  String toString() => 'PrintEngineException(${stage.name}): $message';
}
