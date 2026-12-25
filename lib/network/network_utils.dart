import 'dart:io';
import 'dart:math';

/// Local LAN utilities: finds best Wi-Fi/Hotspot IPv4 address and generates room codes.
class NetworkUtils {
  static final _rng = Random();

  /// Generates a short human-friendly 4-digit room code (e.g., 4821).
  static String generateRoomCode() {
    return (1000 + _rng.nextInt(9000)).toString();
  }

  /// Picks the most likely local Wi-Fi or Mobile Hotspot IPv4 address.
  static Future<String> getLocalIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      String? fallback;
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (addr.isLoopback || ip.startsWith('169.254.')) continue;

          // Prefer Wi-Fi / hotspot interfaces (wlan, ap, en0, swlan, bridge).
          final isLikelyWifiOrHotspot = name.contains('wlan') ||
              name.contains('en0') ||
              name.contains('ap') ||
              name.contains('bridge') ||
              name.contains('wifi');

          if (isLikelyWifiOrHotspot && _isPrivateIpv4(ip)) {
            return ip;
          }
          if (_isPrivateIpv4(ip)) {
            fallback ??= ip;
          }
        }
      }
      if (fallback != null) return fallback;
    } catch (_) {
      // Fall back to loopback if network interface inspection fails.
    }
    return '127.0.0.1';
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
