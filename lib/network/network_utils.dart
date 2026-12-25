import 'dart:io';
import 'dart:math';

import 'native_bridge.dart';

/// Local LAN utilities tuned for real Android & iOS Wi-Fi and Mobile Hotspot environments.
class NetworkUtils {
  static final _rng = Random();

  /// Generates a short human-friendly 4-digit room code (e.g., 4821).
  static String generateRoomCode() {
    return (1000 + _rng.nextInt(9000)).toString();
  }

  /// Returns ALL valid local LAN/Hotspot IPv4 addresses sorted by priority:
  /// 1) Mobile Hotspot / AP interfaces (ap, swlan, softap, wlan1, bridge, .1 gateways)
  /// 2) Wi-Fi interfaces (wlan0, en0, wifi)
  /// 3) Other private LAN interfaces (explicitly excluding cellular rmnet/ccmni/pdp & VPN tun)
  static Future<List<String>> getCandidateLocalIpv4s() async {
    final scored = <(int, String)>[];
    final seen = <String>{};

    // Include Android ConnectivityManager Wi-Fi IP if available.
    final nativeInfo = await NativeBridge.getWifiNetworkInfo();
    if (nativeInfo.wifiIp != null && nativeInfo.wifiIp!.isNotEmpty) {
      if (seen.add(nativeInfo.wifiIp!)) {
        scored.add((15, nativeInfo.wifiIp!));
      }
    }

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (_isExcludedInterface(name)) continue;

        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip.startsWith('169.254.')) continue;
          if (!_isPrivateIpv4(ip)) continue;
          if (!seen.add(ip)) continue;

          int score = 50;
          final isHotspotIface = name.contains('ap') ||
              name.contains('swlan') ||
              name.contains('softap') ||
              name.contains('tether') ||
              name.contains('bridge') ||
              name == 'wlan1' ||
              name == 'wlan2';
          final isHotspotGatewayIp = ip == '192.168.43.1' ||
              ip == '172.20.10.1' ||
              ip == '192.168.137.1' ||
              ip.endsWith('.1');
          final isWifiIface = name.contains('wlan') ||
              name.contains('en0') ||
              name.contains('wifi');

          if (isHotspotIface || isHotspotGatewayIp) {
            score = 1; // Highest priority: Host running Mobile Hotspot!
          } else if (isWifiIface) {
            score = 10; // Wi-Fi router LAN
          } else if (ip.startsWith('192.168.')) {
            score = 20;
          }

          scored.add((score, ip));
        }
      }
    } catch (_) {}

    scored.sort((a, b) => a.$1.compareTo(b.$1));
    final result = scored.map((e) => e.$2).toList();
    if (result.isEmpty) return ['127.0.0.1'];
    return result;
  }

  /// Picks the single best local IPv4 address.
  static Future<String> getLocalIpv4() async {
    final list = await getCandidateLocalIpv4s();
    return list.first;
  }

  /// Returns directed subnet broadcast addresses (e.g. 192.168.43.255) + 255.255.255.255.
  static Future<List<String>> getBroadcastAddresses() async {
    final ips = await getCandidateLocalIpv4s();
    final set = <String>{'255.255.255.255'};
    for (final ip in ips) {
      if (ip == '127.0.0.1') continue;
      final parts = ip.split('.');
      if (parts.length == 4) {
        set.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
    return set.toList();
  }

  /// Returns likely Hotspot Host / Gateway IPs to probe directly (works even if UDP is blocked!).
  static Future<List<String>> getGatewayCandidates() async {
    final set = <String>{};
    final nativeInfo = await NativeBridge.getWifiNetworkInfo();
    if (nativeInfo.gatewayIp != null && nativeInfo.gatewayIp!.isNotEmpty) {
      set.add(nativeInfo.gatewayIp!);
    }

    final ips = await getCandidateLocalIpv4s();
    for (final ip in ips) {
      if (ip == '127.0.0.1') continue;
      final parts = ip.split('.');
      if (parts.length == 4) {
        set.add('${parts[0]}.${parts[1]}.${parts[2]}.1');
      }
    }

    // Classic Android, iOS, and Windows Hotspot gateway IPs.
    set.add('192.168.43.1');
    set.add('172.20.10.1');
    set.add('192.168.137.1');
    return set.toList();
  }

  static bool _isExcludedInterface(String name) {
    return name.contains('rmnet') ||
        name.contains('ccmni') ||
        name.contains('pdp') ||
        name.contains('tun') ||
        name.contains('tap') ||
        name.contains('ppp') ||
        name.contains('dummy') ||
        name.contains('clat') ||
        name.contains('docker') ||
        name.startsWith('lo');
  }

  static bool _isPrivateIpv4(String ip) {
    return ip.startsWith('192.168.') ||
        ip.startsWith('10.') ||
        ip.startsWith('172.16.') ||
        ip.startsWith('172.17.') ||
        ip.startsWith('172.18.') ||
        ip.startsWith('172.19.') ||
        ip.startsWith('172.2') ||
        ip.startsWith('172.30.') ||
        ip.startsWith('172.31.');
  }

  /// Parses direct host input like "192.168.43.1" or "192.168.43.1:45454".
  static (String, int)? tryParseHostPort(String input, {int defaultPort = 45454}) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(':');
    final host = parts[0].trim();
    final ipRegex = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
    if (!ipRegex.hasMatch(host)) return null;
    final port = parts.length > 1 ? int.tryParse(parts[1].trim()) : defaultPort;
    if (port == null || port <= 0 || port > 65535) return null;
    return (host, port);
  }
}
