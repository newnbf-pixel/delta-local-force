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

/// Tactical player stances: 0 = standing, 1 = crouching, 2 = prone (lying down / stealth).
enum PlayerStance {
  standing,
  crouching,
  prone;

  static PlayerStance fromIndex(int? i) {
    if (i == 1) return PlayerStance.crouching;
    if (i == 2) return PlayerStance.prone;
    return PlayerStance.standing;
  }

  PlayerStance get next => values[(index + 1) % values.length];
}

enum MatchMode {
  endless, // Open-ended endless play with respawns & score accumulation (user ends whenever they want!)
  lastStanding; // Classic single-life Last Man Standing

  static MatchMode fromName(String? value) {
    if (value == 'lastStanding') return MatchMode.lastStanding;
    return MatchMode.endless;
  }
}

class RoomConfig {
  final String roomName;
  final String roomCode;
  final String mapId;
  final int maxPlayers;
  final MatchMode mode;

  const RoomConfig({
    required this.roomName,
    required this.roomCode,
    required this.mapId,
    required this.maxPlayers,
    this.mode = MatchMode.endless,
  });

  Map<String, dynamic> toJson() => {
        'roomName': roomName,
        'roomCode': roomCode,
        'mapId': mapId,
        'maxPlayers': maxPlayers,
        'mode': mode.name,
      };

  factory RoomConfig.fromJson(Map<String, dynamic> json) => RoomConfig(
        roomName: json['roomName'] as String? ?? 'Delta Room',
        roomCode: json['roomCode'] as String? ?? '0000',
        mapId: json['mapId'] as String? ?? 'desert_outpost',
        maxPlayers: (json['maxPlayers'] as num?)?.toInt() ?? 8,
        mode: MatchMode.fromName(json['mode'] as String?),
      );
}

class LobbyPlayer {
  final String id;
  final String name;
  final bool isHost;
  final bool ready;
  final bool connected;
  final int colorIndex;
  final String transport; // 'host', 'wifi', 'bt', 'ai'
  final String outfitId;
  final String headwearId;

  const LobbyPlayer({
    required this.id,
    required this.name,
    required this.isHost,
    required this.ready,
    required this.connected,
    required this.colorIndex,
    this.transport = 'wifi',
    this.outfitId = 'desert_multicam',
    this.headwearId = 'fast_helmet',
  });

  LobbyPlayer copyWith({
    String? name,
    bool? ready,
    bool? connected,
    String? transport,
    String? outfitId,
    String? headwearId,
  }) =>
      LobbyPlayer(
        id: id,
        name: name ?? this.name,
        isHost: isHost,
        ready: ready ?? this.ready,
        connected: connected ?? this.connected,
        colorIndex: colorIndex,
        transport: transport ?? this.transport,
        outfitId: outfitId ?? this.outfitId,
        headwearId: headwearId ?? this.headwearId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'isHost': isHost,
        'ready': ready,
        'connected': connected,
        'colorIndex': colorIndex,
        'tr': transport,
        'out': outfitId,
        'hw': headwearId,
      };

  factory LobbyPlayer.fromJson(Map<String, dynamic> json) => LobbyPlayer(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Player',
        isHost: json['isHost'] as bool? ?? false,
        ready: json['ready'] as bool? ?? false,
        connected: json['connected'] as bool? ?? true,
        colorIndex: (json['colorIndex'] as num?)?.toInt() ?? 0,
        transport: json['tr'] as String? ?? 'wifi',
        outfitId: json['out'] as String? ?? 'desert_multicam',
        headwearId: json['hw'] as String? ?? 'fast_helmet',
      );
}

class PlayerInput {
  final double moveX;
  final double moveY;
  final double aimAngle;
  final double aimPitch;
  final bool firing;
  final bool scoped;
  final WeaponType weapon;
  final PlayerStance stance;
  final bool sprinting;
  final int seq;

  const PlayerInput({
    this.moveX = 0,
    this.moveY = 0,
    this.aimAngle = 0,
    this.aimPitch = 0,
    this.firing = false,
    this.scoped = false,
    this.weapon = WeaponType.assault,
    this.stance = PlayerStance.standing,
    this.sprinting = false,
    this.seq = 0,
  });

  bool get crouching => stance != PlayerStance.standing;

  Map<String, dynamic> toJson() => {
        'mx': double.parse(moveX.toStringAsFixed(3)),
        'my': double.parse(moveY.toStringAsFixed(3)),
        'a': double.parse(aimAngle.toStringAsFixed(4)),
        'p': double.parse(aimPitch.toStringAsFixed(4)),
        'f': firing,
        'sc': scoped,
        'w': weapon.id,
        'st': stance.index,
        'sp': sprinting,
        's': seq,
      };

  factory PlayerInput.fromJson(Map<String, dynamic> json) => PlayerInput(
        moveX: ((json['mx'] as num?)?.toDouble() ?? 0).clamp(-1.0, 1.0),
        moveY: ((json['my'] as num?)?.toDouble() ?? 0).clamp(-1.0, 1.0),
        aimAngle: (json['a'] as num?)?.toDouble() ?? 0,
        aimPitch: ((json['p'] as num?)?.toDouble() ?? 0).clamp(-1.15, 0.95),
        firing: json['f'] as bool? ?? false,
        scoped: json['sc'] as bool? ?? false,
        weapon: WeaponType.fromId(json['w'] as String?),
        stance: json.containsKey('st')
            ? PlayerStance.fromIndex((json['st'] as num?)?.toInt())
            : ((json['c'] as bool? ?? false)
                ? PlayerStance.crouching
                : PlayerStance.standing),
        sprinting: json['sp'] as bool? ?? false,
        seq: (json['s'] as num?)?.toInt() ?? 0,
      );
}

class PickupSnapshot {
  final int id;
  final String type; // gold, medkit, armor, boost
  final double x;
  final double y;

  const PickupSnapshot({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        't': type,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
      };

  factory PickupSnapshot.fromJson(Map<String, dynamic> json) => PickupSnapshot(
        id: (json['id'] as num).toInt(),
        type: json['t'] as String? ?? 'gold',
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
      );
}

class PlayerSnapshot {
  final String id;
  final String name;
  final int colorIndex;
  final double x;
  final double y;
  final double z; // 3D surface elevation
  final double angle;
  final double pitch;
  final double hp;
  final double armor;
  final bool alive;
  final bool connected;
  final PlayerStance stance;
  final bool sprinting;
  final bool hidden;
  final bool revealed;
  final bool boosted;
  final WeaponType weapon;
  final double cooldownRemaining;
  final double respawnSec;
  final int kills;
  final int score;
  final int streak;
  final String outfitId;
  final String headwearId;

  const PlayerSnapshot({
    required this.id,
    required this.name,
    required this.colorIndex,
    required this.x,
    required this.y,
    this.z = 0,
    required this.angle,
    this.pitch = 0,
    required this.hp,
    this.armor = 0,
    required this.alive,
    required this.connected,
    this.stance = PlayerStance.standing,
    this.sprinting = false,
    required this.hidden,
    required this.revealed,
    this.boosted = false,
    required this.weapon,
    required this.cooldownRemaining,
    this.respawnSec = 0,
    required this.kills,
    this.score = 0,
    this.streak = 0,
    this.outfitId = 'desert_multicam',
    this.headwearId = 'fast_helmet',
  });

  bool get crouching => stance != PlayerStance.standing;

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'ci': colorIndex,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
        'z': double.parse(z.toStringAsFixed(1)),
        'a': double.parse(angle.toStringAsFixed(3)),
        'p': double.parse(pitch.toStringAsFixed(3)),
        'hp': hp.round(),
        'ar': armor.round(),
        'al': alive,
        'cn': connected,
        'st': stance.index,
        'sp': sprinting,
        'hd': hidden,
        'rv': revealed,
        'bs': boosted,
        'w': weapon.id,
        'cd': double.parse(cooldownRemaining.toStringAsFixed(2)),
        'rs': double.parse(respawnSec.toStringAsFixed(1)),
        'k': kills,
        'sc': score,
        'sk': streak,
        'out': outfitId,
        'hw': headwearId,
      };

  factory PlayerSnapshot.fromJson(Map<String, dynamic> json) => PlayerSnapshot(
        id: json['id'] as String,
        name: json['n'] as String? ?? 'Player',
        colorIndex: (json['ci'] as num?)?.toInt() ?? 0,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        z: (json['z'] as num?)?.toDouble() ?? 0,
        angle: (json['a'] as num?)?.toDouble() ?? 0,
        pitch: (json['p'] as num?)?.toDouble() ?? 0,
        hp: (json['hp'] as num?)?.toDouble() ?? 0,
        armor: (json['ar'] as num?)?.toDouble() ?? 0,
        alive: json['al'] as bool? ?? false,
        connected: json['cn'] as bool? ?? true,
        stance: PlayerStance.fromIndex((json['st'] as num?)?.toInt()),
        sprinting: json['sp'] as bool? ?? false,
        hidden: json['hd'] as bool? ?? false,
        revealed: json['rv'] as bool? ?? false,
        boosted: json['bs'] as bool? ?? false,
        weapon: WeaponType.fromId(json['w'] as String?),
        cooldownRemaining: (json['cd'] as num?)?.toDouble() ?? 0,
        respawnSec: (json['rs'] as num?)?.toDouble() ?? 0,
        kills: (json['k'] as num?)?.toInt() ?? 0,
        score: (json['sc'] as num?)?.toInt() ?? 0,
        streak: (json['sk'] as num?)?.toInt() ?? 0,
        outfitId: json['out'] as String? ?? 'desert_multicam',
        headwearId: json['hw'] as String? ?? 'fast_helmet',
      );
}

class ProjectileSnapshot {
  final int id;
  final String ownerId;
  final WeaponType weapon;
  final double x;
  final double y;
  final double z;
  final double prevX;
  final double prevY;

  const ProjectileSnapshot({
    required this.id,
    required this.ownerId,
    required this.weapon,
    required this.x,
    required this.y,
    this.z = 22,
    required this.prevX,
    required this.prevY,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'o': ownerId,
        'w': weapon.id,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
        'z': double.parse(z.toStringAsFixed(1)),
        'px': double.parse(prevX.toStringAsFixed(1)),
        'py': double.parse(prevY.toStringAsFixed(1)),
      };

  factory ProjectileSnapshot.fromJson(Map<String, dynamic> json) => ProjectileSnapshot(
        id: (json['id'] as num).toInt(),
        ownerId: json['o'] as String,
        weapon: WeaponType.fromId(json['w'] as String?),
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        z: (json['z'] as num?)?.toDouble() ?? 22,
        prevX: (json['px'] as num).toDouble(),
        prevY: (json['py'] as num).toDouble(),
      );
}

class CombatEvent {
  final String type; // shot, knife, hit, kill, impact, pickup, disconnect
  final double x;
  final double y;
  final double? hitZ;
  final double angle;
  final String? actorId;
  final String? targetId;
  final String? actorName;
  final String? targetName;
  final String? weaponId;
  final String? hitZone; // head, chest, stomach, arm, leg
  final int? damage;
  final int? points;

  const CombatEvent({
    required this.type,
    required this.x,
    required this.y,
    this.hitZ,
    this.angle = 0,
    this.actorId,
    this.targetId,
    this.actorName,
    this.targetName,
    this.weaponId,
    this.hitZone,
    this.damage,
    this.points,
  });

  Map<String, dynamic> toJson() => {
        't': type,
        'x': double.parse(x.toStringAsFixed(1)),
        'y': double.parse(y.toStringAsFixed(1)),
        if (hitZ != null) 'z': double.parse(hitZ!.toStringAsFixed(1)),
        'a': double.parse(angle.toStringAsFixed(3)),
        if (actorId != null) 'aid': actorId,
        if (targetId != null) 'tid': targetId,
        if (actorName != null) 'an': actorName,
        if (targetName != null) 'tn': targetName,
        if (weaponId != null) 'w': weaponId,
        if (hitZone != null) 'zn': hitZone,
        if (damage != null) 'dmg': damage,
        if (points != null) 'pt': points,
      };

  factory CombatEvent.fromJson(Map<String, dynamic> json) => CombatEvent(
        type: json['t'] as String,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        hitZ: (json['z'] as num?)?.toDouble(),
        angle: (json['a'] as num?)?.toDouble() ?? 0,
        actorId: json['aid'] as String?,
        targetId: json['tid'] as String?,
        actorName: json['an'] as String?,
        targetName: json['tn'] as String?,
        weaponId: json['w'] as String?,
        hitZone: json['zn'] as String?,
        damage: (json['dmg'] as num?)?.toInt(),
        points: (json['pt'] as num?)?.toInt(),
      );
}

class MatchResult {
  final String? winnerId;
  final String? winnerName;
  final String reason; // last_standing, manual_finish, all_disconnected, draw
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
  final bool paused;
  final List<PlayerSnapshot> players;
  final List<ProjectileSnapshot> projectiles;
  final List<PickupSnapshot> pickups;
  final List<CombatEvent> events;
  final MatchResult? result;

  const WorldSnapshot({
    required this.tick,
    required this.phase,
    required this.countdownSec,
    required this.elapsedTimeSec,
    this.paused = false,
    required this.players,
    required this.projectiles,
    this.pickups = const [],
    required this.events,
    this.result,
  });

  Map<String, dynamic> toJson() => {
        'tk': tick,
        'ph': phase.name,
        'cd': double.parse(countdownSec.toStringAsFixed(2)),
        'et': double.parse(elapsedTimeSec.toStringAsFixed(1)),
        'ps': paused,
        'pl': players.map((p) => p.toJson()).toList(),
        'pr': projectiles.map((p) => p.toJson()).toList(),
        'pk': pickups.map((p) => p.toJson()).toList(),
        'ev': events.map((e) => e.toJson()).toList(),
        if (result != null) 'res': result!.toJson(),
      };

  factory WorldSnapshot.fromJson(Map<String, dynamic> json) => WorldSnapshot(
        tick: (json['tk'] as num?)?.toInt() ?? 0,
        phase: GamePhase.fromName(json['ph'] as String?),
        countdownSec: (json['cd'] as num?)?.toDouble() ?? 0,
        elapsedTimeSec: (json['et'] as num?)?.toDouble() ?? 0,
        paused: json['ps'] as bool? ?? false,
        players: (json['pl'] as List<dynamic>? ?? [])
            .map((e) => PlayerSnapshot.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        projectiles: (json['pr'] as List<dynamic>? ?? [])
            .map((e) => ProjectileSnapshot.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        pickups: (json['pk'] as List<dynamic>? ?? [])
            .map((e) => PickupSnapshot.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        events: (json['ev'] as List<dynamic>? ?? [])
            .map((e) => CombatEvent.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        result: json['res'] != null
            ? MatchResult.fromJson(Map<String, dynamic>.from(json['res'] as Map))
            : null,
      );
}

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
  final String source;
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
