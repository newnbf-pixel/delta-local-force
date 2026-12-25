import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/game_models.dart';
import 'protocol.dart';

/// Host-side UDP broadcast beacon so clients on the same Wi-Fi/Hotspot auto-discover rooms.
class UdpRoomBroadcaster {
  RawDatagramSocket? _socket;
  Timer? _timer;
  bool _active = false;

  bool get isActive => _active;

  Future<void> start({
    required Map<String, dynamic> Function() payloadBuilder,
    int port = NetMsg.udpDiscoveryPort,
  }) async {
    await stop();
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _socket = socket;
      _active = true;

      void sendBeacon() {
        final s = _socket;
        if (s == null) return;
        try {
          final jsonStr = jsonEncode({
            'magic': 'DLF_BEACON_V1',
            ...payloadBuilder(),
          });
          final data = utf8.encode(jsonStr);
          // Send to global broadcast and common mobile hotspot subnet broadcasts.
          s.send(data, InternetAddress('255.255.255.255'), port);
        } catch (_) {
          // Ignore transient send errors when Wi-Fi state changes.
        }
      }

      sendBeacon();
      _timer = Timer.periodic(const Duration(milliseconds: 1200), (_) => sendBeacon());
    } catch (_) {
      _active = false;
    }
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
    _active = false;
  }
}

/// Client-side UDP broadcast listener that discovers nearby rooms on LAN/Hotspot.
class UdpRoomScanner {
  RawDatagramSocket? _socket;
  Timer? _pruneTimer;
  final Map<String, DiscoveredRoom> _rooms = {};
  final StreamController<List<DiscoveredRoom>> _controller =
      StreamController<List<DiscoveredRoom>>.broadcast();

  Stream<List<DiscoveredRoom>> get roomsStream => _controller.stream;
  List<DiscoveredRoom> get rooms => _rooms.values.toList();

  Future<void> start({int port = NetMsg.udpDiscoveryPort}) async {
    await stop();
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _socket = socket;

      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        _handlePacket(datagram);
      });

      _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pruneStale());
    } catch (_) {
      // Port may already be bound on the same device or blocked by OS; QR/IP join still works.
    }
  }

  void _handlePacket(Datagram datagram) {
    try {
      final raw = utf8.decode(datagram.data);
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return;
      if (map['magic'] != 'DLF_BEACON_V1') return;

      final hostIp = (map['ip'] as String?)?.isNotEmpty == true
          ? map['ip'] as String
          : datagram.address.address;
      final port = (map['port'] as num?)?.toInt() ?? NetMsg.defaultWsPort;
      final roomCode = map['code'] as String? ?? '';
      final roomName = map['name'] as String? ?? 'Delta Room';
      final mapId = map['mapId'] as String? ?? 'desert_outpost';
      final playerCount = (map['players'] as num?)?.toInt() ?? 1;
      final maxPlayers = (map['maxPlayers'] as num?)?.toInt() ?? 8;
      final phase = GamePhase.fromName(map['phase'] as String?);

      final room = DiscoveredRoom(
        hostIp: hostIp,
        port: port,
        roomCode: roomCode,
        roomName: roomName,
        mapId: mapId,
        playerCount: playerCount,
        maxPlayers: maxPlayers,
        phase: phase,
        source: 'udp',
        lastSeen: DateTime.now(),
      );
      _rooms[room.key] = room;
      if (!_controller.isClosed) {
        _controller.add(_rooms.values.toList());
      }
    } catch (_) {
      // Ignore malformed UDP packets.
    }
  }

  void _pruneStale() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 5));
    final before = _rooms.length;
    _rooms.removeWhere((_, room) => room.lastSeen.isBefore(cutoff));
    if (_rooms.length != before && !_controller.isClosed) {
      _controller.add(_rooms.values.toList());
    }
  }

  Future<void> stop() async {
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _socket?.close();
    _socket = null;
    _rooms.clear();
  }

  void dispose() {
    stop();
    _controller.close();
  }
}
