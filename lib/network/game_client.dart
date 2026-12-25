import 'dart:async';
import 'dart:io';

import '../models/game_models.dart';
import 'protocol.dart';

/// WebSocket client that connects to the Host over local Wi-Fi / Hotspot.
class GameClient {
  WebSocket? _socket;
  Timer? _pingTimer;
  String? _playerId;
  RoomConfig? _roomConfig;
  int _pingMs = 0;
  bool _connected = false;

  final void Function(RoomConfig config, List<LobbyPlayer> players, GamePhase phase)?
      onLobbyUpdated;
  final void Function(WorldSnapshot snapshot)? onSnapshot;
  final void Function(String errorCode)? onDisconnected;

  GameClient({
    this.onLobbyUpdated,
    this.onSnapshot,
    this.onDisconnected,
  });

  String? get playerId => _playerId;
  RoomConfig? get roomConfig => _roomConfig;
  int get pingMs => _pingMs;
  bool get isConnected => _connected;

  /// Connects to ws://hostIp:port/ws and completes once welcome or error arrives.
  Future<({bool ok, String? errorCode})> connect({
    required String hostIp,
    required int port,
    required String playerName,
    String roomCode = '',
    Duration timeout = const Duration(seconds: 5),
  }) async {
    await disconnect(notify: false);

    final completer = Completer<({bool ok, String? errorCode})>();

    try {
      final url = 'ws://$hostIp:$port/ws';
      final ws = await WebSocket.connect(url).timeout(timeout);
      _socket = ws;
      _connected = true;

      ws.listen(
        (raw) {
          final decoded = NetMsg.tryDecode(raw);
          if (decoded == null) return;
          final (type, data) = decoded;

          switch (type) {
            case NetMsg.welcome:
              _playerId = data['playerId'] as String?;
              if (data['config'] is Map) {
                _roomConfig = RoomConfig.fromJson(
                  Map<String, dynamic>.from(data['config'] as Map),
                );
              }
              if (!completer.isCompleted) {
                completer.complete((ok: true, errorCode: null));
              }
              _startPingLoop();
              break;

            case NetMsg.error:
              final err = data['code'] as String? ?? 'cannot_connect';
              if (!completer.isCompleted) {
                completer.complete((ok: false, errorCode: err));
              }
              disconnect(notify: false);
              break;

            case NetMsg.lobby:
              if (data['config'] is Map) {
                _roomConfig = RoomConfig.fromJson(
                  Map<String, dynamic>.from(data['config'] as Map),
                );
              }
              final phase = GamePhase.fromName(data['phase'] as String?);
              final players = (data['players'] as List<dynamic>? ?? [])
                  .map((e) => LobbyPlayer.fromJson(Map<String, dynamic>.from(e as Map)))
                  .toList();
              if (_roomConfig != null) {
                onLobbyUpdated?.call(_roomConfig!, players, phase);
              }
              break;

            case NetMsg.state:
              final snap = WorldSnapshot.fromJson(data);
              onSnapshot?.call(snap);
              break;

            case NetMsg.pong:
              final sent = (data['t'] as num?)?.toInt();
              if (sent != null) {
                _pingMs = (DateTime.now().millisecondsSinceEpoch - sent).clamp(0, 999);
              }
              break;

            case NetMsg.roomClosed:
              _handleSocketLost('host_disconnected', completer);
              break;
          }
        },
        onDone: () => _handleSocketLost('host_disconnected', completer),
        onError: (_) => _handleSocketLost('cannot_connect', completer),
        cancelOnError: true,
      );

      // Send join handshake immediately.
      _send(NetMsg.encode(NetMsg.join, {
        'name': playerName,
        'roomCode': roomCode,
      }));

      return await completer.future.timeout(
        timeout,
        onTimeout: () {
          disconnect(notify: false);
          return (ok: false, errorCode: 'cannot_connect');
        },
      );
    } catch (_) {
      await disconnect(notify: false);
      return (ok: false, errorCode: 'cannot_connect');
    }
  }

  void _handleSocketLost(
    String code,
    Completer<({bool ok, String? errorCode})> completer,
  ) {
    final wasConnected = _connected;
    _connected = false;
    _pingTimer?.cancel();
    _pingTimer = null;
    _socket = null;

    if (!completer.isCompleted) {
      completer.complete((ok: false, errorCode: code));
    } else if (wasConnected) {
      onDisconnected?.call(code);
    }
  }

  void _startPingLoop() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_connected) return;
      _send(NetMsg.encode(NetMsg.ping, {
        't': DateTime.now().millisecondsSinceEpoch,
      }));
    });
  }

  void sendReady(bool ready) {
    if (!_connected) return;
    _send(NetMsg.encode(NetMsg.setReady, {'ready': ready}));
  }

  void sendInput(PlayerInput input) {
    if (!_connected) return;
    _send(NetMsg.encode(NetMsg.input, input.toJson()));
  }

  void _send(String text) {
    try {
      if (_socket != null && _socket!.readyState == WebSocket.open) {
        _socket!.add(text);
      }
    } catch (_) {}
  }

  Future<void> disconnect({bool notify = false}) async {
    final wasConnected = _connected;
    _connected = false;
    _pingTimer?.cancel();
    _pingTimer = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
    if (notify && wasConnected) {
      onDisconnected?.call('host_disconnected');
    }
  }
}
