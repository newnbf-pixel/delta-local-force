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
  double z;
  double angle;
  double hp = 100;
  double armor = 25;
  bool alive = true;
  bool connected = true;
  PlayerStance stance = PlayerStance.standing;
  bool sprinting = false;
  bool hidden = false;
  double revealTimer = 0;
  double boostTimer = 0;
  double respawnTimer = 0;
  WeaponType weapon = WeaponType.assault;
  double cooldown = 0;
  double postShotSlowTimer = 0;
  int kills = 0;
  int score = 0;
  int streak = 0;
  PlayerInput lastInput = const PlayerInput();

  // Tactical AI state
  double aiWaypointX = 1200;
  double aiWaypointY = 900;
  double aiStrafeDir = 1.0;
  double aiDecisionTimer = 0;
  double aiAimJitter = 0;

  _SimPlayer({
    required this.id,
    required this.name,
    required this.colorIndex,
    required this.x,
    required this.y,
    required this.z,
    required this.angle,
    this.isBot = false,
  });

  PlayerSnapshot toSnapshot() => PlayerSnapshot(
        id: id,
        name: name,
        colorIndex: colorIndex,
        x: x,
        y: y,
        z: z,
        angle: angle,
        hp: hp,
        armor: armor,
        alive: alive,
        connected: connected,
        stance: stance,
        sprinting: sprinting,
        hidden: hidden,
        revealed: revealTimer > 0,
        boosted: boostTimer > 0,
        weapon: weapon,
        cooldownRemaining: cooldown,
        respawnSec: respawnTimer,
        kills: kills,
        score: score,
        streak: streak,
      );
}

class _SimProjectile {
  final int id;
  final String ownerId;
  final WeaponType weapon;
  double x;
  double y;
  double z;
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
    required this.z,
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
        z: z,
        prevX: prevX,
        prevY: prevY,
      );
}

class _SimPickup {
  final int id;
  final String type; // gold, medkit, armor, boost
  final double x;
  final double y;
  bool active = true;
  double respawnTimer = 0;

  _SimPickup({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
  });

  PickupSnapshot toSnapshot() => PickupSnapshot(
        id: id,
        type: type,
        x: x,
        y: y,
      );
}

/// Authoritative game simulation engine running on Host / Solo local instance.
/// Supports Endless Open Play (no time limit, respawns, score & rewards, Pause, manual End)
/// AND classic Last-Man-Standing mode.
class GameSimulationEngine {
  static const double playerRadius = 17.5;
  static const double bulletHitRadius = 22.0; // Generous crisp FPS hit registration
  static const double baseMoveSpeed = 205.0;
  static const double sprintFactor = 1.32;
  static const double crouchSpeedFactor = 0.65;
  static const double proneSpeedFactor = 0.36;
  static const double countdownDuration = 3.0;
  static const double pickupRadius = 34.0;

  final GameMap map;
  final MatchMode mode;
  final math.Random _rng = math.Random();

  int _tick = 0;
  int _nextProjectileId = 1;
  GamePhase _phase = GamePhase.lobby;
  double _countdownSec = 0;
  double _elapsedTimeSec = 0;
  bool _paused = false;
  MatchResult? _result;

  final Map<String, _SimPlayer> _players = {};
  final List<_SimProjectile> _projectiles = [];
  final List<_SimPickup> _pickups = [];
  final List<CombatEvent> _pendingEvents = [];

  GameSimulationEngine({
    required this.map,
    this.mode = MatchMode.endless,
  });

  GamePhase get phase => _phase;
  MatchResult? get result => _result;
  bool get isPaused => _paused;

  void setPaused(bool value) {
    if (_phase == GamePhase.playing) {
      _paused = value;
    }
  }

  /// Allows the Host / Solo player to end their endless session whenever THEY choose!
  WorldSnapshot finishMatchNow() {
    if (_phase == GamePhase.finished) return _buildSnapshot();
    _paused = false;
    _phase = GamePhase.finished;
    final standings = _sortedStandings();
    final winner = standings.isNotEmpty ? standings.first : null;
    _result = MatchResult(
      winnerId: winner?.id,
      winnerName: winner?.name,
      reason: 'manual_finish',
      standings: standings,
    );
    return _buildSnapshot();
  }

  void startMatch(List<LobbyPlayer> lobbyPlayers) {
    _tick = 0;
    _nextProjectileId = 1;
    _projectiles.clear();
    _pendingEvents.clear();
    _players.clear();
    _pickups.clear();
    _result = null;
    _paused = false;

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
        z: map.surfaceHeight(sp.x, sp.y),
        angle: sp.facingAngle,
        isBot: isBot,
      );
      if (isBot) {
        _pickNewBotWaypoint(simP);
      }
      _players[p.id] = simP;
    }

    // Spawn all tactical rewards & pickups across the map
    for (var i = 0; i < map.pickupSpawns.length; i++) {
      final ps = map.pickupSpawns[i];
      _pickups.add(_SimPickup(
        id: i + 1,
        type: ps.preferredType,
        x: ps.x,
        y: ps.y,
      ));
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

    if (_paused) {
      return _buildSnapshot();
    }

    if (_phase == GamePhase.countdown) {
      _countdownSec -= dt;
      for (final p in _players.values) {
        if (!p.alive || p.isBot) continue;
        p.angle = p.lastInput.aimAngle;
        p.weapon = p.lastInput.weapon;
        p.stance = p.lastInput.stance;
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

    // 1. Update pickups respawn timers
    for (final pk in _pickups) {
      if (!pk.active) {
        pk.respawnTimer -= dt;
        if (pk.respawnTimer <= 0) {
          pk.active = true;
        }
      }
    }

    // 2. Update players (including Endless Mode automatic respawns!)
    for (final p in _players.values) {
      if (!p.connected) continue;

      if (!p.alive) {
        if (mode == MatchMode.endless) {
          p.respawnTimer -= dt;
          if (p.respawnTimer <= 0) {
            _respawnPlayer(p);
          }
        }
        continue;
      }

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
      if (p.boostTimer > 0) {
        p.boostTimer = math.max(0, p.boostTimer - dt);
      }

      final input = p.lastInput;
      p.angle = input.aimAngle;
      p.weapon = input.weapon;
      p.stance = input.stance;

      final wSpec = WeaponSpec.of(p.weapon);
      var speed = baseMoveSpeed * wSpec.moveSpeedBonus;
      if (p.isBot) speed *= 0.82;
      if (p.boostTimer > 0) speed *= 1.22;

      var mx = input.moveX;
      var my = input.moveY;
      final mag = math.sqrt(mx * mx + my * my);
      if (mag > 1.0) {
        mx /= mag;
        my /= mag;
      }

      // Sprint only applies when standing & actively moving
      final isSprinting =
          input.sprinting && p.stance == PlayerStance.standing && mag > 0.72 && !input.firing;
      p.sprinting = isSprinting;

      if (p.stance == PlayerStance.crouching) {
        speed *= crouchSpeedFactor;
      } else if (p.stance == PlayerStance.prone) {
        speed *= proneSpeedFactor;
      } else if (isSprinting) {
        speed *= sprintFactor;
      }

      if (p.postShotSlowTimer > 0) {
        speed *= wSpec.postShotSpeedFactor;
      }

      if (mag > 0.05) {
        final nextX = p.x + mx * speed * dt;
        final nextY = p.y + my * speed * dt;
        final resolved = map.resolvePlayerPosition(nextX, nextY, playerRadius);
        p.x = resolved.$1;
        p.y = resolved.$2;
      }
      p.z = map.surfaceHeight(p.x, p.y);

      final inBushOrTrench = map.isInsideHidingSpot(p.x, p.y);
      p.hidden = (inBushOrTrench && (p.stance != PlayerStance.standing || mag < 0.2)) ||
          (p.stance == PlayerStance.prone && mag < 0.15);

      // Collect nearby active pickups / rewards
      for (final pk in _pickups) {
        if (!pk.active) continue;
        final dx = pk.x - p.x;
        final dy = pk.y - p.y;
        if (dx * dx + dy * dy <= pickupRadius * pickupRadius) {
          _collectPickup(p, pk);
        }
      }

      if (input.firing && p.cooldown <= 0) {
        _performAttack(p);
      }
    }

    // 3. Advance projectiles & check hits
    _updateProjectiles(dt);

    // 4. Win check (only ends automatically in lastStanding mode or if all others disconnected!)
    _checkWinCondition();

    return _buildSnapshot();
  }

  void _respawnPlayer(_SimPlayer p) {
    // Pick the spawn point farthest from alive opponents
    SpawnPoint best = map.spawns.first;
    double bestMinDist = -1;
    for (final sp in map.spawns) {
      double minDist = double.infinity;
      for (final other in _players.values) {
        if (other.id == p.id || !other.alive) continue;
        final d = math.sqrt(math.pow(sp.x - other.x, 2) + math.pow(sp.y - other.y, 2));
        if (d < minDist) minDist = d;
      }
      if (minDist > bestMinDist) {
        bestMinDist = minDist;
        best = sp;
      }
    }

    p.x = best.x;
    p.y = best.y;
    p.z = map.surfaceHeight(best.x, best.y);
    p.angle = best.facingAngle;
    p.hp = 100;
    p.armor = 25;
    p.alive = true;
    p.stance = PlayerStance.standing;
    p.streak = 0;
    p.respawnTimer = 0;
    p.cooldown = 0.5;
    if (p.isBot) _pickNewBotWaypoint(p);
  }

  void _collectPickup(_SimPlayer p, _SimPickup pk) {
    pk.active = false;
    pk.respawnTimer = 18.0;

    int pts = 0;
    switch (pk.type) {
      case 'gold':
        pts = 100;
        break;
      case 'medkit':
        p.hp = math.min(100, p.hp + 45);
        pts = 25;
        break;
      case 'armor':
        p.armor = math.min(100, p.armor + 50);
        pts = 35;
        break;
      case 'boost':
        p.boostTimer = 12.0;
        pts = 50;
        break;
    }
    p.score += pts;

    _pendingEvents.add(CombatEvent(
      type: 'pickup',
      x: pk.x,
      y: pk.y,
      actorName: p.name,
      weaponId: pk.type,
      points: pts,
    ));
  }

  void _updateBotAi(_SimPlayer bot, double dt) {
    bot.aiDecisionTimer -= dt;
    if (bot.aiDecisionTimer <= 0) {
      bot.aiDecisionTimer = 0.75 + _rng.nextDouble() * 1.2;
      bot.aiStrafeDir = _rng.nextBool() ? 1.0 : -1.0;
      bot.aiAimJitter = (_rng.nextDouble() - 0.5) * 0.16;
    }

    _SimPlayer? target;
    double bestDist = double.infinity;

    for (final other in _players.values) {
      if (other.id == bot.id || !other.alive || !other.connected) continue;
      final dx = other.x - bot.x;
      final dy = other.y - bot.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > 780) continue;
      if (other.hidden && other.revealTimer <= 0 && dist > 120) continue;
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
      final newAngle = bot.angle + turnStep.clamp(-3.3 * dt, 3.3 * dt);

      WeaponType chosenWeapon;
      double mx = 0;
      double my = 0;
      PlayerStance st = PlayerStance.standing;

      if (bestDist < 76) {
        chosenWeapon = WeaponType.knife;
        mx = math.cos(desiredAngle);
        my = math.sin(desiredAngle);
      } else if (bestDist < 200) {
        chosenWeapon = WeaponType.shotgun;
        final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafe) * 0.8;
        my = math.sin(strafe) * 0.8;
      } else if (bestDist < 420) {
        chosenWeapon = bot.colorIndex % 2 == 0 ? WeaponType.assault : WeaponType.smg;
        final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafe) * 0.72 + math.cos(desiredAngle) * 0.25;
        my = math.sin(strafe) * 0.72 + math.sin(desiredAngle) * 0.25;
      } else {
        chosenWeapon = WeaponType.sniper;
        st = PlayerStance.crouching;
        final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafe) * 0.32;
        my = math.sin(strafe) * 0.32;
      }

      final aimErr = _normalizeAngle(desiredAngle - newAngle).abs();
      final shouldFire = aimErr < 0.25 && _rng.nextDouble() < 0.52;

      bot.lastInput = PlayerInput(
        moveX: mx,
        moveY: my,
        aimAngle: newAngle,
        firing: shouldFire,
        weapon: chosenWeapon,
        stance: st,
      );
      return;
    }

    // If low HP, seek nearest active medkit/armor pickup!
    if (bot.hp < 55) {
      for (final pk in _pickups) {
        if (pk.active && (pk.type == 'medkit' || pk.type == 'armor')) {
          bot.aiWaypointX = pk.x;
          bot.aiWaypointY = pk.y;
          break;
        }
      }
    }

    final wdx = bot.aiWaypointX - bot.x;
    final wdy = bot.aiWaypointY - bot.y;
    final wDist = math.sqrt(wdx * wdx + wdy * wdy);
    if (wDist < 54 || (bot.aiDecisionTimer < 0.05 && _rng.nextDouble() < 0.2)) {
      _pickNewBotWaypoint(bot);
    }

    final moveAngle = math.atan2(wdy, wdx);
    final turnStep = _normalizeAngle(moveAngle - bot.angle);
    final newAngle = bot.angle + turnStep.clamp(-2.8 * dt, 2.8 * dt);

    bot.lastInput = PlayerInput(
      moveX: math.cos(moveAngle) * 0.85,
      moveY: math.sin(moveAngle) * 0.85,
      aimAngle: newAngle,
      firing: false,
      weapon: WeaponType.assault,
      stance: map.isInsideHidingSpot(bot.x, bot.y)
          ? PlayerStance.crouching
          : PlayerStance.standing,
    );
  }

  void _pickNewBotWaypoint(_SimPlayer bot) {
    // 40% chance to patrol toward an active reward pickup, 60% random open landmark
    if (_pickups.isNotEmpty && _rng.nextDouble() < 0.4) {
      final active = _pickups.where((p) => p.active).toList();
      if (active.isNotEmpty) {
        final pick = active[_rng.nextInt(active.length)];
        bot.aiWaypointX = pick.x;
        bot.aiWaypointY = pick.y;
        return;
      }
    }
    for (var tries = 0; tries < 8; tries++) {
      final wx = 120 + _rng.nextDouble() * (map.width - 240);
      final wy = 120 + _rng.nextDouble() * (map.height - 240);
      final resolved = map.resolvePlayerPosition(wx, wy, playerRadius + 6);
      if ((resolved.$1 - wx).abs() < 4 && (resolved.$2 - wy).abs() < 4) {
        bot.aiWaypointX = wx;
        bot.aiWaypointY = wy;
        return;
      }
    }
    bot.aiWaypointX = map.width * 0.5;
    bot.aiWaypointY = map.height * 0.5;
  }

  /// Subtle mobile FPS horizontal aim-assist (~2.6 deg) when human player aims directly near a visible target.
  double _applySmartAimAssist(_SimPlayer attacker, double rawAngle, double maxRange) {
    if (attacker.isBot) return rawAngle;
    double bestAngle = rawAngle;
    double bestErr = 0.048; // ~2.75 degrees cone
    for (final target in _players.values) {
      if (target.id == attacker.id || !target.alive || !target.connected) continue;
      final dx = target.x - attacker.x;
      final dy = target.y - attacker.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > maxRange || dist < 10) continue;
      final toTarget = math.atan2(dy, dx);
      final err = _normalizeAngle(toTarget - rawAngle).abs();
      if (err < bestErr && map.hasLineOfSight(attacker.x, attacker.y, target.x, target.y)) {
        bestErr = err;
        bestAngle = toTarget;
      }
    }
    return bestAngle;
  }

  void _performAttack(_SimPlayer attacker) {
    final spec = WeaponSpec.of(attacker.weapon);
    final cdFactor = attacker.boostTimer > 0 ? 0.68 : 1.0;
    attacker.cooldown = spec.cooldownSec * cdFactor;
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
        if (dist > spec.range + bulletHitRadius) continue;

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

    final assistedAngle = _applySmartAimAssist(attacker, attacker.angle, spec.range);
    final muzzleDist = playerRadius + 6.0;
    final startX = attacker.x + math.cos(assistedAngle) * muzzleDist;
    final startY = attacker.y + math.sin(assistedAngle) * muzzleDist;
    final muzzleZ = attacker.z + (attacker.stance == PlayerStance.prone ? 10 : (attacker.stance == PlayerStance.crouching ? 18 : 25));

    _pendingEvents.add(CombatEvent(
      type: 'shot',
      x: startX,
      y: startY,
      angle: assistedAngle,
      actorName: attacker.name,
      weaponId: attacker.weapon.id,
    ));

    if (map.firstBulletObstacleHit(attacker.x, attacker.y, startX, startY) != null) {
      return;
    }

    // Crouch & Prone tighten spread by 45% for tactical precision!
    final stanceSpreadMult = attacker.stance == PlayerStance.standing ? 1.0 : 0.55;
    final count = spec.pellets;

    for (var i = 0; i < count; i++) {
      final offset = count > 1
          ? ((i / (count - 1)) - 0.5) * spec.spreadRad + (_rng.nextDouble() - 0.5) * 0.03
          : (_rng.nextDouble() - 0.5) * spec.spreadRad * stanceSpreadMult;
      final shotAngle = assistedAngle + offset;

      _projectiles.add(_SimProjectile(
        id: _nextProjectileId++,
        ownerId: attacker.id,
        weapon: attacker.weapon,
        x: startX,
        y: startY,
        z: muzzleZ,
        vx: math.cos(shotAngle) * spec.projectileSpeed,
        vy: math.sin(shotAngle) * spec.projectileSpeed,
        damage: spec.damage,
        remainingRange: spec.range,
      ));
    }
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
          bulletHitRadius,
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
      proj.z = map.surfaceHeight(proj.x, proj.y) + 23;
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

    // Armor absorbs 65% of damage first!
    double remainingDmg = damage;
    if (target.armor > 0) {
      final absorbed = math.min(target.armor, damage * 0.65);
      target.armor = math.max(0, target.armor - absorbed);
      remainingDmg = damage - absorbed;
    }

    target.hp = math.max(0, target.hp - remainingDmg);
    target.revealTimer = 0.9;

    _pendingEvents.add(CombatEvent(
      type: 'hit',
      x: hitX,
      y: hitY,
      actorName: attacker.name,
      targetName: target.name,
    ));

    if (target.hp <= 0) {
      target.alive = false;
      target.streak = 0;
      target.respawnTimer = mode == MatchMode.endless ? 3.5 : 0;

      attacker.kills += 1;
      attacker.streak += 1;
      final killPoints = 150 + (attacker.streak - 1) * 30;
      attacker.score += killPoints;

      _pendingEvents.add(CombatEvent(
        type: 'kill',
        x: target.x,
        y: target.y,
        actorName: attacker.name,
        targetName: target.name,
        weaponId: attacker.weapon.id,
        points: killPoints,
      ));
    }
  }

  void _checkWinCondition({bool fromDisconnect = false}) {
    if (_phase == GamePhase.finished) return;

    final connectedPlayers = _players.values.where((p) => p.connected).toList();
    if (connectedPlayers.length <= 1) {
      _phase = GamePhase.finished;
      final winner = connectedPlayers.isNotEmpty ? connectedPlayers.first : null;
      _result = MatchResult(
        winnerId: winner?.id,
        winnerName: winner?.name,
        reason: winner == null ? 'draw' : 'all_disconnected',
        standings: _sortedStandings(),
      );
      return;
    }

    // In Endless mode, players respawn indefinitely until the user chooses to End Match!
    if (mode == MatchMode.endless) return;

    final alivePlayers = connectedPlayers.where((p) => p.alive).toList();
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
      if (mode == MatchMode.lastStanding && a.alive != b.alive) {
        return a.alive ? -1 : 1;
      }
      final scCmp = b.score.compareTo(a.score);
      if (scCmp != 0) return scCmp;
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
      paused: _paused,
      players: _players.values.map((p) => p.toSnapshot()).toList(),
      projectiles: _projectiles.map((p) => p.toSnapshot()).toList(),
      pickups: _pickups.where((pk) => pk.active).map((pk) => pk.toSnapshot()).toList(),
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
