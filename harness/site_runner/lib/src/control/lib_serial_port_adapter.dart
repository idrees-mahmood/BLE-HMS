// HARDWARE VERIFICATION: This adapter is UNVERIFIED against real hardware.
// It compiles and `flutter analyze` is clean, but functional verification
// requires a flashed ESP32 connected over USB-UART (e.g. /dev/cu.usbserial*).
// This codebase pins libserialport ^0.3.0. Unlike the ^0.4.0 API,
// `SerialPort.write` requires `Uint8List` rather than `List<int>`, so
// `_toBytes` returns `Uint8List`.

import 'dart:typed_data';

import 'package:libserialport/libserialport.dart';

import 'uart_dispatcher.dart';

/// Real `UartPort` implementation backed by `package:libserialport`.
///
/// Opens the given device path (e.g. `/dev/cu.usbserial-0001`) read/write at
/// the requested baud rate and exposes the synchronous libserialport write
/// behind the async `UartPort` contract. Dispose with [close].
class LibSerialPortAdapter implements UartPort {
  final SerialPort _port;

  LibSerialPortAdapter(String devicePath, {int baudRate = 115200})
      : _port = SerialPort(devicePath) {
    final config = SerialPortConfig()..baudRate = baudRate;
    _port.openReadWrite();
    _port.config = config;
  }

  @override
  Future<void> write(String line) async {
    _port.write(_toBytes(line));
  }

  @override
  Future<void> close() async {
    _port.close();
    _port.dispose();
  }

  static Uint8List _toBytes(String s) => Uint8List.fromList(s.codeUnits);
}
