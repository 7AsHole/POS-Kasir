import 'dart:typed_data';

import 'command_generators.dart';
import 'print_models.dart';
import 'print_renderer.dart';
import 'printer_transport.dart';

class PrintJobResult {
  const PrintJobResult({required this.bytesSent, required this.commandBytes});

  /// Means the transport accepted all bytes; it does not verify paper output.
  final bool bytesSent;
  final Uint8List commandBytes;

  int get byteLength => commandBytes.length;
  String get hexDump => rawBytesHex(commandBytes);
}

class ThermalPrintEngine {
  ThermalPrintEngine({PrintRenderer? renderer})
    : renderer = renderer ?? PrintRenderer();

  final PrintRenderer renderer;

  Future<PrintJobResult> print({
    required PrintDocument document,
    required PrinterConfig config,
    required PrinterTransport transport,
  }) async {
    final prepared = await renderer.prepare(document, config);
    late final Uint8List bytes;
    try {
      bytes = commandGeneratorFor(config.protocol).generate(prepared, config);
    } catch (error) {
      if (error is PrintEngineException) rethrow;
      throw PrintEngineException(
        PrintFailureStage.commandGeneration,
        'Gagal membuat perintah ${config.protocol.name}.',
        cause: error,
      );
    }
    await transport.send(bytes);
    return PrintJobResult(
      bytesSent: true,
      commandBytes: Uint8List.fromList(bytes),
    );
  }
}

String rawBytesHex(Uint8List bytes, {int bytesPerLine = 16}) {
  final output = StringBuffer();
  for (var offset = 0; offset < bytes.length; offset += bytesPerLine) {
    final end = (offset + bytesPerLine).clamp(0, bytes.length);
    final line = bytes.sublist(offset, end);
    output
      ..write(offset.toRadixString(16).padLeft(6, '0'))
      ..write('  ')
      ..writeln(line.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' '));
  }
  return output.toString();
}
