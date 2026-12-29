import 'dart:convert';

/// JSON message protocol exchanged over local WebSocket between Host and Clients.
class NetMsg {
  static const int defaultWsPort = 45454;
  static const int udpDiscoveryPort = 45455;
  static const int tickRateHz = 30;
  static const double tickDt = 1.0 / tickRateHz;

  // Client -> Host
  static const String join = 'join';
  static const String setReady = 'ready';
  static const String input = 'input';
  static const String ping = 'ping';
  static const String updateProfile = 'profile';

  // Host -> Client
  static const String welcome = 'welcome';
  static const String error = 'error';
  static const String lobby = 'lobby';
  static const String state = 'state';
  static const String pong = 'pong';
  static const String roomClosed = 'room_closed';

  static String encode(String type, Map<String, dynamic> data) {
    return jsonEncode({'type': type, 'd': data});
  }

  static (String, Map<String, dynamic>)? tryDecode(dynamic raw) {
    if (raw is! String) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final type = decoded['type'];
      final data = decoded['d'];
      if (type is! String || data is! Map) return null;
      return (type, Map<String, dynamic>.from(data));
    } catch (_) {
      return null;
    }
  }
}
