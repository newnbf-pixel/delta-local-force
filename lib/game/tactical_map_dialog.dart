import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/theme.dart';
import '../models/game_models.dart';
import '../models/map_data.dart';

/// Full-screen Interactive Tactical Map & Battle Plan Overlay:
/// - Shows expanded 2400x1800 environment: Houses, Trenches, Elevated Platforms & Ramps, Bushes, Rewards
/// - Tap anywhere to set a 3D Waypoint Sky Beacon right in the 3D world!
/// - Choose an active Battle Plan strategy badge!
class TacticalMapDialog extends StatefulWidget {
  final GameMap map;
  final List<PlayerSnapshot> players;
  final List<PickupSnapshot> pickups;
  final String? localPlayerId;
  final double localYaw;
  final Offset? currentWaypoint;
  final String activePlan;
  final void Function(Offset? waypoint) onWaypointChanged;
  final void Function(String plan) onPlanChanged;

  const TacticalMapDialog({
    super.key,
    required this.map,
    required this.players,
    required this.pickups,
    required this.localPlayerId,
    required this.localYaw,
    required this.currentWaypoint,
    required this.activePlan,
    required this.onWaypointChanged,
    required this.onPlanChanged,
  });

  @override
  State<TacticalMapDialog> createState() => _TacticalMapDialogState();
}

class _TacticalMapDialogState extends State<TacticalMapDialog> {
  late Offset? _waypoint = widget.currentWaypoint;
  late String _plan = widget.activePlan;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final plans = s.battlePlans;

    return Dialog(
      backgroundColor: DeltaTheme.surface,
      insetPadding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: DeltaTheme.sandAccent, width: 1.6),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.map, color: DeltaTheme.sandAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.mapAndPlanTitle,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                s.tapToSetWaypoint,
                style: const TextStyle(fontSize: 12, color: DeltaTheme.textSecondary),
              ),
              const SizedBox(height: 10),

              // Interactive Map Canvas (4:3 aspect matching 2400x1800)
              AspectRatio(
                aspectRatio: widget.map.width / widget.map.height,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return GestureDetector(
                      onTapDown: (details) {
                        final wx = (details.localPosition.dx / constraints.maxWidth)
                            .clamp(0.02, 0.98) *
                            widget.map.width;
                        final wy = (details.localPosition.dy / constraints.maxHeight)
                            .clamp(0.02, 0.98) *
                            widget.map.height;
                        final wp = Offset(wx, wy);
                        setState(() => _waypoint = wp);
                        widget.onWaypointChanged(wp);
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CustomPaint(
                          painter: _FullTacticalMapPainter(
                            map: widget.map,
                            players: widget.players,
                            pickups: widget.pickups,
                            localPlayerId: widget.localPlayerId,
                            localYaw: widget.localYaw,
                            waypoint: _waypoint,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 8),

              // Compact Map Legend
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  _LegendDot(color: const Color(0xFFD6B985), label: s.t('بيوت ومنشآت', 'Houses')),
                  _LegendDot(color: const Color(0xFF64B5F6), label: s.t('منصات وممرات', 'Platforms')),
                  _LegendDot(color: const Color(0xFF8D6E63), label: s.t('خنادق', 'Trenches')),
                  _LegendDot(color: const Color(0xFF4CAF50), label: s.t('شجيرات', 'Bushes')),
                  _LegendDot(color: const Color(0xFFFFD54F), label: s.t('جوائز / هدف', 'Rewards / Goal')),
                ],
              ),

              const SizedBox(height: 12),

              // Battle Plan Strategy Selector
              Text(
                s.battlePlanLabel,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: plans.map((p) {
                  final sel = _plan == p;
                  return ChoiceChip(
                    label: Text(p, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    selected: sel,
                    selectedColor: DeltaTheme.sandAccent,
                    labelStyle: TextStyle(color: sel ? Colors.black : DeltaTheme.textPrimary),
                    onSelected: (_) {
                      setState(() => _plan = p);
                      widget.onPlanChanged(p);
                    },
                  );
                }).toList(),
              ),

              const SizedBox(height: 10),
              Row(
                children: [
                  if (_waypoint != null)
                    TextButton.icon(
                      onPressed: () {
                        setState(() => _waypoint = null);
                        widget.onWaypointChanged(null);
                      },
                      icon: const Icon(Icons.clear, color: DeltaTheme.danger, size: 18),
                      label: Text(s.clearWaypoint, style: const TextStyle(color: DeltaTheme.danger)),
                    ),
                  const Spacer(),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(120, 42)),
                    child: Text(s.resumeBtn),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11, color: DeltaTheme.textSecondary)),
      ],
    );
  }
}

class _FullTacticalMapPainter extends CustomPainter {
  final GameMap map;
  final List<PlayerSnapshot> players;
  final List<PickupSnapshot> pickups;
  final String? localPlayerId;
  final double localYaw;
  final Offset? waypoint;

  _FullTacticalMapPainter({
    required this.map,
    required this.players,
    required this.pickups,
    required this.localPlayerId,
    required this.localYaw,
    required this.waypoint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / map.width;
    final sy = size.height / map.height;

    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF151E18));

    // Tactical grid
    final gridPaint = Paint()..color = const Color(0x22FFFFFF)..strokeWidth = 0.8;
    for (var i = 1; i < 8; i++) {
      canvas.drawLine(Offset(size.width * i / 8, 0), Offset(size.width * i / 8, size.height), gridPaint);
    }
    for (var i = 1; i < 6; i++) {
      canvas.drawLine(Offset(0, size.height * i / 6), Offset(size.width, size.height * i / 6), gridPaint);
    }

    // Obstacles
    for (final obs in map.obstacles) {
      final color = switch (obs.type) {
        ObstacleType.house => const Color(0xFFD6B985),
        ObstacleType.wall => const Color(0xFF8E9991),
        ObstacleType.crate => const Color(0xFFA87642),
        ObstacleType.rock => const Color(0xFF7B776F),
        ObstacleType.bush => const Color(0xAA43A047),
        ObstacleType.trench => const Color(0xCC6D4C41),
        ObstacleType.platform => const Color(0xCC4FC3F7),
        ObstacleType.ramp => const Color(0x9929B6F6),
        ObstacleType.signboard => const Color(0xFFFFD54F),
        ObstacleType.tree => const Color(0xCC2E7D32),
        ObstacleType.roof => const Color(0x44B0A084),
      };
      canvas.drawRect(
        Rect.fromLTWH(obs.x * sx, obs.y * sy, math.max(2, obs.width * sx), math.max(2, obs.height * sy)),
        Paint()..color = color,
      );
    }

    // Active Pickups / Rewards
    for (final pk in pickups) {
      final c = switch (pk.type) {
        'medkit' => const Color(0xFF4CAF50),
        'armor' => const Color(0xFF29B6F6),
        'boost' => const Color(0xFFFF7043),
        _ => const Color(0xFFFFD54F),
      };
      canvas.drawCircle(Offset(pk.x * sx, pk.y * sy), 4.0, Paint()..color = c);
    }

    // Players
    PlayerSnapshot? local;
    for (final p in players) {
      if (p.id == localPlayerId) {
        local = p;
        continue;
      }
      if (!p.alive) continue;
      canvas.drawCircle(Offset(p.x * sx, p.y * sy), 4.2, Paint()..color = const Color(0xFFFF5252));
    }

    if (local != null && local.alive) {
      final pt = Offset(local.x * sx, local.y * sy);
      // View cone
      final conePaint = Paint()
        ..color = const Color(0x8869F0AE)
        ..strokeWidth = 1.6;
      canvas.drawLine(pt, pt + Offset(math.cos(localYaw - 0.5) * 24, math.sin(localYaw - 0.5) * 24), conePaint);
      canvas.drawLine(pt, pt + Offset(math.cos(localYaw + 0.5) * 24, math.sin(localYaw + 0.5) * 24), conePaint);
      canvas.drawCircle(pt, 5.2, Paint()..color = const Color(0xFF69F0AE));
      canvas.drawCircle(
        pt,
        5.2,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // Battle Plan Waypoint Star Beacon
    if (waypoint != null) {
      final wp = Offset(waypoint!.dx * sx, waypoint!.dy * sy);
      if (local != null && local.alive) {
        canvas.drawLine(
          Offset(local.x * sx, local.y * sy),
          wp,
          Paint()
            ..color = const Color(0xAAFFD54F)
            ..strokeWidth = 1.6,
        );
      }
      canvas.drawCircle(
        wp,
        8,
        Paint()
          ..color = const Color(0xFFFFD54F)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      canvas.drawCircle(wp, 3.5, Paint()..color = const Color(0xFFFFD54F));
    }
  }

  @override
  bool shouldRepaint(covariant _FullTacticalMapPainter oldDelegate) => true;
}
