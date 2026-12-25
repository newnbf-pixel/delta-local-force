import 'dart:math' as math;

import '../models/game_models.dart';
import '../models/map_data.dart';
import '../models/weapon.dart';

class _SimPlayer {
  final String id;
  String name;
  final int colorIndex;
  final bool isBot;
  double x;
  double y;
  double z;
  double angle;
  double pitch = 0;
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

  // Tactical AI state (realistic human-like vision cone + reaction delay)
  double aiWaypointX = 1200;
  double aiWaypointY = 900;
  double aiStrafeDir = 1.0;
  double aiDecisionTimer = 0;
  double aiAimJitter = 0;
  double aiReactionTimer = 0;
  String? aiAlertTargetId;
  double aiAlertTimer = 0;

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

  double get eyeHeight => stance == PlayerStance.prone
      ? 11.0
      : (stance == PlayerStance.crouching ? 21.0 : 32.0);

  double get bodyHeight => stance == PlayerStance.prone
      ? 14.0
      : (stance == PlayerStance.crouching ? 27.0 : 40.0);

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

class _VisualTracer {
  final int id;
  final String ownerId;
  final WeaponType weapon;
  final double startX;
  final double startY;
  final double endX;
  final double endY;
  final double z;
  double life = 0.08;

  _VisualTracer({
    required this.id,
    required this.ownerId,
    required this.weapon,
    required this.startX,
    required this.startY,
    required this.endX,
    required this.endY,
    required this.z,
  });

  ProjectileSnapshot toSnapshot() => ProjectileSnapshot(
        id: id,
        ownerId: ownerId,
        weapon: weapon,
        x: endX,
        y: endY,
        z: z,
        prevX: startX,
        prevY: startY,
      );
}

class _SimPickup {
  final int id;
  final String type;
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

/// Authoritative game simulation engine with:
/// - Enterable 2-story 3D elevation & staircase physics
/// - Instant precision 3D hitscan ballistics (razor-sharp mobile aiming + headshots!)
/// - Realistic AI vision cone (130 deg FOV, reaction delay, no psychic hiding!)
/// - Endless open play (no time limit, respawns, pickups, scoring, pause, manual finish)
class GameSimulationEngine {
  static const double playerRadius = 17.5;
  static const double bulletHitRadius = 25.0; // Crisp reliable mobile FPS hit registration
  static const double baseMoveSpeed = 205.0;
  static const double sprintFactor = 1.32;
  static const double crouchSpeedFactor = 0.65;
  static const double proneSpeedFactor = 0.36;
  static const double countdownDuration = 3.0;
  static const double pickupRadius = 36.0;

  final GameMap map;
  final MatchMode mode;
  final math.Random _rng = math.Random();

  int _tick = 0;
  int _nextTracerId = 1;
  GamePhase _phase = GamePhase.lobby;
  double _countdownSec = 0;
  double _elapsedTimeSec = 0;
  bool _paused = false;
  MatchResult? _result;

  final Map<String, _SimPlayer> _players = {};
  final List<_VisualTracer> _tracers = [];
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

  void renamePlayer(String playerId, String newName) {
    final cleaned = newName.trim();
    if (cleaned.isEmpty) return;
    final p = _players[playerId];
    if (p != null) {
      p.name = cleaned;
    }
  }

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
    _nextTracerId = 1;
    _tracers.clear();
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
      final startZ = map.terrainHeight(sp.x, sp.y);
      final simP = _SimPlayer(
        id: p.id,
        name: p.name,
        colorIndex: p.colorIndex,
        x: sp.x,
        y: sp.y,
        z: map.surfaceHeight(sp.x, sp.y, currentZ: startZ),
        angle: sp.facingAngle,
        isBot: isBot,
      );
      if (isBot) {
        _pickNewBotWaypoint(simP);
      }
      _players[p.id] = simP;
    }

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

    // Decay short-lived 3D visual tracers
    for (final tr in _tracers) {
      tr.life -= dt;
    }
    _tracers.removeWhere((tr) => tr.life <= 0);

    if (_phase == GamePhase.countdown) {
      _countdownSec -= dt;
      for (final p in _players.values) {
        if (!p.alive || p.isBot) continue;
        p.angle = p.lastInput.aimAngle;
        p.pitch = p.lastInput.aimPitch;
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

    for (final pk in _pickups) {
      if (!pk.active) {
        pk.respawnTimer -= dt;
        if (pk.respawnTimer <= 0) pk.active = true;
      }
    }

    for (final p in _players.values) {
      if (!p.connected) continue;

      if (!p.alive) {
        if (mode == MatchMode.endless) {
          p.respawnTimer -= dt;
          if (p.respawnTimer <= 0) _respawnPlayer(p);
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
      if (p.revealTimer > 0) p.revealTimer = math.max(0, p.revealTimer - dt);
      if (p.boostTimer > 0) p.boostTimer = math.max(0, p.boostTimer - dt);
      if (p.aiAlertTimer > 0) p.aiAlertTimer = math.max(0, p.aiAlertTimer - dt);

      final input = p.lastInput;
      p.angle = input.aimAngle;
      p.pitch = input.aimPitch;
      p.weapon = input.weapon;
      p.stance = input.stance;

      final wSpec = WeaponSpec.of(p.weapon);
      var speed = baseMoveSpeed * wSpec.moveSpeedBonus;
      if (p.isBot) speed *= 0.80;
      if (p.boostTimer > 0) speed *= 1.22;

      var mx = input.moveX;
      var my = input.moveY;
      final mag = math.sqrt(mx * mx + my * my);
      if (mag > 1.0) {
        mx /= mag;
        my /= mag;
      }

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
        final resolved = map.resolvePlayerPosition(
          nextX,
          nextY,
          playerRadius,
          playerZ: p.z,
        );
        p.x = resolved.$1;
        p.y = resolved.$2;
      }
      // Smooth multi-story surface tracking (stay on ground floor OR climb stairs to 2nd floor!)
      final targetZ = map.surfaceHeight(p.x, p.y, currentZ: p.z);
      p.z = targetZ;

      final inBushOrTrench = map.isInsideHidingSpot(p.x, p.y);
      p.hidden = (inBushOrTrench && (p.stance != PlayerStance.standing || mag < 0.2)) ||
          (p.stance == PlayerStance.prone && mag < 0.15);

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

    _checkWinCondition();

    return _buildSnapshot();
  }

  void _respawnPlayer(_SimPlayer p) {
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
    p.z = map.terrainHeight(best.x, best.y);
    p.angle = best.facingAngle;
    p.pitch = 0;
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

  /// Realistic Tactical AI:
  /// - Uses a natural 130-degree forward vision cone (NO psychic 360-degree sensing!)
  /// - Only reacts to targets behind them if alerted by nearby gunshots or taking damage
  /// - Does NOT automatically crouch/hide when spotting the player — fights boldly in the open!
  void _updateBotAi(_SimPlayer bot, double dt) {
    bot.aiDecisionTimer -= dt;
    if (bot.aiDecisionTimer <= 0) {
      bot.aiDecisionTimer = 0.8 + _rng.nextDouble() * 1.2;
      bot.aiStrafeDir = _rng.nextBool() ? 1.0 : -1.0;
      bot.aiAimJitter = (_rng.nextDouble() - 0.5) * 0.14;
    }

    _SimPlayer? target;
    double bestDist = double.infinity;
    const double halfFovRad = 1.13; // ~65 deg half-angle = 130 deg natural human vision cone

    for (final other in _players.values) {
      if (other.id == bot.id || !other.alive || !other.connected) continue;
      final dx = other.x - bot.x;
      final dy = other.y - bot.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > 720) continue;

      // Respect stealth hiding in bushes/prone/buildings
      if (other.hidden && other.revealTimer <= 0 && dist > 110) continue;

      // Forward vision cone check! Bots can't see behind their back unless recently alerted by gunfire/hit!
      final toOther = math.atan2(dy, dx);
      final angleDiff = _normalizeAngle(toOther - bot.angle).abs();
      final isAlertedToThis = bot.aiAlertTimer > 0 && bot.aiAlertTargetId == other.id;
      if (angleDiff > halfFovRad && !isAlertedToThis && dist > 68) {
        continue;
      }

      if (!map.hasLineOfSight(
        bot.x,
        bot.y,
        other.x,
        other.y,
        z1: bot.z + bot.eyeHeight,
        z2: other.z + other.eyeHeight,
      )) {
        continue;
      }

      if (dist < bestDist) {
        bestDist = dist;
        target = other;
      }
    }

    if (target != null) {
      // Natural human reaction pause (~0.4s) when first spotting a target
      if (bot.aiAlertTargetId != target.id) {
        bot.aiAlertTargetId = target.id;
        bot.aiReactionTimer = 0.42;
      }
      bot.aiAlertTimer = 4.0;
      if (bot.aiReactionTimer > 0) {
        bot.aiReactionTimer = math.max(0, bot.aiReactionTimer - dt);
      }

      final dx = target.x - bot.x;
      final dy = target.y - bot.y;
      final desiredAngle = math.atan2(dy, dx) + bot.aiAimJitter;
      final dz = (target.z + target.bodyHeight * 0.65) - (bot.z + bot.eyeHeight);
      final desiredPitch = math.atan2(dz, math.max(10.0, bestDist)).clamp(-0.5, 0.5);

      final turnStep = _normalizeAngle(desiredAngle - bot.angle);
      final newAngle = bot.angle + turnStep.clamp(-3.0 * dt, 3.0 * dt);

      WeaponType chosenWeapon;
      double mx = 0;
      double my = 0;

      if (bestDist < 74) {
        chosenWeapon = WeaponType.knife;
        mx = math.cos(desiredAngle);
        my = math.sin(desiredAngle);
      } else if (bestDist < 200) {
        chosenWeapon = WeaponType.shotgun;
        final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafe) * 0.8;
        my = math.sin(strafe) * 0.8;
      } else if (bestDist < 480) {
        chosenWeapon = bot.colorIndex % 2 == 0 ? WeaponType.assault : WeaponType.smg;
        final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafe) * 0.7 + math.cos(desiredAngle) * 0.25;
        my = math.sin(strafe) * 0.7 + math.sin(desiredAngle) * 0.25;
      } else {
        chosenWeapon = WeaponType.sniper;
        final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
        mx = math.cos(strafe) * 0.45;
        my = math.sin(strafe) * 0.45;
      }

      final aimErr = _normalizeAngle(desiredAngle - newAngle).abs();
      final shouldFire =
          bot.aiReactionTimer <= 0 && aimErr < 0.22 && _rng.nextDouble() < 0.45;

      // Stay standing and fighting boldly — NO automatic hiding!
      bot.lastInput = PlayerInput(
        moveX: mx,
        moveY: my,
        aimAngle: newAngle,
        aimPitch: desiredPitch,
        firing: shouldFire,
        weapon: chosenWeapon,
        stance: PlayerStance.standing,
      );
      return;
    }

    // Patrol open lanes, houses, and platforms naturally (standing!)
    final wdx = bot.aiWaypointX - bot.x;
    final wdy = bot.aiWaypointY - bot.y;
    final wDist = math.sqrt(wdx * wdx + wdy * wdy);
    if (wDist < 54 || (bot.aiDecisionTimer < 0.05 && _rng.nextDouble() < 0.22)) {
      _pickNewBotWaypoint(bot);
    }

    final moveAngle = math.atan2(wdy, wdx);
    final turnStep = _normalizeAngle(moveAngle - bot.angle);
    final newAngle = bot.angle + turnStep.clamp(-2.5 * dt, 2.5 * dt);

    bot.lastInput = PlayerInput(
      moveX: math.cos(moveAngle) * 0.85,
      moveY: math.sin(moveAngle) * 0.85,
      aimAngle: newAngle,
      aimPitch: 0,
      firing: false,
      weapon: WeaponType.assault,
      stance: PlayerStance.standing,
    );
  }

  void _pickNewBotWaypoint(_SimPlayer bot) {
    if (_pickups.isNotEmpty && _rng.nextDouble() < 0.35) {
      final active = _pickups.where((p) => p.active).toList();
      if (active.isNotEmpty) {
        final pick = active[_rng.nextInt(active.length)];
        bot.aiWaypointX = pick.x;
        bot.aiWaypointY = pick.y;
        return;
      }
    }
    for (var tries = 0; tries < 8; tries++) {
      final wx = 150 + _rng.nextDouble() * (map.width - 300);
      final wy = 150 + _rng.nextDouble() * (map.height - 300);
      final resolved = map.resolvePlayerPosition(wx, wy, playerRadius + 6, playerZ: bot.z);
      if ((resolved.$1 - wx).abs() < 4 && (resolved.$2 - wy).abs() < 4) {
        bot.aiWaypointX = wx;
        bot.aiWaypointY = wy;
        return;
      }
    }
    bot.aiWaypointX = map.width * 0.5;
    bot.aiWaypointY = map.height * 0.5;
  }

  /// Precision mobile FPS aim-assist (~4.8 deg) matching the red crosshair lock cone!
  (double yaw, double pitch, _SimPlayer? lockedTarget) _resolvePrecisionAim(
    _SimPlayer attacker,
    double rawYaw,
    double rawPitch,
    double maxRange,
  ) {
    if (attacker.isBot) return (rawYaw, rawPitch, null);

    final eyeZ = attacker.z + attacker.eyeHeight;
    _SimPlayer? bestTarget;
    double bestYaw = rawYaw;
    double bestPitch = rawPitch;
    double bestScore = 0.088; // ~5.0 deg horizontal cone matching screen-center crosshair lock

    for (final target in _players.values) {
      if (target.id == attacker.id || !target.alive || !target.connected) continue;
      final dx = target.x - attacker.x;
      final dy = target.y - attacker.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > maxRange || dist < 10) continue;

      final toYaw = math.atan2(dy, dx);
      final yawErr = _normalizeAngle(toYaw - rawYaw).abs();
      if (yawErr >= bestScore) continue;

      final targetChestZ = target.z + target.bodyHeight * 0.62;
      final toPitch = math.atan2(targetChestZ - eyeZ, dist);
      final pitchErr = (toPitch - rawPitch).abs();
      if (pitchErr > 0.24) continue; // Ensure player is roughly looking at the enemy's floor/elevation!

      if (map.hasLineOfSight(
        attacker.x,
        attacker.y,
        target.x,
        target.y,
        z1: eyeZ,
        z2: targetChestZ,
      )) {
        bestScore = yawErr;
        bestYaw = toYaw;
        bestPitch = toPitch;
        bestTarget = target;
      }
    }
    return (bestYaw, bestPitch, bestTarget);
  }

  void _performAttack(_SimPlayer attacker) {
    final spec = WeaponSpec.of(attacker.weapon);
    final cdFactor = attacker.boostTimer > 0 ? 0.68 : 1.0;
    attacker.cooldown = spec.cooldownSec * cdFactor;
    attacker.revealTimer = 0.9;

    if (spec.postShotSlowSec > 0) {
      attacker.postShotSlowTimer = spec.postShotSlowSec;
    }

    // Alert nearby bots within 380 units if a loud non-melee gunshot is fired
    if (!spec.isMelee) {
      for (final other in _players.values) {
        if (!other.isBot || !other.alive || other.id == attacker.id) continue;
        final dxA = other.x - attacker.x;
        final dyA = other.y - attacker.y;
        final d = math.sqrt(dxA * dxA + dyA * dyA);
        if (d < 380) {
          other.aiAlertTargetId = attacker.id;
          other.aiAlertTimer = 3.5;
        }
      }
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
        if (target.id == attacker.id || !target.alive || !target.connected) continue;
        final dx = target.x - attacker.x;
        final dy = target.y - attacker.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > spec.range + bulletHitRadius) continue;
        if ((target.z - attacker.z).abs() > 36) continue;

        final angleToTarget = math.atan2(dy, dx);
        if (_normalizeAngle(angleToTarget - attacker.angle).abs() > spec.meleeHalfAngleRad) {
          continue;
        }
        if (!map.hasLineOfSight(
          attacker.x,
          attacker.y,
          target.x,
          target.y,
          z1: attacker.z + attacker.eyeHeight,
          z2: target.z + target.bodyHeight * 0.6,
        )) {
          continue;
        }
        _applyDamage(attacker, target, spec.damage, target.x, target.y, isHeadshot: false);
      }
      return;
    }

    // Instant Precision 3D Raycast Ballistics!
    final (aimYaw, aimPitch, _) =
        _resolvePrecisionAim(attacker, attacker.angle, attacker.pitch, spec.range);

    final muzzleDist = playerRadius + 6.0;
    final startX = attacker.x + math.cos(aimYaw) * muzzleDist;
    final startY = attacker.y + math.sin(aimYaw) * muzzleDist;
    final startZ = attacker.z + attacker.eyeHeight - 4.0;

    _pendingEvents.add(CombatEvent(
      type: 'shot',
      x: startX,
      y: startY,
      angle: aimYaw,
      actorName: attacker.name,
      weaponId: attacker.weapon.id,
    ));

    final stanceSpreadMult = attacker.stance == PlayerStance.standing ? 0.65 : 0.30;
    final count = spec.pellets;

    for (var i = 0; i < count; i++) {
      final offset = count > 1
          ? ((i / (count - 1)) - 0.5) * spec.spreadRad + (_rng.nextDouble() - 0.5) * 0.025
          : (_rng.nextDouble() - 0.5) * spec.spreadRad * stanceSpreadMult;
      final rayYaw = aimYaw + offset;
      final maxEndX = startX + math.cos(rayYaw) * spec.range;
      final maxEndY = startY + math.sin(rayYaw) * spec.range;
      final maxEndZ = startZ + math.tan(aimPitch) * spec.range;

      // 1. Check 3D obstacle hit along the ray
      final wallT = map.firstBulletObstacleHit(
        startX,
        startY,
        maxEndX,
        maxEndY,
        z1: startZ,
        z2: maxEndZ,
      );

      // 2. Check closest alive enemy hit along the 3D ray before wallT
      _SimPlayer? hitTarget;
      double bestT = wallT ?? 1.01;
      bool isHeadshot = false;

      for (final target in _players.values) {
        if (target.id == attacker.id || !target.alive || !target.connected) continue;
        final t = _segmentCircleHitT(
          startX,
          startY,
          maxEndX,
          maxEndY,
          target.x,
          target.y,
          bulletHitRadius,
        );
        if (t == null || t >= bestT) continue;

        final rayZAtTarget = startZ + (maxEndZ - startZ) * t;
        final targetBottom = target.z - 8.0;
        final targetTop = target.z + target.bodyHeight + 10.0;
        if (rayZAtTarget >= targetBottom && rayZAtTarget <= targetTop) {
          bestT = t;
          hitTarget = target;
          isHeadshot = rayZAtTarget >= target.z + target.bodyHeight * 0.72;
        }
      }

      final finalT = hitTarget != null ? bestT : (wallT ?? 1.0);
      final endX = startX + (maxEndX - startX) * finalT;
      final endY = startY + (maxEndY - startY) * finalT;
      final endZ = startZ + (maxEndZ - startZ) * finalT;

      _tracers.add(_VisualTracer(
        id: _nextTracerId++,
        ownerId: attacker.id,
        weapon: attacker.weapon,
        startX: startX,
        startY: startY,
        endX: endX,
        endY: endY,
        z: (startZ + endZ) * 0.5,
      ));

      if (hitTarget != null) {
        final finalDmg = isHeadshot ? spec.damage * 1.45 : spec.damage;
        _applyDamage(attacker, hitTarget, finalDmg, endX, endY, isHeadshot: isHeadshot);
      }
    }
  }

  void _applyDamage(
    _SimPlayer attacker,
    _SimPlayer target,
    double damage,
    double hitX,
    double hitY, {
    required bool isHeadshot,
  }) {
    if (!target.alive) return;

    // Taking damage alerts a bot to the shooter immediately!
    if (target.isBot) {
      target.aiAlertTargetId = attacker.id;
      target.aiAlertTimer = 5.0;
    }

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
      weaponId: isHeadshot ? 'headshot' : attacker.weapon.id,
    ));

    if (target.hp <= 0) {
      target.alive = false;
      target.streak = 0;
      target.respawnTimer = mode == MatchMode.endless ? 3.5 : 0;

      attacker.kills += 1;
      attacker.streak += 1;
      final killPoints = 150 + (isHeadshot ? 50 : 0) + (attacker.streak - 1) * 30;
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
      projectiles: _tracers.map((t) => t.toSnapshot()).toList(),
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
