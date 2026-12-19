import 'package:flutter/foundation.dart';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:printing/printing.dart';

import 'print_models.dart';

class PrintRenderer {
  Future<PrintDocument> prepare(
    PrintDocument document,
    PrinterConfig config,
  ) async {
    final prepared = <PrintElement>[];
    for (final element in document.elements) {
      if (element case PrintPdfPage(:final pdfBytes, :final page)) {
        try {
          final dpi = config.dotsPerInch;
          if (dpi == null || dpi <= 0) {
            throw StateError('Atur DPI printer sebelum merender halaman PDF.');
          }
          final raster = await Printing.raster(
            pdfBytes,
            pages: [page],
            dpi: dpi.toDouble(),
          ).first;
          final pngBytes = await raster.toPng();
          prepared.add(
            PrintImage(
              pngBytes,
              widthMm: config.contentWidthMm,
              heightMm: config.contentHeightMm,
            ),
          );
        } catch (error) {
          throw PrintEngineException(
            PrintFailureStage.render,
            'Gagal merender halaman PDF ${page + 1}.',
            cause: error,
          );
        }
      } else if (element case PrintImage(:final bytes)) {
        if (img.decodeImage(bytes) == null) {
          throw const PrintEngineException(
            PrintFailureStage.render,
            'Format gambar tidak didukung; gunakan PNG atau JPG.',
          );
        }
        prepared.add(element);
      } else {
        prepared.add(element);
      }
    }
    return PrintDocument(title: document.title, elements: prepared);
  }

  Future<Uint8List> imageAsPng(PrintImage image) async {
    try {
      final decoded = img.decodeImage(image.bytes);
      if (decoded == null) throw const FormatException('Invalid image.');
      return Uint8List.fromList(img.encodePng(decoded));
    } catch (error) {
      throw PrintEngineException(
        PrintFailureStage.render,
        'Gagal menyiapkan gambar untuk printer.',
        cause: error,
      );
    }
  }
}
