import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class BtDeviceInfo {
  final String name;
  final String address;
  final bool bonded;

  const BtDeviceInfo({
    required this.name,
    required this.address,
    required this.bonded,
  });
}

/// Safe Dart bridge to native Android capabilities in MainActivity.kt:
/// - Wi-Fi process binding & MulticastLock (fixes Android offline Hotspot routing & UDP)
/// - Native Android Bluetooth Classic RFCOMM multi-client server & client
/// - Offline installed APK sharing via Bluetooth / Quick Share / Nearby Share
class NativeBridge {
  static const MethodChannel _method = MethodChannel('delta_local_force/native');
  static const EventChannel _btEventsChannel = EventChannel('delta_local_force/bt_events');

  static Stream<Map<String, dynamic>>? _btEventsStream;

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static Stream<Map<String, dynamic>> get btEvents {
    if (!isAndroid) return const Stream.empty();
    _btEventsStream ??= _btEventsChannel
        .receiveBroadcastStream()
        .map((e) => Map<String, dynamic>.from(e as Map))
        .handleError((_) {});
    return _btEventsStream!;
  }

  static Future<T?> _invoke<T>(String method, [dynamic args]) async {
    if (!isAndroid) return null;
    try {
      return await _method.invokeMethod<T>(method, args);
    } catch (_) {
      return null;
    }
  }

  static Future<({String? wifiIp, String? gatewayIp, bool boundToWifi, bool multicastLocked})>
      prepareLocalNetwork({bool bindWifi = false}) async {
    final res = await _invoke<Map>('prepareLocalNetwork', {'bindWifi': bindWifi});
    if (res == null) {
      return (wifiIp: null, gatewayIp: null, boundToWifi: false, multicastLocked: false);
    }
    return (
      wifiIp: res['wifiIp'] as String?,
      gatewayIp: res['gatewayIp'] as String?,
      boundToWifi: res['boundToWifi'] as bool? ?? false,
      multicastLocked: res['multicastLocked'] as bool? ?? false,
    );
  }

  static Future<void> releaseLocalNetwork() async {
    await _invoke<bool>('releaseLocalNetwork');
  }

  static Future<({String? wifiIp, String? gatewayIp})> getWifiNetworkInfo() async {
    final res = await _invoke<Map>('getWifiNetworkInfo');
    if (res == null) return (wifiIp: null, gatewayIp: null);
    return (
      wifiIp: res['wifiIp'] as String?,
      gatewayIp: res['gatewayIp'] as String?,
    );
  }

  static Future<String?> getInstalledApkPath() async {
    return _invoke<String>('getInstalledApkPath');
  }

  static Future<bool> shareAppApk() async {
    return (await _invoke<bool>('shareAppApk')) ?? false;
  }

  // Bluetooth Classic RFCOMM APIs (Android)
  static Future<bool> requestBluetoothPermissions() async {
    return (await _invoke<bool>('requestBluetoothPermissions')) ?? false;
  }

  static Future<bool> hasBluetoothPermissions() async {
    return (await _invoke<bool>('hasBluetoothPermissions')) ?? false;
  }

  static Future<bool> btIsEnabled() async {
    return (await _invoke<bool>('btIsEnabled')) ?? false;
  }

  static Future<void> btMakeDiscoverable() async {
    await _invoke<bool>('btMakeDiscoverable');
  }

  static Future<bool> btStartServer() async {
    return (await _invoke<bool>('btStartServer')) ?? false;
  }

  static Future<void> btStopServer() async {
    await _invoke<bool>('btStopServer');
  }

  static Future<void> btSendToClient(String connId, String data) async {
    await _invoke<bool>('btSendToClient', {'connId': connId, 'data': data});
  }

  static Future<void> btDisconnectClient(String connId) async {
    await _invoke<bool>('btDisconnectClient', {'connId': connId});
  }

  static Future<List<BtDeviceInfo>> btGetPairedDevices() async {
    final list = await _invoke<List>('btGetPairedDevices');
    if (list == null) return const [];
    return list.map((raw) {
      final m = Map<String, dynamic>.from(raw as Map);
      return BtDeviceInfo(
        name: m['name'] as String? ?? 'Unknown',
        address: m['address'] as String? ?? '',
        bonded: m['bonded'] as bool? ?? true,
      );
    }).where((d) => d.address.isNotEmpty).toList();
  }

  static Future<bool> btStartDiscovery() async {
    return (await _invoke<bool>('btStartDiscovery')) ?? false;
  }

  static Future<void> btStopDiscovery() async {
    await _invoke<bool>('btStopDiscovery');
  }

  static Future<bool> btConnect(String address) async {
    return (await _invoke<bool>('btConnect', {'address': address})) ?? false;
  }

  static Future<void> btClientSend(String data) async {
    await _invoke<bool>('btClientSend', {'data': data});
  }

  static Future<void> btClientDisconnect() async {
    await _invoke<bool>('btClientDisconnect');
  }
}
