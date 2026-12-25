import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/game_models.dart';
import 'protocol.dart';

/// Companion BLE discovery & lightweight lobby metadata service using flutter_blue_plus.
///
/// Architectural note (Android <-> iOS BLE limitations):
/// - `flutter_blue_plus` acts as a BLE Central (scanner/client), not a GATT Peripheral server.
/// - Cross-platform BLE GATT peripheral advertising has strict OS constraints (iOS restricts
///   custom advertisement payloads & background GATT, and BLE MTU/latency is unsuitable for
///   20 Hz real-time top-down shooter sync).
/// - Therefore, BLE is provided as a companion option to discover nearby rooms advertising
///   the Delta Local Force GATT service UUID (and read room invite metadata / exchange light
///   lobby info), while the match itself always runs over local Wi-Fi / Mobile Hotspot WebSocket.
class BleDiscoveryService {
  static final Guid serviceUuid = Guid('d1f00001-7e4a-4b8e-9c2a-5f8d0e1a2b3c');
  static final Guid roomInfoCharUuid = Guid('d1f00002-7e4a-4b8e-9c2a-5f8d0e1a2b3c');

  final Map<String, DiscoveredRoom> _discovered = {};
  final StreamController<List<DiscoveredRoom>> _roomsController =
      StreamController<List<DiscoveredRoom>>.broadcast();
  StreamSubscription<List<ScanResult>>? _scanSub;
  bool _isScanning = false;

  bool get isScanning => _isScanning;
  Stream<List<DiscoveredRoom>> get roomsStream => _roomsController.stream;
  List<DiscoveredRoom> get rooms => _discovered.values.toList();

  Future<bool> isBluetoothAvailable() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      return false;
    }
    try {
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) return false;
      final state = await FlutterBluePlus.adapterState.first.timeout(
        const Duration(seconds: 2),
        onTimeout: () => BluetoothAdapterState.unknown,
      );
      return state == BluetoothAdapterState.on;
    } catch (_) {
      return false;
    }
  }

  /// Scans for nearby BLE peripherals advertising Delta Local Force room metadata.
  Future<bool> startScan({Duration timeout = const Duration(seconds: 8)}) async {
    final available = await isBluetoothAvailable();
    if (!available) return false;

    await stopScan();
    _discovered.clear();
    _isScanning = true;

    try {
      _scanSub = FlutterBluePlus.onScanResults.listen((results) {
        for (final r in results) {
          final parsed = _tryParseAdvertisement(r);
          if (parsed != null) {
            _discovered[parsed.key] = parsed;
            if (!_roomsController.isClosed) {
              _roomsController.add(_discovered.values.toList());
            }
          }
        }
      });

      await FlutterBluePlus.startScan(
        withServices: [serviceUuid],
        timeout: timeout,
      );
      return true;
    } catch (_) {
      _isScanning = false;
      return false;
    }
  }

  /// Reads lightweight room invite JSON from a connected BLE peripheral characteristic.
  Future<RoomInvitePayload?> readInviteFromDevice(BluetoothDevice device) async {
    try {
      await device.connect(license: License.nonprofit, timeout: const Duration(seconds: 5));
      final services = await device.discoverServices();
      for (final svc in services) {
        if (svc.uuid == serviceUuid) {
          for (final ch in svc.characteristics) {
            if (ch.uuid == roomInfoCharUuid) {
              final bytes = await ch.read();
              final text = utf8.decode(bytes);
              final invite = RoomInvitePayload.tryParseQr(text);
              await device.disconnect();
              return invite;
            }
          }
        }
      }
      await device.disconnect();
    } catch (_) {
      try {
        await device.disconnect();
      } catch (_) {}
    }
    return null;
  }

  DiscoveredRoom? _tryParseAdvertisement(ScanResult result) {
    // Parse compact invite string from service data or device local name if prefixed with "DLF|".
    final advName = result.advertisementData.advName;
    if (advName.startsWith('DLF|')) {
      final parts = advName.split('|');
      if (parts.length >= 4) {
        return DiscoveredRoom(
          hostIp: parts[2],
          port: int.tryParse(parts[3]) ?? NetMsg.defaultWsPort,
          roomCode: parts[1],
          roomName: parts.length >= 5 ? parts[4] : 'BLE Room',
          mapId: 'desert_outpost',
          playerCount: 1,
          maxPlayers: 8,
          phase: GamePhase.lobby,
          source: 'ble',
          lastSeen: DateTime.now(),
        );
      }
    }

    final svcData = result.advertisementData.serviceData[serviceUuid];
    if (svcData != null && svcData.isNotEmpty) {
      try {
        final raw = utf8.decode(svcData);
        final invite = RoomInvitePayload.tryParseQr(raw);
        if (invite != null) {
          return DiscoveredRoom(
            hostIp: invite.hostIp,
            port: invite.port,
            roomCode: invite.roomCode,
            roomName: invite.roomName,
            mapId: 'desert_outpost',
            playerCount: 1,
            maxPlayers: 8,
            phase: GamePhase.lobby,
            source: 'ble',
            lastSeen: DateTime.now(),
          );
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> stopScan() async {
    _isScanning = false;
    await _scanSub?.cancel();
    _scanSub = null;
    try {
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        await FlutterBluePlus.stopScan();
      }
    } catch (_) {}
  }

  void dispose() {
    stopScan();
    _roomsController.close();
  }
}
