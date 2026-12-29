import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/game_models.dart';
import '../models/map_data.dart';
import 'game_client.dart';
import 'host_server.dart';
import 'native_bridge.dart';
import 'network_utils.dart';
import 'protocol.dart';

class FeedEntry {
  final String type; // kill or disconnect
  final String? actorName;
  final String? targetName;
  final DateTime createdAt;

  FeedEntry({
    required this.type,
    this.actorName,
    this.targetName,
    required this.createdAt,
  });
}

/// Manages the active multiplayer session (Host or Client) across Wi-Fi/Hotspot and Bluetooth.
class SessionController extends ChangeNotifier {
  HostGameServer? _hostServer;
  GameClient? _client;

  bool _isHost = false;
  bool _disposed = false;
  String? _localPlayerId;
  RoomConfig? _roomConfig;
  GamePhase _phase = GamePhase.lobby;
  List<LobbyPlayer> _lobbyPlayers = [];

  WorldSnapshot? _prevSnapshot;
  WorldSnapshot? _currSnapshot;
  DateTime _lastSnapshotTime = DateTime.now();

  String? _disconnectErrorCode;
  final List<FeedEntry> _feed = [];
  final StreamController<List<CombatEvent>> _combatEventsController =
      StreamController<List<CombatEvent>>.broadcast();

  int _inputSeq = 0;
  DateTime _lastClientInputSent = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isActive => _hostServer != null || _client != null;
  bool get isHost => _isHost;
  String? get localPlayerId => _localPlayerId;
  RoomConfig? get roomConfig => _roomConfig;
  GamePhase get phase => _phase;
  List<LobbyPlayer> get lobbyPlayers => List.unmodifiable(_lobbyPlayers);
  WorldSnapshot? get latestSnapshot => _currSnapshot;
  MatchResult? get matchResult => _currSnapshot?.result;
  String? get disconnectErrorCode => _disconnectErrorCode;

  List<FeedEntry> get recentFeed {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 4));
    _feed.removeWhere((e) => e.createdAt.isBefore(cutoff));
    return List.unmodifiable(_feed);
  }

  Stream<List<CombatEvent>> get combatEventsStream => _combatEventsController.stream;
  GameMap get currentMap => GameMap.byId(_roomConfig?.mapId ?? 'desert_outpost');

  RoomInvitePayload? get hostInvite => _hostServer?.invitePayload;
  String get hostIp => _hostServer?.hostIp ?? '';
  List<String> get hostIps => _hostServer?.hostIps ?? const [];
  int get hostPort => _hostServer?.port ?? NetMsg.defaultWsPort;
  bool get isUdpBroadcasting => _hostServer?.isUdpBroadcasting ?? false;
  bool get isHostBluetoothActive => _hostServer?.isBluetoothServerActive ?? false;
  bool get isClientBluetooth => _client?.isBluetoothConnection ?? false;
  bool get canHostServeApk => _hostServer?.canServeApk ?? false;
  String get hostApkDownloadUrl => _hostServer?.apkDownloadUrl ?? '';
  int get pingMs => _isHost ? 0 : (_client?.pingMs ?? 0);

  LobbyPlayer? get localLobbyPlayer {
    for (final p in _lobbyPlayers) {
      if (p.id == _localPlayerId) return p;
    }
    return null;
  }

  bool get areAllPlayersReady {
    final connected = _lobbyPlayers.where((p) => p.connected).toList();
    return connected.length >= 2 && connected.every((p) => p.ready);
  }

  int get connectedPlayerCount => _lobbyPlayers.where((p) => p.connected).length;

  /// Starts an instant Solo vs Computer match (NO other players/devices needed!).
  Future<void> startSoloVsComputer({
    required String playerName,
    required String mapId,
    int botCount = 4,
    MatchMode mode = MatchMode.endless,
    bool isArabic = true,
    String outfitId = 'desert_multicam',
    String headwearId = 'red_shemagh',
  }) async {
    await leaveSession();

    final safeBots = botCount.clamp(1, 7);
    final config = RoomConfig(
      roomName: isArabic ? 'لعب ضد الكمبيوتر' : 'Solo vs Computer',
      roomCode: 'SOLO',
      mapId: mapId,
      maxPlayers: safeBots + 1,
      mode: mode,
    );

    _isHost = true;
    _roomConfig = config;
    _disconnectErrorCode = null;
    _phase = GamePhase.lobby;

    final server = HostGameServer(
      config: config,
      hostPlayerName: playerName.trim().isEmpty ? 'Delta-1' : playerName.trim(),
      hostOutfitId: outfitId,
      hostHeadwearId: headwearId,
      onLobbyUpdated: (players, phase) {
        _lobbyPlayers = players;
        _phase = phase;
        _safeNotify();
      },
      onSnapshot: _onWorldSnapshot,
    );

    _hostServer = server;
    _localPlayerId = server.hostPlayerId;
    await server.startSoloWithBots(botCount: safeBots, isArabic: isArabic);
    _safeNotify();
  }

  /// Adds an AI bot to a multiplayer Host lobby (optional fill).
  bool addBotToLobby({bool isArabic = true}) {
    if (!_isHost || _hostServer == null) return false;
    return _hostServer!.addBot(isArabic: isArabic);
  }

  /// Creates and starts a new local Host room (Wi-Fi/Hotspot + Android Bluetooth RFCOMM).
  Future<void> createRoom({
    required String playerName,
    required String roomName,
    required String mapId,
    required int maxPlayers,
    MatchMode mode = MatchMode.endless,
    String outfitId = 'desert_multicam',
    String headwearId = 'red_shemagh',
  }) async {
    await leaveSession();

    final config = RoomConfig(
      roomName: roomName.trim().isEmpty ? 'Delta Room' : roomName.trim(),
      roomCode: NetworkUtils.generateRoomCode(),
      mapId: mapId,
      maxPlayers: maxPlayers.clamp(2, 8),
      mode: mode,
    );

    _isHost = true;
    _roomConfig = config;
    _disconnectErrorCode = null;
    _phase = GamePhase.lobby;

    final server = HostGameServer(
      config: config,
      hostPlayerName: playerName.trim(),
      hostOutfitId: outfitId,
      hostHeadwearId: headwearId,
      onLobbyUpdated: (players, phase) {
        _lobbyPlayers = players;
        _phase = phase;
        _safeNotify();
      },
      onSnapshot: _onWorldSnapshot,
    );

    _hostServer = server;
    _localPlayerId = server.hostPlayerId;
    await server.start();
    _safeNotify();
  }

  Future<void> refreshHostNetwork() async {
    await _hostServer?.refreshLocalIps();
    _safeNotify();
  }

  Future<bool> enableHostBluetooth() async {
    final ok = await _hostServer?.enableBluetoothServer() ?? false;
    _safeNotify();
    return ok;
  }

  void setPaused(bool paused) {
    if (!_isHost) return;
    _hostServer?.setPaused(paused);
    _safeNotify();
  }

  void renameLocalPlayer(String newName) {
    final cleaned = newName.trim();
    if (cleaned.isEmpty || _localPlayerId == null) return;
    if (_isHost) {
      _hostServer?.renamePlayer(_localPlayerId!, cleaned);
    } else {
      _client?.sendProfileUpdate(name: cleaned);
    }
    _safeNotify();
  }

  void updateLocalAppearance({String? outfitId, String? headwearId}) {
    if (_localPlayerId == null) return;
    if (_isHost) {
      _hostServer?.updatePlayerAppearance(
        _localPlayerId!,
        outfitId: outfitId,
        headwearId: headwearId,
      );
    } else {
      _client?.sendProfileUpdate(outfitId: outfitId, headwearId: headwearId);
    }
    _safeNotify();
  }

  void finishMatchNow() {
    if (!_isHost) return;
    _hostServer?.finishMatchNow();
  }

  /// Joins an existing Host room over Wi-Fi / Hotspot (supports multi-IP parallel racing!).
  Future<({bool ok, String? errorCode})> joinRoom({
    required List<String> hostIps,
    required int port,
    required String playerName,
    String roomCode = '',
    String outfitId = 'desert_multicam',
    String headwearId = 'red_shemagh',
  }) async {
    await leaveSession();

    _isHost = false;
    _disconnectErrorCode = null;
    _phase = GamePhase.lobby;

    final client = _createClient();
    final res = await client.connectMultiIp(
      hostIps: hostIps,
      port: port,
      playerName: playerName.trim(),
      roomCode: roomCode,
      outfitId: outfitId,
      headwearId: headwearId,
    );

    if (!res.ok) {
      await client.disconnect();
      return res;
    }

    _client = client;
    _localPlayerId = client.playerId;
    _roomConfig = client.roomConfig;
    _safeNotify();
    return res;
  }

  /// Joins an existing Android Host room directly over Bluetooth Classic RFCOMM (NO Wi-Fi!).
  Future<({bool ok, String? errorCode})> joinBluetoothRoom({
    required String address,
    required String playerName,
    String roomCode = '',
    String outfitId = 'desert_multicam',
    String headwearId = 'red_shemagh',
  }) async {
    await leaveSession();

    _isHost = false;
    _disconnectErrorCode = null;
    _phase = GamePhase.lobby;

    final client = _createClient();
    final res = await client.connectBluetooth(
      address: address,
      playerName: playerName.trim(),
      roomCode: roomCode,
      outfitId: outfitId,
      headwearId: headwearId,
    );

    if (!res.ok) {
      await client.disconnect();
      return res;
    }

    _client = client;
    _localPlayerId = client.playerId;
    _roomConfig = client.roomConfig;
    _safeNotify();
    return res;
  }

  GameClient _createClient() => GameClient(
        onLobbyUpdated: (config, players, phase) {
          _roomConfig = config;
          _lobbyPlayers = players;
          _phase = phase;
          if (phase == GamePhase.lobby) {
            _prevSnapshot = null;
            _currSnapshot = null;
          }
          _safeNotify();
        },
        onSnapshot: _onWorldSnapshot,
        onDisconnected: (code) {
          _disconnectErrorCode = code;
          _safeNotify();
        },
      );

  void _onWorldSnapshot(WorldSnapshot snap) {
    _prevSnapshot = _currSnapshot;
    _currSnapshot = snap;
    _lastSnapshotTime = DateTime.now();
    _phase = snap.phase;

    if (snap.events.isNotEmpty) {
      if (!_combatEventsController.isClosed) {
        _combatEventsController.add(snap.events);
      }
      final now = DateTime.now();
      for (final ev in snap.events) {
        if (ev.type == 'kill' || ev.type == 'disconnect' || ev.type == 'pickup') {
          _feed.insert(
            0,
            FeedEntry(
              type: ev.type,
              actorName: ev.actorName,
              targetName: ev.targetName ?? ev.weaponId,
              createdAt: now,
            ),
          );
        }
      }
      if (_feed.length > 5) {
        _feed.removeRange(5, _feed.length);
      }
    }
    _safeNotify();
  }

  List<PlayerSnapshot> getInterpolatedPlayers() {
    final curr = _currSnapshot;
    if (curr == null) return const [];
    final prev = _prevSnapshot;
    if (prev == null || _isHost) return curr.players;

    final elapsedMs = DateTime.now().difference(_lastSnapshotTime).inMilliseconds;
    final alpha = (elapsedMs / 55.0).clamp(0.0, 1.0);

    final prevById = {for (final p in prev.players) p.id: p};
    return curr.players.map((p) {
      final old = prevById[p.id];
      if (old == null) return p;
      final distSq = (p.x - old.x) * (p.x - old.x) + (p.y - old.y) * (p.y - old.y);
      if (distSq > 160 * 160) return p;

      return PlayerSnapshot(
        id: p.id,
        name: p.name,
        colorIndex: p.colorIndex,
        x: old.x + (p.x - old.x) * alpha,
        y: old.y + (p.y - old.y) * alpha,
        z: old.z + (p.z - old.z) * alpha,
        angle: _lerpAngle(old.angle, p.angle, alpha),
        hp: p.hp,
        armor: p.armor,
        alive: p.alive,
        connected: p.connected,
        stance: p.stance,
        sprinting: p.sprinting,
        hidden: p.hidden,
        revealed: p.revealed,
        boosted: p.boosted,
        weapon: p.weapon,
        cooldownRemaining: p.cooldownRemaining,
        respawnSec: p.respawnSec,
        kills: p.kills,
        score: p.score,
        streak: p.streak,
      );
    }).toList();
  }

  static double _lerpAngle(double a, double b, double t) {
    var diff = b - a;
    while (diff > math.pi) {
      diff -= 2 * math.pi;
    }
    while (diff < -math.pi) {
      diff += 2 * math.pi;
    }
    return a + diff * t;
  }

  void toggleReady() {
    final me = localLobbyPlayer;
    if (me == null) return;
    final nextReady = !me.ready;
    if (_isHost) {
      _hostServer?.setPlayerReady(me.id, nextReady);
    } else {
      _client?.sendReady(nextReady);
    }
  }

  bool startMatch() {
    if (!_isHost || _hostServer == null) return false;
    _feed.clear();
    return _hostServer!.startMatch();
  }

  bool startRematch() {
    if (!_isHost || _hostServer == null) return false;
    _feed.clear();
    return _hostServer!.startRematch();
  }

  void returnToLobby() {
    if (!_isHost || _hostServer == null) return;
    _feed.clear();
    _prevSnapshot = null;
    _currSnapshot = null;
    _hostServer!.returnToLobby();
  }

  void setTrueBallistics(bool enabled) {
    if (_isHost) {
      _hostServer?.setTrueBallistics(enabled);
    }
  }

  void sendInput(PlayerInput input, {bool forceImmediate = false}) {
    final stamped = PlayerInput(
      moveX: input.moveX,
      moveY: input.moveY,
      aimAngle: input.aimAngle,
      aimPitch: input.aimPitch,
      firing: input.firing,
      weapon: input.weapon,
      stance: input.stance,
      sprinting: input.sprinting,
      seq: ++_inputSeq,
    );

    if (_isHost) {
      _hostServer?.applyHostInput(stamped);
      return;
    }

    final now = DateTime.now();
    if (!forceImmediate &&
        !stamped.firing &&
        now.difference(_lastClientInputSent).inMilliseconds < 45) {
      return;
    }
    _lastClientInputSent = now;
    _client?.sendInput(stamped);
  }

  Future<void> leaveSession({bool notify = true}) async {
    await _hostServer?.stop();
    _hostServer = null;
    await _client?.disconnect(notify: false);
    _client = null;
    await NativeBridge.releaseLocalNetwork();
    _isHost = false;
    _localPlayerId = null;
    _roomConfig = null;
    _phase = GamePhase.lobby;
    _lobbyPlayers = [];
    _prevSnapshot = null;
    _currSnapshot = null;
    _disconnectErrorCode = null;
    _feed.clear();
    if (notify) _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    leaveSession(notify: false);
    _combatEventsController.close();
    super.dispose();
  }
}
