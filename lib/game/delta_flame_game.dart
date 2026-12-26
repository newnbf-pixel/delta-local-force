import 'dart:async';
import 'dart:math' as math;

import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../models/game_models.dart';
import '../models/map_data.dart';
import '../models/weapon.dart';
import '../network/session_controller.dart';

class _VisualEffect {
  final String type; // shot, knife, hit, kill
  final double x;
  final double y;
  final double angle;
  final String? weaponId;
  double age = 0;
  final double duration;

  _VisualEffect({
    required this.type,
    required this.x,
    required this.y,
    required this.angle,
    this.weaponId,
    required this.duration,
  });
}

/// Top-down 2D Flame game renderer for Delta Local Force.
/// Renders the authoritative state from [SessionController] with interpolation,
/// Line of Sight occlusion, bush stealth fading, weapon effects, and radar.
class DeltaFlameGame extends FlameGame {
  final SessionController session;

  static const List<Color> squadColors = [
    Color(0xFF4CAF50), // Olive Green
    Color(0xFF2196F3), // Tactical Blue
    Color(0xFFFF9800), // Desert Amber
    Color(0xFFE91E63), // Crimson Pink
    Color(0xFF00BCD4), // Cyan
    Color(0xFF9C27B0), // Purple
    Color(0xFFFFEB3B), // Sand Yellow
    Color(0xFFFF5722), // Rust Orange
  ];

  final List<_VisualEffect> _effects = [];
  StreamSubscription<List<CombatEvent>>? _eventsSub;

  double _camX = 600;
  double _camY = 400;
  bool _camInitialized = false;

  DeltaFlameGame({required this.session});

  @override
  Color backgroundColor() => const Color(0xFF0E1310);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    _eventsSub = session.combatEventsStream.listen(_onCombatEvents);
  }

  void _onCombatEvents(List<CombatEvent> events) {
    for (final ev in events) {
      final duration = switch (ev.type) {
        'knife' => 0.22,
        'shot' => 0.12,
        'hit' => 0.20,
        'kill' => 0.45,
        _ => 0.15,
      };
      if (ev.type == 'shot' || ev.type == 'knife' || ev.type == 'hit' || ev.type == 'kill') {
        _effects.add(_VisualEffect(
          type: ev.type,
          x: ev.x,
          y: ev.y,
          angle: ev.angle,
          weaponId: ev.weaponId,
          duration: duration,
        ));
      }
    }
  }

  @override
  void onRemove() {
    _eventsSub?.cancel();
    _eventsSub = null;
    super.onRemove();
  }

  @override
  void update(double dt) {
    super.update(dt);

    for (final fx in _effects) {
      fx.age += dt;
    }
    _effects.removeWhere((fx) => fx.age >= fx.duration);

    final players = session.getInterpolatedPlayers();
    final local = _findCameraTarget(players);
    if (local != null) {
      if (!_camInitialized) {
        _camX = local.x;
        _camY = local.y;
        _camInitialized = true;
      } else {
        final smooth = (dt * 10.0).clamp(0.0, 1.0);
        _camX += (local.x - _camX) * smooth;
        _camY += (local.y - _camY) * smooth;
      }
    }
  }

  PlayerSnapshot? _findCameraTarget(List<PlayerSnapshot> players) {
    final localId = session.localPlayerId;
    PlayerSnapshot? local;
    for (final p in players) {
      if (p.id == localId) {
        local = p;
        break;
      }
    }
    if (local != null && local.alive) return local;
    // Spectate first alive player if eliminated.
    for (final p in players) {
      if (p.alive && p.connected) return p;
    }
    return local;
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);

    final map = session.currentMap;
    final players = session.getInterpolatedPlayers();
    final snap = session.latestSnapshot;
    final localId = session.localPlayerId;

    PlayerSnapshot? localPlayer;
    for (final p in players) {
      if (p.id == localId) {
        localPlayer = p;
        break;
      }
    }
    final isSpectating = localPlayer == null || !localPlayer.alive;

    // Responsive zoom so the tactical field of view works nicely on phones.
    final minSide = math.min(size.x, size.y);
    final zoom = (minSide / 520.0).clamp(0.75, 1.45);
    final viewW = size.x / zoom;
    final viewH = size.y / zoom;

    final clampedCamX = map.width > viewW
        ? _camX.clamp(viewW / 2, map.width - viewW / 2)
        : map.width / 2;
    final clampedCamY = map.height > viewH
        ? _camY.clamp(viewH / 2, map.height - viewH / 2)
        : map.height / 2;

    canvas.save();
    canvas.translate(size.x / 2, size.y / 2);
    canvas.scale(zoom, zoom);
    canvas.translate(-clampedCamX, -clampedCamY);

    // 1. Ground & Tactical Grid
    _renderGround(canvas, map);

    // 2. Solid Obstacles (walls, crates, rocks)
    for (final obs in map.obstacles) {
      if (obs.type != ObstacleType.bush) {
        _renderSolidObstacle(canvas, obs);
      }
    }

    // 3. Sniper laser sight for local player (stops at solid obstacles)
    if (localPlayer != null &&
        localPlayer.alive &&
        localPlayer.weapon == WeaponType.sniper) {
      _renderSniperLaser(canvas, map, localPlayer);
    }

    // 4. Visible Players (respecting Line of Sight and bush stealth!)
    final visibleEnemies = <PlayerSnapshot>[];
    for (final p in players) {
      if (!p.alive) continue;
      final isMe = p.id == localId;

      double alpha = 1.0;
      if (!isMe && !isSpectating) {
        // Line of Sight check against solid walls/crates/rocks.
        if (!map.hasLineOfSight(localPlayer.x, localPlayer.y, p.x, p.y)) {
          continue;
        }
        // Bush stealth visibility reduction.
        if (p.hidden && !p.revealed) {
          final dx = p.x - localPlayer.x;
          final dy = p.y - localPlayer.y;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist > 115) {
            continue; // Completely hidden in foliage at medium/long range!
          }
          alpha = ((115 - dist) / 55.0).clamp(0.18, 0.75);
        }
        visibleEnemies.add(p);
      } else if (!isMe && isSpectating) {
        visibleEnemies.add(p);
      } else if (isMe && p.hidden) {
        alpha = 0.72; // Subtle visual cue that local player is concealed.
      }

      _renderPlayer(canvas, p, isMe: isMe, alpha: alpha);
    }

    // 5. Projectiles & Tracers
    if (snap != null) {
      for (final proj in snap.projectiles) {
        _renderProjectile(canvas, proj);
      }
    }

    // 6. Combat Visual Effects (muzzle flash, knife slash, hits, eliminations)
    for (final fx in _effects) {
      _renderEffect(canvas, fx);
    }

    // 7. Bushes / Hiding Spots rendered on top of players so players tuck inside!
    for (final obs in map.obstacles) {
      if (obs.type == ObstacleType.bush) {
        _renderBush(canvas, obs, localPlayer);
      }
    }

    canvas.restore();

    // 8. Corner Tactical Mini-Map (screen space)
    _renderMiniMap(canvas, map, localPlayer, visibleEnemies);
  }

  void _renderGround(Canvas canvas, GameMap map) {
    final bgPaint = Paint()..color = Color(map.groundColorHex);
    canvas.drawRect(Rect.fromLTWH(0, 0, map.width, map.height), bgPaint);

    final gridPaint = Paint()
      ..color = Color(map.gridColorHex)
      ..strokeWidth = 1.0;

    const gridStep = 60.0;
    for (double x = 0; x <= map.width; x += gridStep) {
      canvas.drawLine(Offset(x, 0), Offset(x, map.height), gridPaint);
    }
    for (double y = 0; y <= map.height; y += gridStep) {
      canvas.drawLine(Offset(0, y), Offset(map.width, y), gridPaint);
    }
  }

  void _renderSolidObstacle(Canvas canvas, MapObstacle obs) {
    final rect = Rect.fromLTWH(obs.x, obs.y, obs.width, obs.height);
    final shadowRect = rect.shift(const Offset(4, 5));
    canvas.drawRRect(
      RRect.fromRectAndRadius(shadowRect, const Radius.circular(4)),
      Paint()..color = const Color(0x55000000),
    );

    switch (obs.type) {
      case ObstacleType.wall:
        canvas.drawRect(rect, Paint()..color = const Color(0xFF5D645E));
        canvas.drawRect(
          rect.deflate(2),
          Paint()
            ..color = const Color(0xFF7B837C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        break;

      case ObstacleType.crate:
        final rr = RRect.fromRectAndRadius(rect, const Radius.circular(4));
        canvas.drawRRect(rr, Paint()..color = const Color(0xFF7A5634));
        final borderPaint = Paint()
          ..color = const Color(0xFF4B321B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5;
        canvas.drawRRect(rr, borderPaint);
        canvas.drawLine(rect.topLeft, rect.bottomRight, borderPaint);
        canvas.drawLine(rect.topRight, rect.bottomLeft, borderPaint);
        break;

      case ObstacleType.rock:
        final rr = RRect.fromRectAndRadius(rect, const Radius.circular(18));
        canvas.drawRRect(rr, Paint()..color = const Color(0xFF6B6A64));
        canvas.drawRRect(
          rr.deflate(4),
          Paint()..color = const Color(0xFF817F78),
        );
        break;

      case ObstacleType.house:
        canvas.drawRect(rect, Paint()..color = const Color(0xFF9C8461));
        break;

      case ObstacleType.bush:
      case ObstacleType.trench:
      case ObstacleType.platform:
      case ObstacleType.ramp:
      case ObstacleType.signboard:
      case ObstacleType.tree:
      case ObstacleType.roof:
        break;
    }
  }

  void _renderBush(Canvas canvas, MapObstacle obs, PlayerSnapshot? local) {
    final rect = Rect.fromLTWH(obs.x, obs.y, obs.width, obs.height);
    final localInside = local != null && local.alive && obs.containsPoint(local.x, local.y);
    final opacity = localInside ? 0.52 : 0.84;

    final baseColor = const Color(0xFF284D24).withValues(alpha: opacity);
    final leafColor = const Color(0xFF3E7033).withValues(alpha: opacity);
    final highlightColor = const Color(0xFF568D46).withValues(alpha: opacity * 0.85);

    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(22));
    canvas.drawRRect(rr, Paint()..color = baseColor);

    // Draw organic foliage clusters inside the bush rect.
    final cx = obs.centerX;
    final cy = obs.centerY;
    final r = math.min(obs.width, obs.height) * 0.34;
    canvas.drawCircle(Offset(cx - r * 0.65, cy - r * 0.35), r, Paint()..color = leafColor);
    canvas.drawCircle(Offset(cx + r * 0.65, cy + r * 0.25), r * 0.95, Paint()..color = leafColor);
    canvas.drawCircle(Offset(cx + r * 0.15, cy - r * 0.4), r * 0.8, Paint()..color = highlightColor);
    canvas.drawCircle(Offset(cx - r * 0.2, cy + r * 0.35), r * 0.75, Paint()..color = highlightColor);

    // Subtle indicator border so players clearly recognize hiding zones.
    canvas.drawRRect(
      rr,
      Paint()
        ..color = localInside
            ? const Color(0xAA7BFF66)
            : const Color(0x447BFF66)
        ..style = PaintingStyle.stroke
        ..strokeWidth = localInside ? 2.0 : 1.2,
    );
  }

  void _renderSniperLaser(Canvas canvas, GameMap map, PlayerSnapshot player) {
    final maxDist = WeaponSpec.of(WeaponType.sniper).range;
    final endX = player.x + math.cos(player.angle) * maxDist;
    final endY = player.y + math.sin(player.angle) * maxDist;
    final hitT = map.firstBulletObstacleHit(player.x, player.y, endX, endY) ?? 1.0;

    final finalX = player.x + (endX - player.x) * hitT;
    final finalY = player.y + (endY - player.y) * hitT;

    canvas.drawLine(
      Offset(player.x, player.y),
      Offset(finalX, finalY),
      Paint()
        ..color = const Color(0x55FF3B3B)
        ..strokeWidth = 1.4,
    );
  }

  void _renderPlayer(
    Canvas canvas,
    PlayerSnapshot p, {
    required bool isMe,
    required double alpha,
  }) {
    final baseColor = squadColors[p.colorIndex % squadColors.length];
    final bodyRadius = p.crouching ? 14.5 : 17.0;

    canvas.save();
    canvas.translate(p.x, p.y);

    // Stealth ring for local hidden player
    if (isMe && p.hidden) {
      canvas.drawCircle(
        Offset.zero,
        bodyRadius + 6,
        Paint()
          ..color = const Color(0x8844FF66)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    // Drop shadow
    canvas.drawCircle(
      const Offset(2, 3),
      bodyRadius,
      Paint()..color = Color.fromRGBO(0, 0, 0, 0.35 * alpha),
    );

    canvas.save();
    canvas.rotate(p.angle);

    // Weapon silhouette
    switch (p.weapon) {
      case WeaponType.sniper:
        canvas.drawRect(
          Rect.fromLTWH(4, -2.5, 29, 5),
          Paint()..color = const Color(0xFF202522).withValues(alpha: alpha),
        );
        canvas.drawRect(
          Rect.fromLTWH(10, -4, 9, 2.5),
          Paint()..color = const Color(0xFFD9A441).withValues(alpha: alpha),
        );
        break;
      case WeaponType.assault:
      case WeaponType.smg:
      case WeaponType.shotgun:
        canvas.drawRect(
          Rect.fromLTWH(5, -2.8, 24, 5.6),
          Paint()..color = const Color(0xFF232829).withValues(alpha: alpha),
        );
        break;
      case WeaponType.pistol:
        canvas.drawRect(
          Rect.fromLTWH(6, -2.5, 17, 5),
          Paint()..color = const Color(0xFF2B3130).withValues(alpha: alpha),
        );
        break;
      case WeaponType.knife:
        final blade = Path()
          ..moveTo(10, -2)
          ..lineTo(25, 0)
          ..lineTo(10, 3)
          ..close();
        canvas.drawPath(
          blade,
          Paint()..color = const Color(0xFFDDE6E8).withValues(alpha: alpha),
        );
        break;
    }

    // Shoulders & tactical vest
    canvas.drawCircle(
      Offset.zero,
      bodyRadius,
      Paint()..color = baseColor.withValues(alpha: alpha),
    );
    canvas.drawCircle(
      Offset.zero,
      bodyRadius,
      Paint()
        ..color = (isMe ? Colors.white : Colors.black87).withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isMe ? 2.4 : 1.6,
    );

    // Helmet visor direction marker
    canvas.drawCircle(
      Offset(bodyRadius * 0.35, 0),
      bodyRadius * 0.38,
      Paint()..color = const Color(0xFF1A221D).withValues(alpha: alpha),
    );
    canvas.restore();

    // Health bar above player
    const barW = 38.0;
    const barH = 5.0;
    final barTop = -bodyRadius - 12;
    canvas.drawRect(
      Rect.fromLTWH(-barW / 2, barTop, barW, barH),
      Paint()..color = Color.fromRGBO(0, 0, 0, 0.65 * alpha),
    );
    final hpFrac = (p.hp / 100.0).clamp(0.0, 1.0);
    final hpColor = hpFrac > 0.5
        ? const Color(0xFF4CAF50)
        : (hpFrac > 0.25 ? const Color(0xFFFFB300) : const Color(0xFFE53935));
    canvas.drawRect(
      Rect.fromLTWH(-barW / 2, barTop, barW * hpFrac, barH),
      Paint()..color = hpColor.withValues(alpha: alpha),
    );

    // Player name tag
    final tp = TextPainter(
      text: TextSpan(
        text: p.name,
        style: TextStyle(
          color: Colors.white.withValues(alpha: alpha),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          shadows: const [Shadow(color: Colors.black, blurRadius: 3)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 96);
    tp.paint(canvas, Offset(-tp.width / 2, barTop - 15));

    canvas.restore();
  }

  void _renderProjectile(Canvas canvas, ProjectileSnapshot proj) {
    final isSniper = proj.weapon == WeaponType.sniper;
    final tracerPaint = Paint()
      ..color = isSniper ? const Color(0xFFFFF176) : const Color(0xFFFFB74D)
      ..strokeWidth = isSniper ? 3.2 : 2.2
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(proj.prevX, proj.prevY),
      Offset(proj.x, proj.y),
      tracerPaint,
    );
    canvas.drawCircle(
      Offset(proj.x, proj.y),
      isSniper ? 3.4 : 2.5,
      Paint()..color = Colors.white,
    );
  }

  void _renderEffect(Canvas canvas, _VisualEffect fx) {
    final t = (fx.age / fx.duration).clamp(0.0, 1.0);
    final inv = 1.0 - t;

    switch (fx.type) {
      case 'shot':
        final r = (fx.weaponId == 'sniper' ? 14.0 : 9.0) * inv;
        canvas.drawCircle(
          Offset(fx.x, fx.y),
          r,
          Paint()..color = Color.fromRGBO(255, 224, 130, 0.85 * inv),
        );
        break;

      case 'knife':
        final radius = 48.0 + 18.0 * t;
        final rect = Rect.fromCircle(center: Offset(fx.x, fx.y), radius: radius);
        canvas.drawArc(
          rect,
          fx.angle - 0.9,
          1.8,
          false,
          Paint()
            ..color = Color.fromRGBO(230, 245, 255, 0.9 * inv)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6.0 * inv
            ..strokeCap = StrokeCap.round,
        );
        break;

      case 'hit':
        canvas.drawCircle(
          Offset(fx.x, fx.y),
          14.0 * t + 4,
          Paint()
            ..color = Color.fromRGBO(255, 75, 75, 0.85 * inv)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.0 * inv,
        );
        break;

      case 'kill':
        canvas.drawCircle(
          Offset(fx.x, fx.y),
          28.0 * t + 8,
          Paint()
            ..color = Color.fromRGBO(255, 50, 50, 0.8 * inv)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.0 * inv,
        );
        break;
    }
  }

  void _renderMiniMap(
    Canvas canvas,
    GameMap map,
    PlayerSnapshot? local,
    List<PlayerSnapshot> visibleEnemies,
  ) {
    const miniW = 120.0;
    const miniH = 80.0;
    final left = size.x - miniW - 14;
    const top = 64.0;
    final sx = miniW / map.width;
    final sy = miniH / map.height;

    final frame = Rect.fromLTWH(left, top, miniW, miniH);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(8)),
      Paint()..color = const Color(0xAA0D1410),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(8)),
      Paint()
        ..color = const Color(0xFF4D6455)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    for (final obs in map.obstacles) {
      final r = Rect.fromLTWH(
        left + obs.x * sx,
        top + obs.y * sy,
        math.max(1.5, obs.width * sx),
        math.max(1.5, obs.height * sy),
      );
      canvas.drawRect(
        r,
        Paint()
          ..color = obs.isHidingSpot
              ? const Color(0x883F7D38)
              : const Color(0xAA88948B),
      );
    }

    for (final enemy in visibleEnemies) {
      canvas.drawCircle(
        Offset(left + enemy.x * sx, top + enemy.y * sy),
        3.0,
        Paint()..color = const Color(0xFFFF5252),
      );
    }

    if (local != null && local.alive) {
      canvas.drawCircle(
        Offset(left + local.x * sx, top + local.y * sy),
        3.6,
        Paint()..color = const Color(0xFF69F0AE),
      );
    }
  }
}
