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
  double timeSinceLastShot = 1.0;
  int kills = 0;
  int score = 0;
  int streak = 0;
  PlayerInput lastInput = const PlayerInput();
  bool fireBuffered = false;

  // Tactical AI state (realistic human-like vision cone + reaction delay)
  double aiWaypointX = 1200;
  double aiWaypointY = 900;
  double aiStrafeDir = 1.0;
  double aiDecisionTimer = 0;
  double aiAimJitter = 0;
  double aiReactionTimer = 0;
  double aiPauseTimer = 0;
  String? aiAlertTargetId;
  double aiAlertTimer = 0;
  String outfitId;
  String headwearId;

  _SimPlayer({
    required this.id,
    required this.name,
    required this.colorIndex,
    required this.x,
    required this.y,
    required this.z,
    required this.angle,
    this.isBot = false,
    this.outfitId = 'desert_multicam',
    this.headwearId = 'fast_helmet',
  });

  double get eyeHeight => stance == PlayerStance.prone
      ? 8.5
      : (stance == PlayerStance.crouching ? 22.5 : 32.5);

  double get bodyHeight => stance == PlayerStance.prone
      ? 13.5
      : (stance == PlayerStance.crouching ? 29.5 : 39.5);

  PlayerSnapshot toSnapshot() => PlayerSnapshot(
        id: id,
        name: name,
        colorIndex: colorIndex,
        x: x,
        y: y,
        z: z,
        angle: angle,
        pitch: pitch,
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
        outfitId: outfitId,
        headwearId: headwearId,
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
/// - Massive 20,000x20,000 open world & enterable 3-story windowed stealth buildings
/// - True Anatomical 3D Ballistics (Head / Chest / Limb hitboxes, ZERO fake auto-aim, long-range drop!)
/// - Fair, balanced AI (1.1s+ acquisition delay, human aim dispersion, indoor window stealth)
/// - Endless open play (no time limit, respawns, pickups, scoring, pause, manual finish)
class GameSimulationEngine {
  static const double playerRadius = 17.5;
  static const double headHitRadius = 4.8;
  static const double torsoHitRadius = 7.8;
  static const double legHitRadius = 6.8;
  static const double baseMoveSpeed = 148.0; // Realistic athletic tactical jog
  static const double sprintFactor = 1.32; // Controlled tactical sprint (zero cartoon super-speed!)
  static const double crouchSpeedFactor = 0.56; // Quiet stealth crouch-walk
  static const double proneSpeedFactor = 0.30; // Realistic army low-crawl on ground
  static const double countdownDuration = 3.0;
  static const double pickupRadius = 38.0;

  final GameMap map;
  final MatchMode mode;
  final math.Random _rng = math.Random();

  int _tick = 0;
  int _nextTracerId = 1;
  GamePhase _phase = GamePhase.lobby;
  double _countdownSec = 0;
  double _elapsedTimeSec = 0;
  bool _paused = false;
  bool _trueBallistics = true; // True realism by default (ZERO fake magnetic auto-aim!)
  MatchResult? _result;

  final Map<String, _SimPlayer> _players = {};
  final List<_VisualTracer> _tracers = [];
  final List<_SimPickup> _pickups = [];
  final List<CombatEvent> _pendingEvents = [];

  GameSimulationEngine({
    required this.map,
    this.mode = MatchMode.endless,
    bool trueBallistics = true,
  }) : _trueBallistics = trueBallistics;

  GamePhase get phase => _phase;
  MatchResult? get result => _result;
  bool get isPaused => _paused;
  bool get trueBallistics => _trueBallistics;

  void setTrueBallistics(bool enabled) {
    _trueBallistics = enabled;
  }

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

  void updatePlayerAppearance(String playerId, {String? outfitId, String? headwearId}) {
    final p = _players[playerId];
    if (p == null) return;
    if (outfitId != null && outfitId.isNotEmpty) p.outfitId = outfitId;
    if (headwearId != null && headwearId.isNotEmpty) p.headwearId = headwearId;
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
        outfitId: p.outfitId,
        headwearId: p.headwearId,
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
    if (input.firing) {
      p.fireBuffered = true;
    }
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
      p.timeSinceLastShot = math.min(5.0, p.timeSinceLastShot + dt);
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
      // Realistic calm human tactical foot speed for AI soldiers (steady & aimable through sniper optics!)
      if (p.isBot) speed *= 0.66;
      if (p.boostTimer > 0) speed *= 1.18;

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
      final inBuilding = map.isInsideBuilding(p.x, p.y);
      p.hidden = inBuilding ||
          (inBushOrTrench && (p.stance != PlayerStance.standing || mag < 0.25)) ||
          (p.stance == PlayerStance.prone && mag < 0.35);

      for (final pk in _pickups) {
        if (!pk.active) continue;
        final dx = pk.x - p.x;
        final dy = pk.y - p.y;
        if (dx * dx + dy * dy <= pickupRadius * pickupRadius) {
          _collectPickup(p, pk);
        }
      }

      if ((input.firing || p.fireBuffered) && p.cooldown <= 0) {
        p.fireBuffered = false;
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

  /// Fair, Realistic Tactical AI:
  /// - Calm, steady human soldier pace (NO frantic arcade back-and-forth dashing!)
  /// - Plants feet to aim & fire steadily; pauses briefly at patrol waypoints to scan the horizon
  /// - Natural 120-degree forward vision cone + 1.10s-1.55s acquisition delay + indoor window stealth
  void _updateBotAi(_SimPlayer bot, double dt) {
    bot.aiDecisionTimer -= dt;
    if (bot.aiDecisionTimer <= 0) {
      bot.aiDecisionTimer = 2.6 + _rng.nextDouble() * 1.8;
      bot.aiStrafeDir = _rng.nextBool() ? 1.0 : -1.0;
      bot.aiAimJitter = (_rng.nextDouble() - 0.5) * 0.30;
    }
    if (bot.aiPauseTimer > 0) {
      bot.aiPauseTimer = math.max(0, bot.aiPauseTimer - dt);
    }

    _SimPlayer? target;
    double bestDist = double.infinity;
    const double halfFovRad = 1.05; // ~120 deg natural human vision cone

    for (final other in _players.values) {
      if (other.id == bot.id || !other.alive || !other.connected) continue;
      final dx = other.x - bot.x;
      final dy = other.y - bot.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > 640) continue;

      // True Indoor / Window Stealth: enemies outside do NOT detect players hidden inside buildings/windows!
      final otherInside = map.isInsideBuilding(other.x, other.y);
      if (otherInside && dist > 95) continue;

      // Respect stealth hiding in bushes, trenches, and prone crawl
      if (other.hidden && other.revealTimer <= 0 && dist > 110) continue;

      // Forward vision cone check! Bots can't see behind their back unless recently alerted nearby
      final toOther = math.atan2(dy, dx);
      final angleDiff = _normalizeAngle(toOther - bot.angle).abs();
      final isAlertedToThis = bot.aiAlertTimer > 0 && bot.aiAlertTargetId == other.id;
      if (angleDiff > halfFovRad && !isAlertedToThis && dist > 64) {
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
      // Natural human acquisition pause (1.1s - 1.55s) when spotting a target so the player has a fair chance!
      if (bot.aiAlertTargetId != target.id) {
        bot.aiAlertTargetId = target.id;
        bot.aiReactionTimer = 1.10 + _rng.nextDouble() * 0.45;
      }
      bot.aiAlertTimer = 3.2;
      if (bot.aiReactionTimer > 0) {
        bot.aiReactionTimer = math.max(0, bot.aiReactionTimer - dt);
      }

      final dx = target.x - bot.x;
      final dy = target.y - bot.y;
      final desiredAngle = math.atan2(dy, dx) + bot.aiAimJitter;
      final dz = (target.z + target.bodyHeight * 0.60) - (bot.z + bot.eyeHeight);
      final desiredPitch = math.atan2(dz, math.max(10.0, bestDist)).clamp(-0.85, 0.75);

      // Realistic human turning speed (no instant 180-degree snap!)
      final turnStep = _normalizeAngle(desiredAngle - bot.angle);
      final newAngle = bot.angle + turnStep.clamp(-1.8 * dt, 1.8 * dt);

      final aimErr = _normalizeAngle(desiredAngle - newAngle).abs();
      final shouldFire =
          bot.aiReactionTimer <= 0 && aimErr < 0.20 && _rng.nextDouble() < 0.28;

      WeaponType chosenWeapon;
      double mx = 0;
      double my = 0;

      if (bestDist < 72) {
        chosenWeapon = WeaponType.knife;
        mx = math.cos(desiredAngle) * 0.55;
        my = math.sin(desiredAngle) * 0.55;
      } else if (bestDist < 190) {
        chosenWeapon = WeaponType.shotgun;
        // Steady tactical stance: plant feet when aiming/firing, slow controlled sidestep otherwise
        if (!shouldFire && bot.aiDecisionTimer > 1.8) {
          final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
          mx = math.cos(strafe) * 0.34;
          my = math.sin(strafe) * 0.34;
        }
      } else if (bestDist < 470) {
        chosenWeapon = bot.colorIndex % 2 == 0 ? WeaponType.assault : WeaponType.smg;
        // Real soldier behavior: hold steady while shooting, slow deliberate reposition between bursts!
        if (!shouldFire && bot.aiDecisionTimer > 2.2) {
          final strafe = desiredAngle + (math.pi / 2) * bot.aiStrafeDir;
          mx = math.cos(strafe) * 0.32;
          my = math.sin(strafe) * 0.32;
        }
      } else {
        chosenWeapon = WeaponType.assault;
        if (!shouldFire && bot.aiDecisionTimer > 2.0) {
          mx = math.cos(desiredAngle) * 0.35;
          my = math.sin(desiredAngle) * 0.35;
        }
      }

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

    // Calm, natural military patrol: steady walk -> brief horizon scan pause -> next waypoint!
    final wdx = bot.aiWaypointX - bot.x;
    final wdy = bot.aiWaypointY - bot.y;
    final wDist = math.sqrt(wdx * wdx + wdy * wdy);
    if (wDist < 62) {
      if (bot.aiPauseTimer <= 0) {
        bot.aiPauseTimer = 1.8 + _rng.nextDouble() * 1.4; // Pause calmly & scan horizon!
        _pickNewBotWaypoint(bot);
      }
    }

    if (bot.aiPauseTimer > 0) {
      // Standing calmly on lookout scanning slowly left/right
      final scanAngle = bot.angle + math.sin(_elapsedTimeSec * 0.8 + bot.colorIndex) * 0.45 * dt;
      bot.lastInput = PlayerInput(
        moveX: 0,
        moveY: 0,
        aimAngle: scanAngle,
        aimPitch: 0,
        firing: false,
        weapon: WeaponType.assault,
        stance: PlayerStance.standing,
      );
      return;
    }

    final moveAngle = math.atan2(wdy, wdx);
    final turnStep = _normalizeAngle(moveAngle - bot.angle);
    final newAngle = bot.angle + turnStep.clamp(-1.8 * dt, 1.8 * dt);

    bot.lastInput = PlayerInput(
      moveX: math.cos(moveAngle) * 0.62,
      moveY: math.sin(moveAngle) * 0.62,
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
    // Patrol around the central compound, perimeter approaches & outer desert ridges across the 20,000x20,000 world!
    final marginX = map.width > 12000 ? 7800.0 : (map.width > 6000 ? 2200.0 : 150.0);
    final marginY = map.height > 12000 ? 7800.0 : (map.height > 4500 ? 1600.0 : 150.0);
    for (var tries = 0; tries < 8; tries++) {
      final wx = marginX + _rng.nextDouble() * (map.width - marginX * 2);
      final wy = marginY + _rng.nextDouble() * (map.height - marginY * 2);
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

  /// True Ballistics Aim Resolution:
  /// - When [_trueBallistics] is TRUE (default): ZERO magnetic aim-assist — bullets follow exact crosshair (rawYaw, rawPitch)!
  /// - When [_trueBallistics] is FALSE (optional light mobile assist): ultra-subtle 1.25 deg pull only when already aligned.
  (double yaw, double pitch) _resolvePrecisionAim(
    _SimPlayer attacker,
    double rawYaw,
    double rawPitch,
    double maxRange,
  ) {
    if (attacker.isBot || _trueBallistics) {
      return (rawYaw, rawPitch);
    }

    final eyeZ = attacker.z + attacker.eyeHeight;
    double bestYaw = rawYaw;
    double bestPitch = rawPitch;
    double bestScore = 0.022; // Ultra-tight ~1.25 deg optional mobile assist cone only

    for (final target in _players.values) {
      if (target.id == attacker.id || !target.alive || !target.connected) continue;
      final dx = target.x - attacker.x;
      final dy = target.y - attacker.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > maxRange || dist < 12) continue;

      final toYaw = math.atan2(dy, dx);
      final yawErr = _normalizeAngle(toYaw - rawYaw).abs();
      if (yawErr >= bestScore) continue;

      final targetChestZ = target.z + target.bodyHeight * 0.60;
      final toPitch = math.atan2(targetChestZ - eyeZ, dist);
      final pitchErr = (toPitch - rawPitch).abs();
      if (pitchErr > 0.06) continue;

      if (map.hasLineOfSight(
        attacker.x,
        attacker.y,
        target.x,
        target.y,
        z1: eyeZ,
        z2: targetChestZ,
      )) {
        bestScore = yawErr;
        bestYaw = rawYaw + _normalizeAngle(toYaw - rawYaw) * 0.45;
        bestPitch = rawPitch + (toPitch - rawPitch) * 0.45;
      }
    }
    return (bestYaw, bestPitch);
  }

  void _performAttack(_SimPlayer attacker) {
    final spec = WeaponSpec.of(attacker.weapon);
    final cdFactor = attacker.boostTimer > 0 ? 0.68 : 1.0;
    // Bots fire at a fair, measured human cadence (1.85x slower cooldown than human players)
    final botCadenceMult = attacker.isBot ? 1.85 : 1.0;
    attacker.cooldown = spec.cooldownSec * cdFactor * botCadenceMult;

    final shooterInsideBuilding = map.isInsideBuilding(attacker.x, attacker.y);
    // Shooting from inside a building window keeps your concealed sniper advantage!
    attacker.revealTimer = shooterInsideBuilding ? 0.0 : 0.75;

    if (spec.postShotSlowSec > 0) {
      attacker.postShotSlowTimer = spec.postShotSlowSec;
    }

    // Only alert nearby outdoor bots if shooter is in the open (NOT concealed inside a building window!)
    if (!spec.isMelee && !shooterInsideBuilding) {
      for (final other in _players.values) {
        if (!other.isBot || !other.alive || other.id == attacker.id) continue;
        final dxA = other.x - attacker.x;
        final dyA = other.y - attacker.y;
        final d = math.sqrt(dxA * dxA + dyA * dyA);
        if (d < 290) {
          other.aiAlertTargetId = attacker.id;
          other.aiAlertTimer = 3.0;
          if (other.aiReactionTimer <= 0) {
            other.aiReactionTimer = 0.75;
          }
        }
      }
    }

    if (spec.isMelee) {
      _pendingEvents.add(CombatEvent(
        type: 'knife',
        x: attacker.x,
        y: attacker.y,
        hitZ: attacker.z + attacker.eyeHeight - 4.0,
        angle: attacker.angle,
        actorId: attacker.id,
        actorName: attacker.name,
        weaponId: attacker.weapon.id,
      ));

      for (final target in _players.values) {
        if (target.id == attacker.id || !target.alive || !target.connected) continue;
        final dx = target.x - attacker.x;
        final dy = target.y - attacker.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > spec.range + torsoHitRadius) continue;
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
        final dmg = attacker.isBot ? spec.damage * 0.6 : spec.damage;
        _applyDamage(
          attacker,
          target,
          dmg,
          target.x,
          target.y,
          target.z + target.bodyHeight * 0.6,
          hitZone: 'chest',
          armorAbsorbFactor: 0.45,
        );
      }
      return;
    }

    // Exact 3D Eye-Origin Ballistic Ray matching Three.js camera look vector 1:1!
    final (aimYaw, aimPitch) =
        _resolvePrecisionAim(attacker, attacker.angle, attacker.pitch, spec.range);

    final startX = attacker.x;
    final startY = attacker.y;
    final startZ = attacker.z + attacker.eyeHeight;

    _pendingEvents.add(CombatEvent(
      type: 'shot',
      x: startX + math.cos(aimYaw) * 18.0,
      y: startY + math.sin(aimYaw) * 18.0,
      hitZ: startZ - 2.0,
      angle: aimYaw,
      actorId: attacker.id,
      actorName: attacker.name,
      weaponId: attacker.weapon.id,
    ));

    final wasFirstShot = attacker.timeSinceLastShot > 0.25;
    attacker.timeSinceLastShot = 0.0;

    final stanceSpreadMult = attacker.stance == PlayerStance.standing
        ? 0.72
        : (attacker.stance == PlayerStance.crouching ? 0.30 : 0.08);
    final isHumanScoped = !attacker.isBot && attacker.lastInput.scoped;
    final adsSpreadMult = isHumanScoped
        ? (attacker.weapon == WeaponType.sniper ? 0.0 : 0.10)
        : 1.0;
    final firstShotMult = (!attacker.isBot && wasFirstShot) ? 0.22 : 1.0;
    final effectiveSpreadMult = stanceSpreadMult * adsSpreadMult * firstShotMult;
    final count = spec.pellets;

    for (var i = 0; i < count; i++) {
      // Bots have realistic human firing dispersion; human ADS & first-shot stay razor-sharp on crosshair!
      final botExtraDispersion = attacker.isBot ? (_rng.nextDouble() - 0.5) * 0.16 : 0.0;
      final yawOffset = (count > 1
              ? ((i / (count - 1)) - 0.5) * spec.spreadRad + (_rng.nextDouble() - 0.5) * 0.018
              : (_rng.nextDouble() - 0.5) * spec.spreadRad * effectiveSpreadMult) +
          botExtraDispersion;
      final pitchOffset = (count > 1
              ? (_rng.nextDouble() - 0.5) * spec.spreadRad * 0.52
              : (_rng.nextDouble() - 0.5) * spec.spreadRad * effectiveSpreadMult * 0.65) +
          (attacker.isBot ? (_rng.nextDouble() - 0.5) * 0.06 : 0.0);

      final rayYaw = aimYaw + yawOffset;
      final rayPitch = (aimPitch + pitchOffset).clamp(-1.25, 1.15);

      // Exact 3D unit vector (matches Three.js camera.lookAt vector identically!)
      final cosP = math.cos(rayPitch);
      final dirX = math.cos(rayYaw) * cosP;
      final dirY = math.sin(rayYaw) * cosP;
      final dirZ = math.sin(rayPitch);

      final maxEndX = startX + dirX * spec.range;
      final maxEndY = startY + dirY * spec.range;
      final maxEndZ = startZ + dirZ * spec.range;

      // 1. Check 3D obstacle & terrain hill hit along the ray
      final wallT = map.firstBulletObstacleHit(
        startX,
        startY,
        maxEndX,
        maxEndY,
        z1: startZ,
        z2: maxEndZ,
      );

      // 2. Check closest alive enemy against TRUE ANATOMICAL 3D HITBOXES per stance!
      // Zones: Head (critical kill point, 2.2x, bypasses vest), Chest (1.0x, armored),
      // Stomach (0.90x, partial armor), Left/Right Arms (0.60x), Left/Right Legs (0.65x).
      _SimPlayer? hitTarget;
      double bestT = wallT ?? 1.01;
      String hitZone = 'chest';
      double zoneDmgMult = 1.0;
      double armorAbsorb = 0.65;

      double dropAt(double t) {
        if (!_trueBallistics || attacker.weapon != WeaponType.sniper) return 0.0;
        final hitDist = t * spec.range;
        if (hitDist <= 700.0) return 0.0;
        final over = hitDist - 700.0;
        return 0.0000055 * over * over;
      }

      for (final target in _players.values) {
        if (target.id == attacker.id || !target.alive || !target.connected) continue;

        final isProne = target.stance == PlayerStance.prone;
        final isCrouch = target.stance == PlayerStance.crouching;
        final fX = math.cos(target.angle);
        final fY = math.sin(target.angle);
        final rX = -fY;
        final rY = fX;

        void testCylinder({
          required double cx,
          required double cy,
          required double r,
          required double zMin,
          required double zMax,
          required String zone,
          required double dmgMult,
          required double armAbsorb,
        }) {
          final t = _segmentCircleHitT(startX, startY, maxEndX, maxEndY, cx, cy, r);
          if (t == null || t >= bestT) return;
          final rayZ = startZ + (maxEndZ - startZ) * t - dropAt(t);
          if (rayZ >= zMin && rayZ <= zMax) {
            bestT = t;
            hitTarget = target;
            hitZone = zone;
            zoneDmgMult = dmgMult;
            armorAbsorb = armAbsorb;
          }
        }

        // --- A) HEAD (True 3D Sphere Kill Point!) ---
        final headFwd = isProne ? 17.5 : (isCrouch ? 2.2 : 0.0);
        final headCenterX = target.x + fX * headFwd;
        final headCenterY = target.y + fY * headFwd;
        final headCenterZ = target.z + (isProne ? 9.5 : (isCrouch ? 25.5 : 34.8));
        final headR = isProne ? 5.0 : headHitRadius;

        final tHead = _segmentSphereHitT(
          startX,
          startY,
          startZ,
          maxEndX,
          maxEndY,
          maxEndZ,
          headCenterX,
          headCenterY,
          headCenterZ,
          headR,
          dropAt: dropAt,
        );
        if (tHead != null && tHead < bestT) {
          bestT = tHead;
          hitTarget = target;
          hitZone = 'head';
          zoneDmgMult = attacker.isBot ? 1.25 : 2.2;
          armorAbsorb = 0.0; // Headshots bypass torso armor plate!
        }

        // --- B) CHEST (Upper Vital Torso, protected by SAPI Armor Plate) ---
        final chestFwd = isProne ? 8.5 : (isCrouch ? 1.2 : 0.0);
        testCylinder(
          cx: target.x + fX * chestFwd,
          cy: target.y + fY * chestFwd,
          r: isProne ? 7.4 : torsoHitRadius,
          zMin: target.z + (isProne ? 2.0 : (isCrouch ? 14.5 : 20.5)),
          zMax: target.z + (isProne ? 11.2 : (isCrouch ? 21.5 : 30.5)),
          zone: 'chest',
          dmgMult: 1.0,
          armAbsorb: 0.65,
        );

        // --- C) STOMACH / PELVIS (Lower Torso, 0.90x dmg, lighter armor coverage) ---
        final stomFwd = isProne ? -0.5 : 0.0;
        testCylinder(
          cx: target.x + fX * stomFwd,
          cy: target.y + fY * stomFwd,
          r: isProne ? 7.0 : 7.2,
          zMin: target.z + (isProne ? 1.5 : (isCrouch ? 9.2 : 14.0)),
          zMax: target.z + (isProne ? 10.2 : (isCrouch ? 14.5 : 20.5)),
          zone: 'stomach',
          dmgMult: 0.90,
          armAbsorb: 0.45,
        );

        // --- D) LEFT & RIGHT ARMS (0.60x limb damage, unarmored) ---
        final armFwd = isProne ? 12.0 : (isCrouch ? 1.5 : 0.0);
        final armLat = isProne ? 7.6 : 8.0;
        final armZMin = target.z + (isProne ? 2.0 : (isCrouch ? 12.5 : 17.0));
        final armZMax = target.z + (isProne ? 9.8 : (isCrouch ? 22.0 : 29.5));
        for (final side in const [-1.0, 1.0]) {
          testCylinder(
            cx: target.x + fX * armFwd + rX * armLat * side,
            cy: target.y + fY * armFwd + rY * armLat * side,
            r: isProne ? 3.6 : 3.5,
            zMin: armZMin,
            zMax: armZMax,
            zone: 'arm',
            dmgMult: 0.60,
            armAbsorb: 0.0,
          );
        }

        // --- E) LEFT & RIGHT LEGS (0.65x limb damage, unarmored) ---
        final legFwd = isProne ? -11.5 : (isCrouch ? -1.0 : 0.0);
        final legLat = isProne ? 3.2 : (isCrouch ? 3.4 : 3.2);
        final legZMin = target.z + (isProne ? 0.0 : -0.5);
        final legZMax = target.z + (isProne ? 8.2 : (isCrouch ? 9.2 : 14.0));
        for (final side in const [-1.0, 1.0]) {
          testCylinder(
            cx: target.x + fX * legFwd + rX * legLat * side,
            cy: target.y + fY * legFwd + rY * legLat * side,
            r: isProne ? 4.4 : (isCrouch ? 4.2 : 4.0),
            zMin: legZMin,
            zMax: legZMax,
            zone: 'leg',
            dmgMult: 0.65,
            armAbsorb: 0.0,
          );
        }
      }

      final finalT = hitTarget != null ? bestT : (wallT ?? 1.0);
      final endX = startX + (maxEndX - startX) * finalT;
      final endY = startY + (maxEndY - startY) * finalT;
      final endZ = startZ + (maxEndZ - startZ) * finalT - dropAt(finalT);

      _tracers.add(_VisualTracer(
        id: _nextTracerId++,
        ownerId: attacker.id,
        weapon: attacker.weapon,
        startX: startX + dirX * 16.0,
        startY: startY + dirY * 16.0,
        endX: endX,
        endY: endY,
        z: (startZ + endZ) * 0.5,
      ));

      final targetHit = hitTarget;
      if (targetHit != null) {
        final baseDmg = attacker.isBot ? spec.damage * 0.55 : spec.damage;
        final finalDmg = baseDmg * zoneDmgMult;
        _applyDamage(
          attacker,
          targetHit,
          finalDmg,
          endX,
          endY,
          endZ,
          hitZone: hitZone,
          armorAbsorbFactor: armorAbsorb,
        );
      } else if (wallT != null && (i == 0 || i == count - 1)) {
        // Spawn dust / stone ricochet impact puff where bullet hits wall or sand!
        _pendingEvents.add(CombatEvent(
          type: 'impact',
          x: endX,
          y: endY,
          hitZ: endZ,
          angle: rayYaw,
          actorId: attacker.id,
          weaponId: attacker.weapon.id,
        ));
      }
    }
  }

  void _applyDamage(
    _SimPlayer attacker,
    _SimPlayer target,
    double damage,
    double hitX,
    double hitY,
    double hitZ, {
    required String hitZone,
    double armorAbsorbFactor = 0.65,
  }) {
    if (!target.alive) return;

    final isHeadshot = hitZone == 'head' && !attacker.isBot;

    // Taking damage alerts a bot to the shooter immediately!
    if (target.isBot) {
      target.aiAlertTargetId = attacker.id;
      target.aiAlertTimer = 5.0;
    }

    double remainingDmg = damage;
    if (target.armor > 0 && armorAbsorbFactor > 0) {
      final absorbed = math.min(target.armor, damage * armorAbsorbFactor);
      target.armor = math.max(0, target.armor - absorbed);
      remainingDmg = damage - absorbed;
    }

    target.hp = math.max(0, target.hp - remainingDmg);
    target.revealTimer = 0.9;

    // Angle FROM target TOWARD attacker (drives realistic directional hit-arc & stagger direction!)
    final fromAttackerAngle = math.atan2(attacker.y - target.y, attacker.x - target.x);
    final dealtInt = math.max(1, remainingDmg.round());

    _pendingEvents.add(CombatEvent(
      type: 'hit',
      x: hitX,
      y: hitY,
      hitZ: hitZ,
      angle: fromAttackerAngle,
      actorId: attacker.id,
      targetId: target.id,
      actorName: attacker.name,
      targetName: target.name,
      weaponId: isHeadshot ? 'headshot' : attacker.weapon.id,
      hitZone: hitZone,
      damage: dealtInt,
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
        hitZ: hitZ,
        angle: fromAttackerAngle,
        actorId: attacker.id,
        targetId: target.id,
        actorName: attacker.name,
        targetName: target.name,
        weaponId: isHeadshot ? 'headshot' : attacker.weapon.id,
        hitZone: hitZone,
        damage: dealtInt,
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

  /// True 3D ray-vs-sphere intersection (with ballistic gravity drop accounted for at hit distance).
  static double? _segmentSphereHitT(
    double x1,
    double y1,
    double z1,
    double x2,
    double y2,
    double z2,
    double cx,
    double cy,
    double cz,
    double r, {
    required double Function(double t) dropAt,
  }) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final dz = z2 - z1;
    final lenSq = dx * dx + dy * dy + dz * dz;
    if (lenSq < 1e-8) return null;

    // Estimate closest approach t along 3D segment to evaluate sniper drop cleanly
    final tApprox = (((cx - x1) * dx + (cy - y1) * dy + (cz - z1) * dz) / lenSq).clamp(0.0, 1.0);
    final drop = dropAt(tApprox);
    final effCz = cz + drop; // Equivalent to shifting ray down by drop

    final fx = x1 - cx;
    final fy = y1 - cy;
    final fz = z1 - effCz;

    final b = 2 * (fx * dx + fy * dy + fz * dz);
    final c = (fx * fx + fy * fy + fz * fz) - r * r;
    final disc = b * b - 4 * lenSq * c;
    if (disc < 0) return null;

    final sqrtDisc = math.sqrt(disc);
    final t1 = (-b - sqrtDisc) / (2 * lenSq);
    final t2 = (-b + sqrtDisc) / (2 * lenSq);

    if (t1 >= 0 && t1 <= 1) return t1;
    if (t2 >= 0 && t2 <= 1) return 0.0;
    return null;
  }
}
