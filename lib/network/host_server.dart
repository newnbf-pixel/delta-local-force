import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/game_models.dart';
import '../models/map_data.dart';
import 'game_simulation.dart';
import 'native_bridge.dart';
import 'network_utils.dart';
import 'protocol.dart';
import 'udp_discovery.dart';

abstract class _RemoteTransport {
  String get transportLabel; // 'wifi' or 'bt'
  void send(String text);
  Future<void> close();
}

class _WsTransport implements _RemoteTransport {
  final WebSocket socket;
  _WsTransport(this.socket);

  @override
  String get transportLabel => 'wifi';

  @override
  void send(String text) {
    try {
      if (socket.readyState == WebSocket.open) {
        socket.add(text);
      }
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    try {
      await socket.close();
    } catch (_) {}
  }
}

class _BtTransport implements _RemoteTransport {
  final String connId;
  _BtTransport(this.connId);

  @override
  String get transportLabel => 'bt';

  @override
  void send(String text) {
    NativeBridge.btSendToClient(connId, text);
  }

  @override
  Future<void> close() async {
    await NativeBridge.btDisconnectClient(connId);
  }
}

class _ClientConn {
  final String playerId;
  final _RemoteTransport transport;

  _ClientConn({required this.playerId, required this.transport});
}

/// Authoritative local game server supporting BOTH:
/// 1) Wi-Fi / Mobile Hotspot WebSocket (Android + iOS) + UDP/HTTP discovery + Offline APK download page
/// 2) Native Android Bluetooth Classic RFCOMM (Android-to-Android with ZERO Wi-Fi or Hotspot!)
class HostGameServer {
  final RoomConfig config;
  final String hostPlayerName;
  final String hostOutfitId;
  final String hostHeadwearId;

  HttpServer? _httpServer;
  final UdpRoomBroadcaster _udpBroadcaster = UdpRoomBroadcaster();
  final Map<String, _ClientConn> _clients = {};
  final Map<String, String> _btConnToPlayerId = {};
  final List<LobbyPlayer> _players = [];

  StreamSubscription<Map<String, dynamic>>? _btSub;
  bool _btServerActive = false;
  String? _apkFilePath;

  GameSimulationEngine? _sim;
  Timer? _tickTimer;
  WorldSnapshot? _latestSnapshot;

  List<String> _hostIps = ['127.0.0.1'];
  int _port = NetMsg.defaultWsPort;
  int _nextPlayerNum = 2;
  GamePhase _phase = GamePhase.lobby;

  final void Function(List<LobbyPlayer> players, GamePhase phase)? onLobbyUpdated;
  final void Function(WorldSnapshot snapshot)? onSnapshot;

  HostGameServer({
    required this.config,
    required this.hostPlayerName,
    this.hostOutfitId = 'desert_multicam',
    this.hostHeadwearId = 'red_shemagh',
    this.onLobbyUpdated,
    this.onSnapshot,
  });

  String get hostPlayerId => 'p1';
  String get hostIp => _hostIps.isNotEmpty ? _hostIps.first : '127.0.0.1';
  List<String> get hostIps => List.unmodifiable(_hostIps);
  int get port => _port;
  GamePhase get phase => _phase;
  List<LobbyPlayer> get players => List.unmodifiable(_players);
  WorldSnapshot? get latestSnapshot => _latestSnapshot;
  bool get isUdpBroadcasting => _udpBroadcaster.isActive;
  bool get isBluetoothServerActive => _btServerActive;
  bool get canServeApk => _apkFilePath != null && _apkFilePath!.isNotEmpty;
  String get apkDownloadUrl => 'http://$hostIp:$_port/';

  RoomInvitePayload get invitePayload => RoomInvitePayload(
        hostIp: hostIp,
        allIps: _hostIps,
        port: _port,
        roomCode: config.roomCode,
        roomName: config.roomName,
      );

  Future<void> start({int preferredPort = NetMsg.defaultWsPort}) async {
    await NativeBridge.prepareLocalNetwork(bindWifi: false);
    _hostIps = await NetworkUtils.getCandidateLocalIpv4s();
    _apkFilePath = await NativeBridge.getInstalledApkPath();

    // Bind on ANY IPv4 interface so Wi-Fi, Hotspot (ap0/swlan0), and USB tether all accept connections!
    try {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } catch (_) {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _port = _httpServer!.port;

    _players
      ..clear()
      ..add(LobbyPlayer(
        id: hostPlayerId,
        name: hostPlayerName,
        isHost: true,
        ready: true,
        connected: true,
        colorIndex: 0,
        transport: 'host',
        outfitId: hostOutfitId,
        headwearId: hostHeadwearId,
      ));

    _httpServer!.listen(_handleHttpRequest);

    // Start UDP broadcast + active discovery responder
    await _udpBroadcaster.start(
      payloadBuilder: () => {
        'ip': hostIp,
        'ips': _hostIps,
        'port': _port,
        'code': config.roomCode,
        'name': config.roomName,
        'mapId': config.mapId,
        'players': _players.where((p) => p.connected).length,
        'maxPlayers': config.maxPlayers,
        'phase': _phase.name,
      },
    );

    // Start Native Android Bluetooth Classic RFCOMM Server in parallel (no-op on iOS/tests)
    await _startBluetoothServer();

    _notifyLobby();
  }

  static const _botNamesAr = [
    'صقر AI',
    'عقاب AI',
    'نمر AI',
    'شبح AI',
    'رعد AI',
    'فهد AI',
    'برق AI',
  ];
  static const _botNamesEn = [
    'Falcon AI',
    'Eagle AI',
    'Tiger AI',
    'Ghost AI',
    'Thunder AI',
    'Viper AI',
    'Hawk AI',
  ];
  static const _botOutfits = [
    'olive_ranger',
    'sand_tan',
    'black_ops',
    'urban_grey',
    'desert_multicam',
  ];
  static const _botHeadwear = [
    'fast_helmet',
    'tactical_cap',
    'boonie_hat',
    'white_shemagh',
    'red_headband',
  ];

  /// Starts an offline Solo vs Computer match immediately (no sockets/network needed).
  Future<void> startSoloWithBots({required int botCount, bool isArabic = true}) async {
    _players
      ..clear()
      ..add(LobbyPlayer(
        id: hostPlayerId,
        name: hostPlayerName,
        isHost: true,
        ready: true,
        connected: true,
        colorIndex: 0,
        transport: 'host',
        outfitId: hostOutfitId,
        headwearId: hostHeadwearId,
      ));

    for (var i = 0; i < botCount.clamp(1, 7); i++) {
      addBot(isArabic: isArabic);
    }
    startMatch();
  }

  /// Adds an AI bot player to the current lobby.
  bool addBot({bool isArabic = true}) {
    if (_phase != GamePhase.lobby) return false;
    final activeCount = _players.where((p) => p.connected).length;
    if (activeCount >= config.maxPlayers) return false;

    final botIndex = _players.where((p) => p.id.startsWith('bot_')).length;
    final names = isArabic ? _botNamesAr : _botNamesEn;
    final name = names[botIndex % names.length];

    _players.add(LobbyPlayer(
      id: 'bot_${_nextPlayerNum++}',
      name: name,
      isHost: false,
      ready: true,
      connected: true,
      colorIndex: _players.length % 8,
      transport: 'ai',
      outfitId: _botOutfits[botIndex % _botOutfits.length],
      headwearId: _botHeadwear[botIndex % _botHeadwear.length],
    ));
    _broadcastLobby();
    return true;
  }

  /// Refreshes local IPs (useful if Host turned on Hotspot after entering the Lobby!).
  Future<void> refreshLocalIps() async {
    _hostIps = await NetworkUtils.getCandidateLocalIpv4s();
    _notifyLobby();
  }

  /// Enables or retries Android Bluetooth RFCOMM server after permissions/BT are turned on.
  Future<bool> enableBluetoothServer() async {
    await NativeBridge.requestBluetoothPermissions();
    final ok = await _startBluetoothServer();
    _notifyLobby();
    return ok;
  }

  Future<bool> _startBluetoothServer() async {
    if (!NativeBridge.isAndroid) return false;
    await _btSub?.cancel();
    _btSub = null;

    final ok = await NativeBridge.btStartServer();
    _btServerActive = ok;
    if (!ok) return false;

    _btSub = NativeBridge.btEvents.listen((event) {
      final type = event['event'] as String?;
      final connId = event['connId'] as String?;
      if (connId == null) return;

      switch (type) {
        case 'client_message':
          final raw = event['data'] as String?;
          if (raw != null) {
            _handleIncomingMessage(_BtTransport(connId), raw, btConnId: connId);
          }
          break;
        case 'client_disconnected':
          final playerId = _btConnToPlayerId.remove(connId);
          _handleDisconnect(playerId);
          break;
      }
    });
    return true;
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final path = request.uri.path;

    // 1. Game WebSocket endpoint
    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
      try {
        final ws = await WebSocketTransformer.upgrade(request);
        _attachWebSocket(ws);
      } catch (_) {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      }
      return;
    }

    // 2. Room discovery JSON endpoint (/info) — used by LanTcpRoomScanner when UDP is blocked!
    if (path == '/info') {
      final info = jsonEncode({
        'game': 'Delta Local Force',
        'ip': hostIp,
        'ips': _hostIps,
        'port': _port,
        'code': config.roomCode,
        'name': config.roomName,
        'mapId': config.mapId,
        'players': _players.where((p) => p.connected).length,
        'maxPlayers': config.maxPlayers,
        'phase': _phase.name,
      });
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(info);
      await request.response.close();
      return;
    }

    // 3. Offline APK file download (/download.apk) — shares Host's installed app over Hotspot!
    if (path == '/download.apk' && _apkFilePath != null) {
      final file = File(_apkFilePath!);
      if (await file.exists()) {
        final len = await file.length();
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType('application', 'vnd.android.package-archive')
          ..headers.set('Content-Disposition', 'attachment; filename="DeltaNAWAF.apk"')
          ..headers.contentLength = len;
        await request.response.addStream(file.openRead());
        await request.response.close();
        return;
      }
    }

    // 4. Clean Arabic/English offline web download page at root (http://<HOST_IP>:45454/)
    final hasApk = _apkFilePath != null && await File(_apkFilePath!).exists();
    final html = '''
<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Delta NAWAF</title>
<style>
  body { background:#0e1310; color:#f0f4ee; font-family:sans-serif; display:flex; align-items:center; justify-content:center; min-height:100vh; margin:0; padding:20px; box-sizing:border-box; }
  .card { background:#18211b; border:1px solid #304035; border-radius:18px; padding:28px; max-width:420px; width:100%; text-align:center; }
  h1 { color:#d9a441; margin:0 0 8px; }
  p { color:#9fb0a3; line-height:1.6; }
  .code { font-size:28px; font-weight:900; letter-spacing:4px; color:#d9a441; margin:12px 0; }
  a.btn { display:block; background:#d9a441; color:#121612; text-decoration:none; font-weight:800; font-size:18px; padding:16px; border-radius:12px; margin-top:18px; }
</style>
</head>
<body>
  <div class="card">
    <h1>Delta NAWAF</h1>
    <p>غرفة اللعب المحلية جاهزة بدون إنترنت</p>
    <div class="code">#${config.roomCode}</div>
    ${hasApk ? '<a class="btn" href="/download.apk">تحميل لعبة Delta NAWAF (APK)</a><p style="font-size:13px;margin-top:14px;">بعد التحميل ثبّت التطبيق ثم امسح رمز الغرفة للانضمام فورًا.</p>' : '<p>افتح التطبيق وأدخل رمز الغرفة أو امسح رمز QR للانضمام.</p>'}
  </div>
</body>
</html>
''';
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.html
      ..write(html);
    await request.response.close();
  }

  void _attachWebSocket(WebSocket ws) {
    final transport = _WsTransport(ws);
    String? assignedPlayerId;

    ws.listen(
      (raw) {
        if (raw is! String) return;
        final pid = _handleIncomingMessage(
          transport,
          raw,
          knownPlayerId: assignedPlayerId,
        );
        if (pid != null) assignedPlayerId = pid;
      },
      onDone: () => _handleDisconnect(assignedPlayerId),
      onError: (_) => _handleDisconnect(assignedPlayerId),
      cancelOnError: true,
    );
  }

  String? _handleIncomingMessage(
    _RemoteTransport transport,
    String raw, {
    String? knownPlayerId,
    String? btConnId,
  }) {
    final decoded = NetMsg.tryDecode(raw);
    if (decoded == null) return knownPlayerId;
    final (type, data) = decoded;

    final existingPid = knownPlayerId ?? (btConnId != null ? _btConnToPlayerId[btConnId] : null);

    if (type == NetMsg.join) {
      if (existingPid != null) return existingPid;
      final assigned = _handleJoin(transport, data);
      if (assigned != null && btConnId != null) {
        _btConnToPlayerId[btConnId] = assigned;
      }
      return assigned;
    }

    if (existingPid == null) return null;

    switch (type) {
      case NetMsg.setReady:
        final ready = data['ready'] as bool? ?? false;
        setPlayerReady(existingPid, ready);
        break;
      case NetMsg.updateProfile:
        final newName = data['name'] as String?;
        final newOutfit = data['outfit'] as String?;
        final newHeadwear = data['headwear'] as String?;
        if (newName != null && newName.trim().isNotEmpty) {
          renamePlayer(existingPid, newName);
        }
        if (newOutfit != null || newHeadwear != null) {
          updatePlayerAppearance(
            existingPid,
            outfitId: newOutfit,
            headwearId: newHeadwear,
          );
        }
        break;
      case NetMsg.input:
        if (_sim != null) {
          _sim!.applyInput(existingPid, PlayerInput.fromJson(data));
        }
        break;
      case NetMsg.ping:
        transport.send(NetMsg.encode(NetMsg.pong, {'t': data['t']}));
        break;
    }
    return existingPid;
  }

  String? _handleJoin(_RemoteTransport transport, Map<String, dynamic> data) {
    final code = (data['roomCode'] as String? ?? '').trim();
    if (code.isNotEmpty && code != config.roomCode) {
      transport.send(NetMsg.encode(NetMsg.error, {'code': 'invalid_room_code'}));
      transport.close();
      return null;
    }

    if (_phase != GamePhase.lobby) {
      transport.send(NetMsg.encode(NetMsg.error, {'code': 'round_started'}));
      transport.close();
      return null;
    }

    final activeCount = _players.where((p) => p.connected).length;
    if (activeCount >= config.maxPlayers) {
      transport.send(NetMsg.encode(NetMsg.error, {'code': 'room_full'}));
      transport.close();
      return null;
    }

    final rawName = (data['name'] as String? ?? '').trim();
    final safeName = rawName.isEmpty ? 'Player $_nextPlayerNum' : rawName;
    final outfit = (data['outfit'] as String? ?? '').trim();
    final headwear = (data['headwear'] as String? ?? '').trim();
    final playerId = 'p${_nextPlayerNum++}';
    final colorIdx = (_players.length) % 8;

    final player = LobbyPlayer(
      id: playerId,
      name: safeName,
      isHost: false,
      ready: false,
      connected: true,
      colorIndex: colorIdx,
      transport: transport.transportLabel,
      outfitId: outfit.isEmpty ? 'desert_multicam' : outfit,
      headwearId: headwear.isEmpty ? 'fast_helmet' : headwear,
    );

    _players.add(player);
    _clients[playerId] = _ClientConn(playerId: playerId, transport: transport);

    transport.send(
      NetMsg.encode(NetMsg.welcome, {
        'playerId': playerId,
        'config': config.toJson(),
      }),
    );

    _broadcastLobby();
    return playerId;
  }

  void _handleDisconnect(String? playerId) {
    if (playerId == null) return;
    _clients.remove(playerId);

    final idx = _players.indexWhere((p) => p.id == playerId);
    if (idx == -1) return;

    if (_phase == GamePhase.lobby) {
      _players.removeAt(idx);
      _broadcastLobby();
    } else {
      _players[idx] = _players[idx].copyWith(connected: false, ready: false);
      _sim?.markDisconnected(playerId);
      _broadcastLobby();
    }
  }

  void setPlayerReady(String playerId, bool ready) {
    if (_phase != GamePhase.lobby) return;
    final idx = _players.indexWhere((p) => p.id == playerId);
    if (idx == -1) return;
    _players[idx] = _players[idx].copyWith(ready: ready);
    _broadcastLobby();
  }

  void applyHostInput(PlayerInput input) {
    _sim?.applyInput(hostPlayerId, input);
  }

  /// Starts an open-ended match (Endless Respawn OR Last-Man-Standing, NO time limit!).
  bool startMatch() {
    final connected = _players.where((p) => p.connected).toList();
    if (connected.length < 2) return false;

    _tickTimer?.cancel();
    final map = GameMap.byId(config.mapId);
    _sim = GameSimulationEngine(map: map, mode: config.mode);
    _sim!.startMatch(connected);
    _phase = _sim!.phase;

    _broadcastLobby();

    final initialSnap = _sim!.step(0);
    _latestSnapshot = initialSnap;
    _broadcastSnapshot(initialSnap);

    _tickTimer = Timer.periodic(
      const Duration(milliseconds: 33),
      (_) {
        final sim = _sim;
        if (sim == null || sim.isPaused) return;
        final snap = sim.step(NetMsg.tickDt);
        _phase = snap.phase;
        _latestSnapshot = snap;
        _broadcastSnapshot(snap);

        if (snap.phase == GamePhase.finished) {
          _tickTimer?.cancel();
          _tickTimer = null;
          _broadcastLobby();
        }
      },
    );
    return true;
  }

  void setPaused(bool paused) {
    _sim?.setPaused(paused);
  }

  void setTrueBallistics(bool enabled) {
    _sim?.setTrueBallistics(enabled);
  }

  void renamePlayer(String playerId, String newName) {
    final cleaned = newName.trim();
    if (cleaned.isEmpty) return;
    final idx = _players.indexWhere((p) => p.id == playerId);
    if (idx != -1) {
      _players[idx] = _players[idx].copyWith(name: cleaned);
      _broadcastLobby();
    }
    _sim?.renamePlayer(playerId, cleaned);
  }

  void updatePlayerAppearance(String playerId, {String? outfitId, String? headwearId}) {
    final idx = _players.indexWhere((p) => p.id == playerId);
    if (idx != -1) {
      _players[idx] = _players[idx].copyWith(
        outfitId: outfitId,
        headwearId: headwearId,
      );
      _broadcastLobby();
    }
    _sim?.updatePlayerAppearance(playerId, outfitId: outfitId, headwearId: headwearId);
  }

  /// Lets Host / Solo player end the endless match whenever they want and view scoreboard.
  void finishMatchNow() {
    final sim = _sim;
    if (sim == null) return;
    final snap = sim.finishMatchNow();
    _phase = snap.phase;
    _latestSnapshot = snap;
    _tickTimer?.cancel();
    _tickTimer = null;
    _broadcastSnapshot(snap);
    _broadcastLobby();
  }

  bool startRematch() {
    _players.removeWhere((p) => !p.connected);
    return startMatch();
  }

  void returnToLobby() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _sim = null;
    _latestSnapshot = null;
    _phase = GamePhase.lobby;
    _players.removeWhere((p) => !p.connected);
    for (var i = 0; i < _players.length; i++) {
      final p = _players[i];
      _players[i] = p.copyWith(ready: p.isHost);
    }
    _broadcastLobby();
  }

  void _broadcastLobby() {
    final msg = NetMsg.encode(NetMsg.lobby, {
      'config': config.toJson(),
      'phase': _phase.name,
      'players': _players.map((p) => p.toJson()).toList(),
    });
    for (final client in _clients.values) {
      client.transport.send(msg);
    }
    _notifyLobby();
  }

  void _broadcastSnapshot(WorldSnapshot snapshot) {
    final msg = NetMsg.encode(NetMsg.state, snapshot.toJson());
    for (final client in _clients.values) {
      client.transport.send(msg);
    }
    onSnapshot?.call(snapshot);
  }

  void _notifyLobby() {
    onLobbyUpdated?.call(List.unmodifiable(_players), _phase);
  }

  Future<void> stop() async {
    _tickTimer?.cancel();
    _tickTimer = null;
    await _udpBroadcaster.stop();

    final closeMsg = NetMsg.encode(NetMsg.roomClosed, {});
    for (final client in _clients.values.toList()) {
      client.transport.send(closeMsg);
      await client.transport.close();
    }
    _clients.clear();
    _btConnToPlayerId.clear();

    await _btSub?.cancel();
    _btSub = null;
    if (_btServerActive) {
      await NativeBridge.btStopServer();
      _btServerActive = false;
    }

    try {
      await _httpServer?.close(force: true);
    } catch (_) {}
    _httpServer = null;
  }
}
