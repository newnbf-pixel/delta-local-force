import 'dart:async';
import 'dart:io';

import '../models/game_models.dart';
import '../models/map_data.dart';
import 'game_simulation.dart';
import 'network_utils.dart';
import 'protocol.dart';
import 'udp_discovery.dart';

class _ClientConn {
  final String playerId;
  final WebSocket socket;

  _ClientConn({required this.playerId, required this.socket});
}

/// Authoritative local WebSocket host server (runs on Host's phone, zero internet).
class HostGameServer {
  final RoomConfig config;
  final String hostPlayerName;

  HttpServer? _httpServer;
  final UdpRoomBroadcaster _udpBroadcaster = UdpRoomBroadcaster();
  final Map<String, _ClientConn> _clients = {};
  final List<LobbyPlayer> _players = [];

  GameSimulationEngine? _sim;
  Timer? _tickTimer;
  WorldSnapshot? _latestSnapshot;

  String _hostIp = '127.0.0.1';
  int _port = NetMsg.defaultWsPort;
  int _nextPlayerNum = 2;
  GamePhase _phase = GamePhase.lobby;

  final void Function(List<LobbyPlayer> players, GamePhase phase)? onLobbyUpdated;
  final void Function(WorldSnapshot snapshot)? onSnapshot;

  HostGameServer({
    required this.config,
    required this.hostPlayerName,
    this.onLobbyUpdated,
    this.onSnapshot,
  });

  String get hostPlayerId => 'p1';
  String get hostIp => _hostIp;
  int get port => _port;
  GamePhase get phase => _phase;
  List<LobbyPlayer> get players => List.unmodifiable(_players);
  WorldSnapshot? get latestSnapshot => _latestSnapshot;
  bool get isUdpBroadcasting => _udpBroadcaster.isActive;

  RoomInvitePayload get invitePayload => RoomInvitePayload(
        hostIp: _hostIp,
        port: _port,
        roomCode: config.roomCode,
        roomName: config.roomName,
      );

  Future<void> start({int preferredPort = NetMsg.defaultWsPort}) async {
    _hostIp = await NetworkUtils.getLocalIpv4();

    // Try preferred port first; fall back to an ephemeral port if busy.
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
      ));

    _httpServer!.listen(_handleHttpRequest);

    await _udpBroadcaster.start(
      payloadBuilder: () => {
        'ip': _hostIp,
        'port': _port,
        'code': config.roomCode,
        'name': config.roomName,
        'mapId': config.mapId,
        'players': _players.where((p) => p.connected).length,
        'maxPlayers': config.maxPlayers,
        'phase': _phase.name,
      },
    );

    _notifyLobby();
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    if (request.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
      try {
        final ws = await WebSocketTransformer.upgrade(request);
        _attachSocket(ws);
      } catch (_) {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      }
      return;
    }

    // Simple health endpoint for quick local verification.
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write('{"game":"Delta Local Force","code":"${config.roomCode}"}');
    await request.response.close();
  }

  void _attachSocket(WebSocket ws) {
    String? assignedPlayerId;

    ws.listen(
      (raw) {
        final decoded = NetMsg.tryDecode(raw);
        if (decoded == null) return;
        final (type, data) = decoded;

        if (type == NetMsg.join) {
          if (assignedPlayerId != null) return;
          assignedPlayerId = _handleJoin(ws, data);
          return;
        }

        if (assignedPlayerId == null) return;

        switch (type) {
          case NetMsg.setReady:
            final ready = data['ready'] as bool? ?? false;
            setPlayerReady(assignedPlayerId!, ready);
            break;
          case NetMsg.input:
            if (_sim != null) {
              _sim!.applyInput(assignedPlayerId!, PlayerInput.fromJson(data));
            }
            break;
          case NetMsg.ping:
            _sendRaw(ws, NetMsg.encode(NetMsg.pong, {'t': data['t']}));
            break;
        }
      },
      onDone: () => _handleDisconnect(assignedPlayerId),
      onError: (_) => _handleDisconnect(assignedPlayerId),
      cancelOnError: true,
    );
  }

  String? _handleJoin(WebSocket ws, Map<String, dynamic> data) {
    final code = (data['roomCode'] as String? ?? '').trim();
    if (code.isNotEmpty && code != config.roomCode) {
      _sendRaw(ws, NetMsg.encode(NetMsg.error, {'code': 'invalid_room_code'}));
      ws.close();
      return null;
    }

    if (_phase != GamePhase.lobby) {
      _sendRaw(ws, NetMsg.encode(NetMsg.error, {'code': 'round_started'}));
      ws.close();
      return null;
    }

    final activeCount = _players.where((p) => p.connected).length;
    if (activeCount >= config.maxPlayers) {
      _sendRaw(ws, NetMsg.encode(NetMsg.error, {'code': 'room_full'}));
      ws.close();
      return null;
    }

    final rawName = (data['name'] as String? ?? '').trim();
    final safeName = rawName.isEmpty ? 'Player $_nextPlayerNum' : rawName;
    final playerId = 'p${_nextPlayerNum++}';
    final colorIdx = (_players.length) % 8;

    final player = LobbyPlayer(
      id: playerId,
      name: safeName,
      isHost: false,
      ready: false,
      connected: true,
      colorIndex: colorIdx,
    );

    _players.add(player);
    _clients[playerId] = _ClientConn(playerId: playerId, socket: ws);

    _sendRaw(
      ws,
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
      // Mid-match disconnect: keep in roster as disconnected, let match continue!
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

  /// Starts a match round (countdown 3-2-1 then playing).
  bool startMatch() {
    final connected = _players.where((p) => p.connected).toList();
    if (connected.length < 2) return false;

    _tickTimer?.cancel();
    final map = GameMap.byId(config.mapId);
    _sim = GameSimulationEngine(
      map: map,
      roundDurationSec: config.roundDurationSec,
    );
    _sim!.startMatch(connected);
    _phase = _sim!.phase;

    _broadcastLobby();

    final initialSnap = _sim!.step(0);
    _latestSnapshot = initialSnap;
    _broadcastSnapshot(initialSnap);

    _tickTimer = Timer.periodic(
      const Duration(milliseconds: 50), // 20 Hz tick rate
      (_) {
        final sim = _sim;
        if (sim == null) return;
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

  /// Starts an immediate rematch with all still-connected players.
  bool startRematch() {
    _players.removeWhere((p) => !p.connected);
    return startMatch();
  }

  /// Returns all connected players back to the Lobby screen.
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
      _sendRaw(client.socket, msg);
    }
    _notifyLobby();
  }

  void _broadcastSnapshot(WorldSnapshot snapshot) {
    final msg = NetMsg.encode(NetMsg.state, snapshot.toJson());
    for (final client in _clients.values) {
      _sendRaw(client.socket, msg);
    }
    onSnapshot?.call(snapshot);
  }

  void _notifyLobby() {
    onLobbyUpdated?.call(List.unmodifiable(_players), _phase);
  }

  void _sendRaw(WebSocket ws, String text) {
    try {
      if (ws.readyState == WebSocket.open) {
        ws.add(text);
      }
    } catch (_) {}
  }

  Future<void> stop() async {
    _tickTimer?.cancel();
    _tickTimer = null;
    await _udpBroadcaster.stop();

    final closeMsg = NetMsg.encode(NetMsg.roomClosed, {});
    for (final client in _clients.values.toList()) {
      _sendRaw(client.socket, closeMsg);
      try {
        await client.socket.close();
      } catch (_) {}
    }
    _clients.clear();

    try {
      await _httpServer?.close(force: true);
    } catch (_) {}
    _httpServer = null;
  }
}
