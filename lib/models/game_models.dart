import 'weapon.dart';

enum GamePhase {
  lobby,
  countdown,
  playing,
  finished;

  static GamePhase fromName(String? value) {
    for (final p in values) {
      if (p.name == value) return p;
    }
    return GamePhase.lobby;
  }
}

class RoomConfig {
  final String roomName;
  final String roomCode;
  final String mapId;
  final int maxPlayers;

  const RoomConfig({
    required this.roomName,
    required this.roomCode,
    required this.mapId,
    required this.maxPlayers,
  });

  Map<String, dynamic> toJson() => {
        'roomName': roomName,
        'roomCode': roomCode,
        'mapId': mapId,
        'maxPlayers': maxPlayers,
      };

  factory RoomConfig.fromJson(Map<String, dynamic> json) => RoomConfig(
        roomName: json['roomName'] as String? ?? 'Delta Room',
        roomCode: json['roomCode'] as String? ?? '0000',
        mapId: json['mapId'] as String? ?? 'desert_outpost',
        maxPlayers: (json['maxPlayers'] as num?)?.toInt() ?? 8,
      );
}

class LobbyPlayer {
  final String id;
  final String name;
  final bool isHost;
  final bool ready;
  final bool connected;
  final int colorIndex;
  final String transport; // 'host', 'wifi', 'bt'

  const LobbyPlayer({
    required this.id,
    required this.name,
    required this.isHost,
    required this.ready,
    required this.connected,
    required this.colorIndex,
    this.transport = 'wifi',
  });

  LobbyPlayer copyWith({
    String? name,
    bool? ready,
    bool? connected,
    String? transport,
  }) =>
      LobbyPlayer(
        id: id,
        name: name ?? this.name,
        isHost: isHost,
        ready: ready ?? this.ready,
        connected: connected ?? this.connected,
        colorIndex: colorIndex,
        transport: transport ?? this.transport,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'isHost': isHost,
        'ready': ready,
        'connected': connected,
        'colorIndex': colorIndex,
        'tr': transport,
      };

  factory LobbyPlayer.fromJson(Map<String, dynamic> json) => LobbyPlayer(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Player',
        isHost: json['isHost'] as bool? ?? false,
        ready: json['ready'] as bool? ?? false,
        connected: json['connected'] as bool? ?? true,
        colorIndex: (json['colorIndex'] as num?)?.toInt() ?? 0,
        transport: json['tr'] as String? ?? 'wifi',
      );
}

class PlayerInput {
  final double moveX;
  final double moveY;
  final double aimAngle;
  final bool firing;
  final WeaponType weapon;
  final bool crouching;
  final int seq;

  const PlayerInput({
    this.moveX = 0,
    this.moveY = 0,
    this.aimAngle = 0,
    this.firing = false,
    this.weapon = WeaponType.pistol,
    this.crouching = false,
    this.seq = 0,
  });

  Map<String, dynamic> toJson() => {
        'mx': double.parse(moveX.toStringAsFixed(3)),
        'my': double.parse(moveY.toStringAsFixed(3)),
        'a': double.parse(aimAngle.toStringAsFixed(3)),
        'f': firing,
        'w': weapon.id,
        'c': crouching,
        's': seq,
      };

  factory PlayerInput.fromJson(Map<String, dynamic> json) => PlayerInput(
        moveX: ((json['mx'] as num?)?.toDouble() ?? 0).clamp(-1.0, 1.0),
        moveY: ((json['my'] as num?)?.toDouble() ?? 0).clamp(-1.0, 1.0),
        aimAngle: (json['a'] as num?)?.toDouble() ?? 0,
        firing: json['f'] as bool? ?? false,
        weapon: WeaponType.fromId(json['w'] as String?),
        crouching: json['c'] as bool? ?? false,
        seq: (json['s'] as num?)?.toInt() ?? 0,
      );
}

class PlayerSnapshot {
  final String id;
  final String name;
  final int colorIndex;
  final double x;
  final double y;
  final double angle;
  final double hp;
  final bool alive;
  final bool connected;
  final bool crouching;
  final bool hidden;
  final bool revealed;
  final WeaponType weapon;
  final double cooldownRemaining;
  final int kills;

  const PlayerSnapshot({
    required this.id,
    required this.name,
    required this.colorIndex,
    required this.x,
    required this.y,
    required this.angle,
    required this.hp,
    required this.alive,
    required this.connected,
    required this.crouching,
    required this.hidden,
    required this.revealed,
    required this.weapon,
    required this.cooldownRemaining,
    required this.kills,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'ci': colorIndex,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
        'a': double.parse(angle.toStringAsFixed(3)),
        'hp': hp.round(),
        'al': alive,
        'cn': connected,
        'cr': crouching,
        'hd': hidden,
        'rv': revealed,
        'w': weapon.id,
        'cd': double.parse(cooldownRemaining.toStringAsFixed(2)),
        'k': kills,
      };

  factory PlayerSnapshot.fromJson(Map<String, dynamic> json) => PlayerSnapshot(
        id: json['id'] as String,
        name: json['n'] as String? ?? 'Player',
        colorIndex: (json['ci'] as num?)?.toInt() ?? 0,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        angle: (json['a'] as num?)?.toDouble() ?? 0,
        hp: (json['hp'] as num?)?.toDouble() ?? 0,
        alive: json['al'] as bool? ?? false,
        connected: json['cn'] as bool? ?? true,
        crouching: json['cr'] as bool? ?? false,
        hidden: json['hd'] as bool? ?? false,
        revealed: json['rv'] as bool? ?? false,
        weapon: WeaponType.fromId(json['w'] as String?),
        cooldownRemaining: (json['cd'] as num?)?.toDouble() ?? 0,
        kills: (json['k'] as num?)?.toInt() ?? 0,
      );
}

class ProjectileSnapshot {
  final int id;
  final String ownerId;
  final WeaponType weapon;
  final double x;
  final double y;
  final double prevX;
  final double prevY;

  const ProjectileSnapshot({
    required this.id,
    required this.ownerId,
    required this.weapon,
    required this.x,
    required this.y,
    required this.prevX,
    required this.prevY,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'o': ownerId,
        'w': weapon.id,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
        'px': double.parse(prevX.toStringAsFixed(1)),
        'py': double.parse(prevY.toStringAsFixed(1)),
      };

  factory ProjectileSnapshot.fromJson(Map<String, dynamic> json) => ProjectileSnapshot(
        id: (json['id'] as num).toInt(),
        ownerId: json['o'] as String,
        weapon: WeaponType.fromId(json['w'] as String?),
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        prevX: (json['px'] as num).toDouble(),
        prevY: (json['py'] as num).toDouble(),
      );
}

class CombatEvent {
  final String type; // shot, knife, hit, kill, disconnect
  final double x;
  final double y;
  final double angle;
  final String? actorName;
  final String? targetName;
  final String? weaponId;

  const CombatEvent({
    required this.type,
    required this.x,
    required this.y,
    this.angle = 0,
    this.actorName,
    this.targetName,
    this.weaponId,
  });

  Map<String, dynamic> toJson() => {
        't': type,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
        'a': double.parse(angle.toStringAsFixed(3)),
        if (actorName != null) 'an': actorName,
        if (targetName != null) 'tn': targetName,
        if (weaponId != null) 'w': weaponId,
      };

  factory CombatEvent.fromJson(Map<String, dynamic> json) => CombatEvent(
        type: json['t'] as String,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        angle: (json['a'] as num?)?.toDouble() ?? 0,
        actorName: json['an'] as String?,
        targetName: json['tn'] as String?,
        weaponId: json['w'] as String?,
      );
}

class MatchResult {
  final String? winnerId;
  final String? winnerName;
  final String reason; // last_standing, all_disconnected, draw
  final List<PlayerSnapshot> standings;

  const MatchResult({
    required this.winnerId,
    required this.winnerName,
    required this.reason,
    required this.standings,
  });

  Map<String, dynamic> toJson() => {
        'winnerId': winnerId,
        'winnerName': winnerName,
        'reason': reason,
        'standings': standings.map((s) => s.toJson()).toList(),
      };

  factory MatchResult.fromJson(Map<String, dynamic> json) => MatchResult(
        winnerId: json['winnerId'] as String?,
        winnerName: json['winnerName'] as String?,
        reason: json['reason'] as String? ?? 'last_standing',
        standings: (json['standings'] as List<dynamic>? ?? [])
            .map((e) => PlayerSnapshot.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class WorldSnapshot {
  final int tick;
  final GamePhase phase;
  final double countdownSec;
  final double elapsedTimeSec;
  final List<PlayerSnapshot> players;
  final List<ProjectileSnapshot> projectiles;
  final List<CombatEvent> events;
  final MatchResult? result;

  const WorldSnapshot({
    required this.tick,
    required this.phase,
    required this.countdownSec,
    required this.elapsedTimeSec,
    required this.players,
    required this.projectiles,
    required this.events,
    this.result,
  });

  Map<String, dynamic> toJson() => {
        'tk': tick,
        'ph': phase.name,
        'cd': double.parse(countdownSec.toStringAsFixed(2)),
        'et': double.parse(elapsedTimeSec.toStringAsFixed(1)),
        'pl': players.map((p) => p.toJson()).toList(),
        'pr': projectiles.map((p) => p.toJson()).toList(),
        'ev': events.map((e) => e.toJson()).toList(),
        if (result != null) 'res': result!.toJson(),
      };

  factory WorldSnapshot.fromJson(Map<String, dynamic> json) => WorldSnapshot(
        tick: (json['tk'] as num?)?.toInt() ?? 0,
        phase: GamePhase.fromName(json['ph'] as String?),
        countdownSec: (json['cd'] as num?)?.toDouble() ?? 0,
        elapsedTimeSec: (json['et'] as num?)?.toDouble() ?? 0,
        players: (json['pl'] as List<dynamic>? ?? [])
            .map((e) => PlayerSnapshot.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        projectiles: (json['pr'] as List<dynamic>? ?? [])
            .map((e) => ProjectileSnapshot.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        events: (json['ev'] as List<dynamic>? ?? [])
            .map((e) => CombatEvent.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        result: json['res'] != null
            ? MatchResult.fromJson(Map<String, dynamic>.from(json['res'] as Map))
            : null,
      );
}

/// QR payload & room invitation URI codec (supports multiple Host candidate IPs!).
class RoomInvitePayload {
  final String hostIp;
  final List<String> allIps;
  final int port;
  final String roomCode;
  final String roomName;

  const RoomInvitePayload({
    required this.hostIp,
    this.allIps = const [],
    required this.port,
    required this.roomCode,
    required this.roomName,
  });

  List<String> get candidateIps {
    final set = <String>{if (hostIp.isNotEmpty) hostIp, ...allIps};
    return set.where((ip) => ip.isNotEmpty).toList();
  }

  String toQrString() {
    final ips = candidateIps;
    final uri = Uri(
      scheme: 'dlf',
      host: 'join',
      queryParameters: {
        'ip': hostIp,
        if (ips.length > 1) 'ips': ips.join(','),
        'port': '$port',
        'code': roomCode,
        'name': roomName,
      },
    );
    return uri.toString();
  }

  static RoomInvitePayload? tryParseQr(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('dlf://')) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'dlf') return null;
    final ip = uri.queryParameters['ip'];
    final ipsRaw = uri.queryParameters['ips'] ?? '';
    final port = int.tryParse(uri.queryParameters['port'] ?? '');
    final code = uri.queryParameters['code'] ?? '';
    final name = uri.queryParameters['name'] ?? 'Delta Room';
    if (ip == null || ip.isEmpty || port == null || port <= 0) return null;
    final extraIps = ipsRaw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return RoomInvitePayload(
      hostIp: ip,
      allIps: {ip, ...extraIps}.toList(),
      port: port,
      roomCode: code,
      roomName: name,
    );
  }
}

class DiscoveredRoom {
  final String hostIp;
  final List<String> allIps;
  final int port;
  final String roomCode;
  final String roomName;
  final String mapId;
  final int playerCount;
  final int maxPlayers;
  final GamePhase phase;
  final String source; // 'udp', 'lan', or 'ble'
  final DateTime lastSeen;

  const DiscoveredRoom({
    required this.hostIp,
    this.allIps = const [],
    required this.port,
    required this.roomCode,
    required this.roomName,
    required this.mapId,
    required this.playerCount,
    required this.maxPlayers,
    required this.phase,
    required this.source,
    required this.lastSeen,
  });

  List<String> get candidateIps => {hostIp, ...allIps}.where((e) => e.isNotEmpty).toList();
  String get key => '$roomCode:$port';
}
