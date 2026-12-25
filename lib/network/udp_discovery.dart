import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/game_models.dart';
import 'native_bridge.dart';
import 'network_utils.dart';
import 'protocol.dart';

/// Host-side UDP broadcaster + active discovery responder.
/// Sends periodic beacons to 255.255.255.255 AND every directed subnet broadcast (x.y.z.255),
/// AND replies immediately via unicast when a client sends a DLF_DISCOVER_V1 probe!
class UdpRoomBroadcaster {
  RawDatagramSocket? _sendSocket;
  RawDatagramSocket? _listenSocket;
  Timer? _timer;
  bool _active = false;

  bool get isActive => _active;

  Future<void> start({
    required Map<String, dynamic> Function() payloadBuilder,
    int port = NetMsg.udpDiscoveryPort,
  }) async {
    await stop();
    await NativeBridge.prepareLocalNetwork(bindWifi: false);

    String buildBeaconJson() => jsonEncode({
          'magic': 'DLF_BEACON_V1',
          ...payloadBuilder(),
        });

    try {
      final sendSock = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      sendSock.broadcastEnabled = true;
      _sendSocket = sendSock;
      _active = true;

      Future<void> sendBeacon() async {
        final s = _sendSocket;
        if (s == null) return;
        try {
          final data = utf8.encode(buildBeaconJson());
          final targets = await NetworkUtils.getBroadcastAddresses();
          for (final target in targets) {
            try {
              s.send(data, InternetAddress(target), port);
            } catch (_) {}
          }
        } catch (_) {}
      }

      await sendBeacon();
      _timer = Timer.periodic(const Duration(milliseconds: 1100), (_) {
        sendBeacon();
      });
    } catch (_) {
      _active = false;
    }

    // Also listen on UDP discovery port for active client probes (DLF_DISCOVER_V1)
    // and reply directly via unicast to the probing client.
    try {
      final listenSock = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      listenSock.broadcastEnabled = true;
      _listenSocket = listenSock;

      listenSock.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = listenSock.receive();
        if (dg == null) return;
        try {
          final txt = utf8.decode(dg.data);
          if (txt.contains('DLF_DISCOVER_V1')) {
            final reply = utf8.encode(buildBeaconJson());
            listenSock.send(reply, dg.address, dg.port);
            listenSock.send(reply, dg.address, port);
          }
        } catch (_) {}
      });
    } catch (_) {}
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _sendSocket?.close();
    _sendSocket = null;
    _listenSocket?.close();
    _listenSocket = null;
    _active = false;
  }
}

/// Client-side multi-layer LAN/Hotspot room scanner:
/// 1) Acquires Android MulticastLock & binds process to Wi-Fi (fixes offline Hotspot + 4G bug!)
/// 2) Listens for UDP broadcast beacons & actively sends DLF_DISCOVER_V1 probes
/// 3) Directly probes HTTP /info on Hotspot gateways (x.y.z.1, 192.168.43.1, 172.20.10.1)
///    and fast-sweeps the local /24 subnet so rooms are ALWAYS found even if UDP is blocked!
class UdpRoomScanner {
  RawDatagramSocket? _listenSocket;
  RawDatagramSocket? _probeSocket;
  Timer? _pruneTimer;
  Timer? _probeTimer;
  bool _running = false;
  bool _tcpScanInProgress = false;

  final Map<String, DiscoveredRoom> _rooms = {};
  final StreamController<List<DiscoveredRoom>> _controller =
      StreamController<List<DiscoveredRoom>>.broadcast();

  Stream<List<DiscoveredRoom>> get roomsStream => _controller.stream;
  List<DiscoveredRoom> get rooms => _rooms.values.toList();

  Future<void> start({int port = NetMsg.udpDiscoveryPort}) async {
    await stop();
    _running = true;

    // Crucial Android fix: bind to Wi-Fi network + hold MulticastLock
    await NativeBridge.prepareLocalNetwork(bindWifi: true);

    // 1. Passive UDP listener on 45455
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _listenSocket = socket;

      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        _handleUdpPacket(datagram);
      });
    } catch (_) {}

    // 2. Active UDP probe socket (receives direct unicast replies even if port 45455 is busy)
    try {
      final probeSock = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      probeSock.broadcastEnabled = true;
      _probeSocket = probeSock;

      probeSock.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = probeSock.receive();
        if (dg == null) return;
        _handleUdpPacket(dg);
      });
    } catch (_) {}

    // Send immediate UDP probes + gateway HTTP /info probes + background subnet sweep
    _sendActiveUdpProbes(port);
    _scanGatewaysAndSubnet();

    _probeTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_running) return;
      _sendActiveUdpProbes(port);
      _probeGatewaysOnly();
    });

    _pruneTimer = Timer.periodic(const Duration(seconds: 3), (_) => _pruneStale());
  }

  /// Triggers an immediate manual full rescan (gateways + UDP + /24 subnet sweep).
  Future<void> rescanNow() async {
    if (!_running) return;
    await NativeBridge.prepareLocalNetwork(bindWifi: true);
    _sendActiveUdpProbes(NetMsg.udpDiscoveryPort);
    await _scanGatewaysAndSubnet();
  }

  Future<void> _sendActiveUdpProbes(int port) async {
    final sock = _probeSocket ?? _listenSocket;
    if (sock == null) return;
    final probeBytes = utf8.encode('{"magic":"DLF_DISCOVER_V1"}');
    try {
      final broadcasts = await NetworkUtils.getBroadcastAddresses();
      final gateways = await NetworkUtils.getGatewayCandidates();
      for (final target in {...broadcasts, ...gateways}) {
        try {
          sock.send(probeBytes, InternetAddress(target), port);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _probeGatewaysOnly() async {
    final gateways = await NetworkUtils.getGatewayCandidates();
    await Future.wait(gateways.map((ip) => _probeHttpInfo(ip, NetMsg.defaultWsPort)));
  }

  Future<void> _scanGatewaysAndSubnet() async {
    if (_tcpScanInProgress || !_running) return;
    _tcpScanInProgress = true;
    try {
      // Phase 1: Instant check of all gateway IPs (finds Hotspot host in <200ms!)
      await _probeGatewaysOnly();

      // Phase 2: Fast parallel /24 sweep on client's active Wi-Fi subnet
      final myIps = await NetworkUtils.getCandidateLocalIpv4s();
      final prefixes = <String>{};
      for (final ip in myIps) {
        if (ip == '127.0.0.1') continue;
        final parts = ip.split('.');
        if (parts.length == 4) {
          prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
        }
      }

      for (final prefix in prefixes) {
        if (!_running) break;
        final targets = <String>[];
        for (var i = 1; i <= 254; i++) {
          final candidate = '$prefix.$i';
          if (!myIps.contains(candidate)) {
            targets.add(candidate);
          }
        }
        // Scan in batches of 36 sockets with 320ms timeout (~2.2s for entire /24)
        const batchSize = 36;
        for (var start = 0; start < targets.length; start += batchSize) {
          if (!_running) break;
          final end = (start + batchSize).clamp(0, targets.length);
          final batch = targets.sublist(start, end);
          await Future.wait(batch.map((ip) => _probeTcpThenHttp(ip, NetMsg.defaultWsPort)));
        }
      }
    } finally {
      _tcpScanInProgress = false;
    }
  }

  Future<void> _probeTcpThenHttp(String ip, int port) async {
    Socket? sock;
    try {
      sock = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 320));
      sock.destroy();
      await _probeHttpInfo(ip, port);
    } catch (_) {
      sock?.destroy();
    }
  }

  Future<void> _probeHttpInfo(String ip, int port) async {
    if (!_running) return;
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 550);
    try {
      final req = await client
          .getUrl(Uri.parse('http://$ip:$port/info'))
          .timeout(const Duration(milliseconds: 650));
      final resp = await req.close().timeout(const Duration(milliseconds: 650));
      if (resp.statusCode != 200) return;
      final body = await resp.transform(utf8.decoder).join().timeout(
            const Duration(milliseconds: 650),
          );
      final map = jsonDecode(body);
      if (map is! Map<String, dynamic>) return;
      if (map['game'] != 'Delta Local Force') return;

      _recordRoomFromMap(map, fallbackIp: ip, source: 'lan');
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  void _handleUdpPacket(Datagram datagram) {
    try {
      final raw = utf8.decode(datagram.data);
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return;
      if (map['magic'] != 'DLF_BEACON_V1') return;
      _recordRoomFromMap(map, fallbackIp: datagram.address.address, source: 'udp');
    } catch (_) {}
  }

  void _recordRoomFromMap(
    Map<String, dynamic> map, {
    required String fallbackIp,
    required String source,
  }) {
    final reportedIps = (map['ips'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    // Always put the exact IP that answered us FIRST so connecting to it is guaranteed!
    final allIps = <String>{
      fallbackIp,
      if (map['ip'] is String && (map['ip'] as String).isNotEmpty) map['ip'] as String,
      ...reportedIps,
    }.toList();

    final port = (map['port'] as num?)?.toInt() ?? NetMsg.defaultWsPort;
    final roomCode = map['code'] as String? ?? '';
    final roomName = map['name'] as String? ?? 'Delta Room';
    final mapId = map['mapId'] as String? ?? 'desert_outpost';
    final playerCount = (map['players'] as num?)?.toInt() ?? 1;
    final maxPlayers = (map['maxPlayers'] as num?)?.toInt() ?? 8;
    final phase = GamePhase.fromName(map['phase'] as String?);

    final room = DiscoveredRoom(
      hostIp: fallbackIp,
      allIps: allIps,
      port: port,
      roomCode: roomCode,
      roomName: roomName,
      mapId: mapId,
      playerCount: playerCount,
      maxPlayers: maxPlayers,
      phase: phase,
      source: source,
      lastSeen: DateTime.now(),
    );
    _rooms[room.key] = room;
    if (!_controller.isClosed) {
      _controller.add(_rooms.values.toList());
    }
  }

  void _pruneStale() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 9));
    final before = _rooms.length;
    _rooms.removeWhere((_, room) => room.lastSeen.isBefore(cutoff));
    if (_rooms.length != before && !_controller.isClosed) {
      _controller.add(_rooms.values.toList());
    }
  }

  Future<void> stop() async {
    _running = false;
    _probeTimer?.cancel();
    _probeTimer = null;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _listenSocket?.close();
    _listenSocket = null;
    _probeSocket?.close();
    _probeSocket = null;
    _rooms.clear();
  }

  void dispose() {
    stop();
    _controller.close();
  }
}
