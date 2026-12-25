import 'dart:math' as math;

import '../models/game_models.dart';
import '../models/map_data.dart';
import '../models/weapon.dart';

class _SimPlayer {
  final String id;
  final String name;
  final int colorIndex;
  final bool isBot;
  double x;
  double y;
  double angle;
  double hp = 100;
  bool alive = true;
  bool connected = true;
  bool crouching = false;
  bool hidden = false;
  double revealTimer = 0;
  WeaponType weapon = WeaponType.pistol;
  double cooldown = 0;
  double postShotSlowTimer = 0;
  int kills = 0;
  PlayerInput lastInput = const PlayerInput();

  // Tactical AI state (used only when isBot == true)
  double aiWaypointX = 600;
  double aiWaypointY = 400;
  double aiStrafeDir = 1.0;
  double aiDecisionTimer = 0;
  double aiAimJitter = 0;

  _SimPlayer({
    required this.id,
    required this.name,
    required this.colorIndex,
    required this.x,
    required this.y,
    required this.angle,
    this.isBot = false,
  });

  PlayerSnapshot toSnapshot() => PlayerSnapshot(
        id: id,
        name: name,
        colorIndex: colorIndex,
        x: x,
        y: y,
        angle: angle,
        hp: hp,
        alive: alive,
        connected: connected,
        crouching: crouching,
        hidden: hidden,
        revealed: revealTimer > 0,
        weapon: weapon,
        cooldownRemaining: cooldown,
        kills: kills,
      );
}

class _SimProjectile {
  final int id;
  final String ownerId;
  final WeaponType weapon;
  double x;
  double y;
  double prevX;
  double prevY;
  final double vx;
  final double vy;
  final double damage;
  double remainingRange;

  _SimProjectile({
    required this.id,
    required this.ownerId,
    required this.weapon,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.damage,
    required this.remainingRange,
  })  : prevX = x,
        prevY = y;

  ProjectileSnapshot toSnapshot() => ProjectileSnapshot(
        id: id,
        ownerId: ownerId,
        weapon: weapon,
        x: x,
        y: y,
        prevX: prevX,
        prevY: prevY,
      );
}

/// Authoritative game simulation engine running on Host (or locally in Solo vs AI mode).
/// Open-ended Last-Man-Standing: NO time limit! Ends only when 1 alive player remains.
class GameSimulationEngine {
  static const double playerRadius = 17.0;
  static const double baseMoveSpeed = 195.0;
  static const double crouchSpeedFactor = 0.62;
  static const double countdownDuration = 3.0;

  final GameMap map;
  final math.Random _rng = math.Random();

  int _tick = 0;
  int _nextProjectileId = 1;
  GamePhase _phase = GamePhase.lobby;
  double _countdownSec = 0;
  double _elapsedTimeSec = 0;
  MatchResult? _result;

  final Map<String, _SimPlayer> _players = {};
  final List<_SimProjectile> _projectiles = [];
  final List<CombatEvent> _pendingEvents = [];

  GameSimulationEngine({required this.map});

  GamePhase get phase => _phase;
  MatchResult? get result => _result;

  /// Initializes a fresh open-ended round with spaced-out spawn points.
  /// Any player whose id starts with 'bot_' is controlled by tactical AI.
  void startMatch(List<LobbyPlayer> lobbyPlayers) {
    _tick = 0;
    _nextProjectileId = 1;
    _projectiles.clear();
    _pendingEvents.clear();
    _players.clear();
    _result = null;

    final connected = lobbyPlayers.where((p) => p.connected).toList();
    final spawns = List<SpawnPoint>.from(map.spawns);

    for (var i = 0; i < connected.length; i++) {
      final p = connected[i];
      final sp = spawns[i % spawns.length];
      final isBot = p.id.startsWith('bot_');
      final simP = _SimPlayer(
        id: p.id,
        name: p.name,
        colorIndex: p.colorIndex,
        x: sp.x,
        y: sp.y,
        angle: sp.facingAngle,
        isBot: isBot,
      );
      if (isBot) {
        _pickNewBotWaypoint(simP);
      }
      _players[p.id] = simP;
    }

    _phase = GamePhase.countdown;
    _countdownSec = countdownDuration;
    _elapsedTimeSec = 0;
  }

  void applyInput(String playerId, PlayerInput input) {
    final p = _players[playerId];
    if (p == null || !p.alive || !p.connected || p.isBot) return;
    p.lastInput = input;
  }

  void markDisconnected(String playerId) {
    final p = _players[playerId];
    if (p == null || !p.connected) return;
    p.connected = false;
    p.alive = false;
    p.hp = 0;
    _pendingEvents.add(CombatEvent(
      type: 'disconnect',
      x: p.x,
      y: p.y,
      actorName: p.name,
    ));
    if (_phase == GamePhase.playing || _phase == GamePhase.countdown) {
      _checkWinCondition(fromDisconnect: true);
    }
  }

  WorldSnapshot step(double dt) {
    _tick++;

    if (_phase == GamePhase.countdown) {
      _countdownSec -= dt;
      for (final p in _players.values) {
        if (!p.alive || p.isBot) continue;
        p.angle = p.lastInput.aimAngle;
        p.weapon = p.lastInput.weapon;
      }
      if (_countdownSec <= 0) {
        _countdownSec = 0;
        _phase = GamePhase.playing;
      }
      return _buildSnapshot();
    }

    if (_phase != GamePhase.playing) {
      return _buildSnapshot();
    }

    _elapsedTimeSec += dt;

    // 1. Update AI inputs for bots, then update all players
    for (final p in _players.values) {
      if (!p.alive || !p.connected) continue;
      if (p.isBot) {
        _updateBotAi(p, dt);
      }

      if (p.cooldown > 0) p.cooldown = math.max(0, p.cooldown - dt);
      if (p.postShotSlowTimer > 0) {
        p.postShotSlowTimer = math.max(0, p.postShotSlowTimer - dt);
      }
      if (p.revealTimer > 0) {
        p.revealTimer = math.max(0, p.revealTimer - dt);
      }

      final input = p.lastInput;
      p.angle = input.aimAngle;
      p.weapon = input.weapon;
      p.crouching = input.crouching;

      var speed = baseMoveSpeed;
      if (p.isBot) speed *= 0.84; // Fair tactical movement speed for AI
      if (p.crouching) speed *= crouchSpeedFactor;
      if (p.postShotSlowTimer > 0) {
        speed *= WeaponSpec.of(WeaponType.sniper).postShotSpeedFactor;
      }

      var mx = input.moveX;
      var my = input.moveY;
      final mag = math.sqrt(mx * mx + my * my);
      if (mag > 1.0) {
        mx /= mag;
        my /= mag;
      }

      if (mag > 0.05) {
        final nextX = p.x + mx * speed * dt;
        final nextY = p.y + my * speed * dt;
        final resolved = map.resolvePlayerPosition(nextX, nextY, playerRadius);
        p.x = resolved.$1;
        p.y = resolved.$2;
      }

      final inBush = map.isInsideHidingSpot(p.x, p.y);
      p.hidden = inBush && (p.crouching || mag < 0.2);

      if (input.firing && p.cooldown <= 0) {
        _performAttack(p);
      }
    }

    // 2. Advance projectiles & check hits
    _updateProjectiles(dt);

    // 3. Open-ended Last-Man-Standing win check
    _checkWinCondition();

    return _buildSnapshot();
  }

  /// Tactical AI soldier behavior: patrols map, respects LOS & stealth bushes, selects ideal weapon, strafes & engages.
  void _updateBotAi(_SimPlayer bot, double dt) {
    bot.aiDecisionTimer -= dt;
    if (bot.aiDecisionTimer <= 0) {
      bot.aiDecisionTimer = 0.7 + _rng.nextDouble() * 1.1;
      bot.aiStrafeDir = _rng.nextBool() ? 1.0 : -1.0;
      bot.aiAimJitter = (_rng.nextDouble() - 0.5) * 0.16; // Realistic imperfect aim
    }

    // Find closest visible enemy (respects LOS & stealth hiding in bushes!)
    _SimPlayer? target;
    double bestDist = double.infinity;

    for (final other in _players.values) {
      if (other.id == bot.id || !other.alive || !other.connected) continue;
      final dx = other.x - bot.x;
      final dy = other.y - bot.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > 660) continue;
      if (other.hidden && other.revealTimer <= 0 && dist > 115) continue;
      if (!map.hasLineOfSight(bot.x, bot.y, other.x, other.y)) continue;
      if (dist < bestDist) {
        bestDist = dist;
        target = other;
      }
    }

    if (target != null) {
      final dx = target.x - bot.x;
      final dy = target.y - bot.y;
      final desiredAngle = math.atan2(dy, dx) + bot.aiAimJitter;
      final turnStep = _normalizeAngle(desiredAngle - bot.angle);
      final newAngle = bot.angle + turnStep.clamp(-3.2 * dt, 3.2 * dt);

      WeaponType chosenWeapon;
      double mx = 0;
      double my = 0;
      bool crouch = false;

      if (bestDist < 72) {
        chosenWeapon = WeaponType.knife;
        mx = math.cos(desiredAngle);
        my = math.sin(desiredAngle);
      } else if (bestDist < 340) {
        chosenWeapon = WeaponType.pistol;
        // Strafe tactically around target
        final strafeAngle = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafeAngle) * 0.75 + math.cos(desiredAngle) * 0.25;
        my = math.sin(strafeAngle) * 0.75 + math.sin(desiredAngle) * 0.25;
      } else {
        chosenWeapon = WeaponType.sniper;
        crouch = true;
        final strafeAngle = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafeAngle) * 0.35;
        my = math.sin(strafeAngle) * 0.35;
      }

      // Fire when reasonably aimed at target
      final aimErr = _normalizeAngle(desiredAngle - newAngle).abs();
      final shouldFire = aimErr < 0.24 && _rng.nextDouble() < 0.55;

      bot.lastInput = PlayerInput(
        moveX: mx,
        moveY: my,
        aimAngle: newAngle,
        firing: shouldFire,
        weapon: chosenWeapon,
        crouching: crouch,
      );
      return;
    }

    // Patrol toward waypoint (seeking center, bushes, or flanks)
    final wdx = bot.aiWaypointX - bot.x;
    final wdy = bot.aiWaypointY - bot.y;
    final wDist = math.sqrt(wdx * wdx + wdy * wdy);
    if (wDist < 42 || bot.aiDecisionTimer < 0.05 && _rng.nextDouble() < 0.2) {
      _pickNewBotWaypoint(bot);
    }

    final moveAngle = math.atan2(wdy, wdx);
    final turnStep = _normalizeAngle(moveAngle - bot.angle);
    final newAngle = bot.angle + turnStep.clamp(-2.6 * dt, 2.6 * dt);

    bot.lastInput = PlayerInput(
      moveX: math.cos(moveAngle) * 0.82,
      moveY: math.sin(moveAngle) * 0.82,
      aimAngle: newAngle,
      firing: false,
      weapon: WeaponType.pistol,
      crouching: map.isInsideHidingSpot(bot.x, bot.y),
    );
  }

  void _pickNewBotWaypoint(_SimPlayer bot) {
    // Pick a navigable tactical spot (either near a bush or open lane)
    for (var tries = 0; tries < 8; tries++) {
      final wx = 80 + _rng.nextDouble() * (map.width - 160);
      final wy = 80 + _rng.nextDouble() * (map.height - 160);
      final resolved = map.resolvePlayerPosition(wx, wy, playerRadius + 4);
      if ((resolved.$1 - wx).abs() < 4 && (resolved.$2 - wy).abs() < 4) {
        bot.aiWaypointX = wx;
        bot.aiWaypointY = wy;
        return;
      }
    }
    bot.aiWaypointX = map.width * 0.5;
    bot.aiWaypointY = map.height * 0.5;
  }

  void _performAttack(_SimPlayer attacker) {
    final spec = WeaponSpec.of(attacker.weapon);
    attacker.cooldown = spec.cooldownSec;
    attacker.revealTimer = 0.85;

    if (spec.postShotSlowSec > 0) {
      attacker.postShotSlowTimer = spec.postShotSlowSec;
    }

    if (spec.isMelee) {
      _pendingEvents.add(CombatEvent(
        type: 'knife',
        x: attacker.x,
        y: attacker.y,
        angle: attacker.angle,
        actorName: attacker.name,
        weaponId: attacker.weapon.id,
      ));

      for (final target in _players.values) {
        if (target.id == attacker.id || !target.alive || !target.connected) {
          continue;
        }
        final dx = target.x - attacker.x;
        final dy = target.y - attacker.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > spec.range + playerRadius) continue;

        final angleToTarget = math.atan2(dy, dx);
        final diff = _normalizeAngle(angleToTarget - attacker.angle).abs();
        if (diff > spec.meleeHalfAngleRad) continue;

        if (!map.hasLineOfSight(attacker.x, attacker.y, target.x, target.y)) {
          continue;
        }

        _applyDamage(attacker, target, spec.damage, target.x, target.y);
      }
      return;
    }

    final muzzleDist = playerRadius + 6.0;
    final startX = attacker.x + math.cos(attacker.angle) * muzzleDist;
    final startY = attacker.y + math.sin(attacker.angle) * muzzleDist;

    _pendingEvents.add(CombatEvent(
      type: 'shot',
      x: startX,
      y: startY,
      angle: attacker.angle,
      actorName: attacker.name,
      weaponId: attacker.weapon.id,
    ));

    if (map.firstBulletObstacleHit(attacker.x, attacker.y, startX, startY) != null) {
      return;
    }

    _projectiles.add(_SimProjectile(
      id: _nextProjectileId++,
      ownerId: attacker.id,
      weapon: attacker.weapon,
      x: startX,
      y: startY,
      vx: math.cos(attacker.angle) * spec.projectileSpeed,
      vy: math.sin(attacker.angle) * spec.projectileSpeed,
      damage: spec.damage,
      remainingRange: spec.range,
    ));
  }

  void _updateProjectiles(double dt) {
    final toRemove = <_SimProjectile>[];

    for (final proj in _projectiles) {
      proj.prevX = proj.x;
      proj.prevY = proj.y;
      final stepX = proj.vx * dt;
      final stepY = proj.vy * dt;
      final stepDist = math.sqrt(stepX * stepX + stepY * stepY);
      final nextX = proj.x + stepX;
      final nextY = proj.y + stepY;

      final wallT = map.firstBulletObstacleHit(proj.prevX, proj.prevY, nextX, nextY);

      _SimPlayer? hitPlayer;
      double bestPlayerT = wallT ?? 1.01;

      for (final target in _players.values) {
        if (target.id == proj.ownerId || !target.alive || !target.connected) {
          continue;
        }
        final t = _segmentCircleHitT(
          proj.prevX,
          proj.prevY,
          nextX,
          nextY,
          target.x,
          target.y,
          playerRadius,
        );
        if (t != null && t < bestPlayerT) {
          bestPlayerT = t;
          hitPlayer = target;
        }
      }

      if (hitPlayer != null) {
        final hitX = proj.prevX + stepX * bestPlayerT;
        final hitY = proj.prevY + stepY * bestPlayerT;
        final attacker = _players[proj.ownerId];
        if (attacker != null) {
          _applyDamage(attacker, hitPlayer, proj.damage, hitX, hitY);
        }
        toRemove.add(proj);
        continue;
      }

      if (wallT != null) {
        toRemove.add(proj);
        continue;
      }

      proj.x = nextX;
      proj.y = nextY;
      proj.remainingRange -= stepDist;
      if (proj.remainingRange <= 0 ||
          proj.x < 0 ||
          proj.x > map.width ||
          proj.y < 0 ||
          proj.y > map.height) {
        toRemove.add(proj);
      }
    }

    for (final r in toRemove) {
      _projectiles.remove(r);
    }
  }

  void _applyDamage(
    _SimPlayer attacker,
    _SimPlayer target,
    double damage,
    double hitX,
    double hitY,
  ) {
    if (!target.alive) return;
    target.hp = math.max(0, target.hp - damage);
    target.revealTimer = 0.8;

    _pendingEvents.add(CombatEvent(
      type: 'hit',
      x: hitX,
      y: hitY,
      actorName: attacker.name,
      targetName: target.name,
    ));

    if (target.hp <= 0) {
      target.alive = false;
      attacker.kills += 1;
      _pendingEvents.add(CombatEvent(
        type: 'kill',
        x: target.x,
        y: target.y,
        actorName: attacker.name,
        targetName: target.name,
        weaponId: attacker.weapon.id,
      ));
    }
  }

  void _checkWinCondition({bool fromDisconnect = false}) {
    if (_phase == GamePhase.finished) return;

    final alivePlayers =
        _players.values.where((p) => p.alive && p.connected).toList();

    if (alivePlayers.length <= 1) {
      _phase = GamePhase.finished;
      final winner = alivePlayers.isNotEmpty ? alivePlayers.first : null;
      _result = MatchResult(
        winnerId: winner?.id,
        winnerName: winner?.name,
        reason: winner == null
            ? 'draw'
            : (fromDisconnect ? 'all_disconnected' : 'last_standing'),
        standings: _sortedStandings(),
      );
    }
  }

  List<PlayerSnapshot> _sortedStandings() {
    final list = _players.values.toList();
    list.sort((a, b) {
      if (a.alive != b.alive) return a.alive ? -1 : 1;
      final kCmp = b.kills.compareTo(a.kills);
      if (kCmp != 0) return kCmp;
      return b.hp.compareTo(a.hp);
    });
    return list.map((p) => p.toSnapshot()).toList();
  }

  WorldSnapshot _buildSnapshot() {
    final events = List<CombatEvent>.from(_pendingEvents);
    _pendingEvents.clear();
    return WorldSnapshot(
      tick: _tick,
      phase: _phase,
      countdownSec: _countdownSec,
      elapsedTimeSec: _elapsedTimeSec,
      players: _players.values.map((p) => p.toSnapshot()).toList(),
      projectiles: _projectiles.map((p) => p.toSnapshot()).toList(),
      events: events,
      result: _result,
    );
  }

  static double _normalizeAngle(double a) {
    while (a > math.pi) {
      a -= 2 * math.pi;
    }
    while (a < -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }

  static double? _segmentCircleHitT(
    double x1,
    double y1,
    double x2,
    double y2,
    double cx,
    double cy,
    double r,
  ) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final fx = x1 - cx;
    final fy = y1 - cy;

    final a = dx * dx + dy * dy;
    if (a < 1e-8) return null;
    final b = 2 * (fx * dx + fy * dy);
    final c = (fx * fx + fy * fy) - r * r;

    final disc = b * b - 4 * a * c;
    if (disc < 0) return null;

    final sqrtDisc = math.sqrt(disc);
    final t1 = (-b - sqrtDisc) / (2 * a);
    final t2 = (-b + sqrtDisc) / (2 * a);

    if (t1 >= 0 && t1 <= 1) return t1;
    if (t2 >= 0 && t2 <= 1) return 0.0;
    return null;
  }
}
