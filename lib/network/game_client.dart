import 'dart:async';
import 'dart:io';

import '../models/game_models.dart';
import 'native_bridge.dart';
import 'protocol.dart';

/// Unified client supporting BOTH:
/// 1) Multi-IP parallel WebSocket over Wi-Fi / Mobile Hotspot (Android + iOS)
///    with Android process-to-Wi-Fi binding so offline Hotspots work even when 4G/5G is ON!
/// 2) Direct Android Bluetooth Classic RFCOMM (Android-to-Android with ZERO Wi-Fi/Hotspot!)
class GameClient {
  WebSocket? _socket;
  StreamSubscription<Map<String, dynamic>>? _btSub;
  bool _isBluetooth = false;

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
  bool get isBluetoothConnection => _isBluetooth;

  /// Connects to the Host by racing all candidate IPs in parallel (fixes multi-interface Hosts!).
  Future<({bool ok, String? errorCode})> connectMultiIp({
    required List<String> hostIps,
    required int port,
    required String playerName,
    String roomCode = '',
    String outfitId = 'desert_multicam',
    String headwearId = 'red_shemagh',
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final ips = hostIps.where((e) => e.trim().isNotEmpty).toSet().toList();
    if (ips.isEmpty) return (ok: false, errorCode: 'cannot_connect');

    await disconnect(notify: false);

    // Crucial Android fix: force OS to route LAN sockets via Wi-Fi even if 4G/5G is active!
    await NativeBridge.prepareLocalNetwork(bindWifi: true);

    if (ips.length == 1) {
      return connect(
        hostIp: ips.first,
        port: port,
        playerName: playerName,
        roomCode: roomCode,
        outfitId: outfitId,
        headwearId: headwearId,
        timeout: timeout,
      );
    }

    // Race WebSocket connections across all candidate IPs — first open socket wins!
    final winner = Completer<WebSocket?>();
    int remaining = ips.length;

    for (final ip in ips) {
      WebSocket.connect('ws://$ip:$port/ws').timeout(timeout).then((ws) {
        if (!winner.isCompleted) {
          winner.complete(ws);
        } else {
          ws.close();
        }
      }).catchError((_) {
        remaining--;
        if (remaining <= 0 && !winner.isCompleted) {
          winner.complete(null);
        }
      });
    }

    final ws = await winner.future.timeout(timeout, onTimeout: () => null);
    if (ws == null) {
      return (ok: false, errorCode: 'cannot_connect');
    }

    return _attachOpenedWebSocket(
      ws,
      playerName: playerName,
      roomCode: roomCode,
      outfitId: outfitId,
      headwearId: headwearId,
      timeout: timeout,
    );
  }

  /// Connects directly to a single ws://hostIp:port/ws address.
  Future<({bool ok, String? errorCode})> connect({
    required String hostIp,
    required int port,
    required String playerName,
    String roomCode = '',
    String outfitId = 'desert_multicam',
    String headwearId = 'red_shemagh',
    Duration timeout = const Duration(seconds: 6),
  }) async {
    await disconnect(notify: false);
    await NativeBridge.prepareLocalNetwork(bindWifi: true);

    try {
      final url = 'ws://$hostIp:$port/ws';
      final ws = await WebSocket.connect(url).timeout(timeout);
      return _attachOpenedWebSocket(
        ws,
        playerName: playerName,
        roomCode: roomCode,
        outfitId: outfitId,
        headwearId: headwearId,
        timeout: timeout,
      );
    } catch (_) {
      await disconnect(notify: false);
      return (ok: false, errorCode: 'cannot_connect');
    }
  }

  Future<({bool ok, String? errorCode})> _attachOpenedWebSocket(
    WebSocket ws, {
    required String playerName,
    required String roomCode,
    required String outfitId,
    required String headwearId,
    required Duration timeout,
  }) async {
    final completer = Completer<({bool ok, String? errorCode})>();
    _socket = ws;
    _isBluetooth = false;
    _connected = true;

    ws.listen(
      (raw) => _handleMessage(raw, completer),
      onDone: () => _handleTransportLost('host_disconnected', completer),
      onError: (_) => _handleTransportLost('cannot_connect', completer),
      cancelOnError: true,
    );

    _send(NetMsg.encode(NetMsg.join, {
      'name': playerName,
      'roomCode': roomCode,
      'outfit': outfitId,
      'headwear': headwearId,
    }));

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        disconnect(notify: false);
        return (ok: false, errorCode: 'cannot_connect');
      },
    );
  }

  /// Connects directly over Android Bluetooth Classic RFCOMM (NO Wi-Fi or Hotspot needed!).
  Future<({bool ok, String? errorCode})> connectBluetooth({
    required String address,
    required String playerName,
    String roomCode = '',
    String outfitId = 'desert_multicam',
    String headwearId = 'red_shemagh',
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await disconnect(notify: false);
    final completer = Completer<({bool ok, String? errorCode})>();

    _btSub = NativeBridge.btEvents.listen((event) {
      final type = event['event'] as String?;
      if (type == 'message') {
        _handleMessage(event['data'], completer);
      } else if (type == 'disconnected') {
        _handleTransportLost('host_disconnected', completer);
      }
    });

    final connected = await NativeBridge.btConnect(address);
    if (!connected) {
      await disconnect(notify: false);
      return (ok: false, errorCode: 'cannot_connect');
    }

    _isBluetooth = true;
    _connected = true;

    _send(NetMsg.encode(NetMsg.join, {
      'name': playerName,
      'roomCode': roomCode,
      'outfit': outfitId,
      'headwear': headwearId,
    }));

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        disconnect(notify: false);
        return (ok: false, errorCode: 'cannot_connect');
      },
    );
  }

  void sendProfileUpdate({String? name, String? outfitId, String? headwearId}) {
    if (!_connected) return;
    _send(NetMsg.encode(NetMsg.updateProfile, {
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (outfitId != null && outfitId.isNotEmpty) 'outfit': outfitId,
      if (headwearId != null && headwearId.isNotEmpty) 'headwear': headwearId,
    }));
  }

  void _handleMessage(
    dynamic raw,
    Completer<({bool ok, String? errorCode})> completer,
  ) {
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
        _handleTransportLost('host_disconnected', completer);
        break;
    }
  }

  void _handleTransportLost(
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
    if (_isBluetooth) {
      NativeBridge.btClientSend(text);
      return;
    }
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

    await _btSub?.cancel();
    _btSub = null;
    if (_isBluetooth) {
      _isBluetooth = false;
      await NativeBridge.btClientDisconnect();
    }

    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;

    if (notify && wasConnected) {
      onDisconnected?.call('host_disconnected');
    }
  }
}
