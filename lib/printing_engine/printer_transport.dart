import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';

import 'print_models.dart';

abstract interface class PrinterTransport {
  Future<void> send(Uint8List bytes);
}

class BluetoothClassicPrinterTransport implements PrinterTransport {
  BluetoothClassicPrinterTransport(
    this.connection, {
    this.chunkSize = 512,
    this.chunkDelay = const Duration(milliseconds: 20),
    this.timeout = const Duration(seconds: 30),
  });

  final BtcConnection connection;
  final int chunkSize;
  final Duration chunkDelay;
  final Duration timeout;

  @override
  Future<void> send(Uint8List bytes) async {
    if (!connection.isConnected) {
      throw const PrintEngineException(
        PrintFailureStage.transport,
        'Koneksi Bluetooth sudah terputus.',
      );
    }
    try {
      for (var offset = 0; offset < bytes.length; offset += chunkSize) {
        final end = (offset + chunkSize).clamp(0, bytes.length);
        await connection.output.writeBytes(bytes.sublist(offset, end));
        if (end < bytes.length) await Future<void>.delayed(chunkDelay);
      }
      await connection.output.allSent.timeout(timeout);
    } catch (error) {
      if (error is PrintEngineException) rethrow;
      throw PrintEngineException(
        PrintFailureStage.transport,
        'Pengiriman byte Bluetooth gagal atau timeout.',
        cause: error,
      );
    }
  }
}

/// Adapter point for USB or network drivers supplied by a platform plugin.
/// This project does not yet have a native USB/network printer plugin wired in.
class CallbackPrinterTransport implements PrinterTransport {
  const CallbackPrinterTransport(this.write);

  final Future<void> Function(Uint8List bytes) write;

  @override
  Future<void> send(Uint8List bytes) async {
    try {
      await write(bytes);
    } catch (error) {
      throw PrintEngineException(
        PrintFailureStage.transport,
        'Transport printer gagal mengirim data.',
        cause: error,
      );
    }
  }
}

/// Transport extension point for an app-specific USB printer driver.
class UsbPrinterTransport extends CallbackPrinterTransport {
  const UsbPrinterTransport(super.write);
}

/// Transport extension point for an app-specific network printer driver.
class NetworkPrinterTransport extends CallbackPrinterTransport {
  const NetworkPrinterTransport(super.write);
}

class MockPrinterTransport implements PrinterTransport {
  Uint8List? lastBytes;
  Object? failure;

  @override
  Future<void> send(Uint8List bytes) async {
    if (failure case final error?) throw error;
    lastBytes = Uint8List.fromList(bytes);
  }
}
