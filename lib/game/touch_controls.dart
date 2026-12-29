import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/theme.dart';
import '../models/game_models.dart';
import '../models/weapon.dart';

/// Virtual thumb joystick returning normalized offset in [-1, 1] and magnitude.
class VirtualJoystick extends StatefulWidget {
  final double size;
  final Color accentColor;
  final IconData centerIcon;
  final void Function(Offset delta, double magnitude) onChanged;
  final VoidCallback? onReleased;

  const VirtualJoystick({
    super.key,
    this.size = 128,
    required this.accentColor,
    required this.centerIcon,
    required this.onChanged,
    this.onReleased,
  });

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

class _VirtualJoystickState extends State<VirtualJoystick> {
  Offset _knob = Offset.zero;

  void _updateFromLocal(Offset localPosition) {
    final radius = widget.size / 2;
    final center = Offset(radius, radius);
    final raw = localPosition - center;
    final maxDist = radius * 0.72;
    final dist = raw.distance;
    final clamped = dist > maxDist ? raw * (maxDist / dist) : raw;

    setState(() => _knob = clamped);
    final norm = Offset(clamped.dx / maxDist, clamped.dy / maxDist);
    widget.onChanged(norm, (dist / maxDist).clamp(0.0, 1.0));
  }

  void _reset() {
    setState(() => _knob = Offset.zero);
    widget.onChanged(Offset.zero, 0);
    widget.onReleased?.call();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (d) => _updateFromLocal(d.localPosition),
      onPanUpdate: (d) => _updateFromLocal(d.localPosition),
      onPanEnd: (_) => _reset(),
      onPanCancel: _reset,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.34),
                border: Border.all(
                  color: widget.accentColor.withValues(alpha: 0.62),
                  width: 2,
                ),
              ),
            ),
            Transform.translate(
              offset: _knob,
              child: Container(
                width: widget.size * 0.42,
                height: widget.size * 0.42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.accentColor.withValues(alpha: 0.88),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: Icon(widget.centerIcon, color: Colors.black87, size: 22),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pro Mobile 3D FPS Controls:
/// - Left: 3-Stance Selector (Stand / Crouch / Prone) + Movement Joystick (push full forward = Sprint!)
/// - Center bottom: Compact 6-Weapon Quick Selector Strip (1-tap switch between M4, M24, MP5, M870, M9, Knife)
/// - Right: Scope/Red-Dot Sight button + Big Aim-While-Firing button (drag ON the fire button to keep tracking!)
class TacticalTouchControls extends StatelessWidget {
  final WeaponType activeWeapon;
  final double cooldownRemaining;
  final PlayerStance stance;
  final bool hidden;
  final bool scoped;
  final int sniperZoom;
  final void Function(Offset move, double mag) onMoveChanged;
  final void Function(bool pressed) onFireButtonChanged;
  final void Function(DragUpdateDetails details) onFireDragAim;
  final void Function(WeaponType weapon) onSelectWeapon;
  final void Function(PlayerStance stance) onSelectStance;
  final VoidCallback onToggleScope;
  final void Function(int zoom)? onSelectSniperZoom;

  const TacticalTouchControls({
    super.key,
    required this.activeWeapon,
    required this.cooldownRemaining,
    required this.stance,
    required this.hidden,
    required this.scoped,
    this.sniperZoom = 8,
    required this.onMoveChanged,
    required this.onFireButtonChanged,
    required this.onFireDragAim,
    required this.onSelectWeapon,
    required this.onSelectStance,
    required this.onToggleScope,
    this.onSelectSniperZoom,
  });

  String _shortWeaponName(AppStrings s, WeaponType w) => switch (w) {
        WeaponType.assault => 'M4',
        WeaponType.sniper => 'M24',
        WeaponType.smg => 'MP5',
        WeaponType.shotgun => 'M870',
        WeaponType.pistol => 'M9',
        WeaponType.knife => s.weaponKnife,
      };

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final spec = WeaponSpec.of(activeWeapon);
    final cdFrac = (cooldownRemaining / spec.cooldownSec).clamp(0.0, 1.0);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Left side: Stance buttons + Move Joystick
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Clear 3-Stance Tactical Selector: Stand / Crouch / Prone (Lying flat on ground!)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MiniStanceBtn(
                          icon: Icons.accessibility_new,
                          label: s.stanceStand,
                          active: stance == PlayerStance.standing,
                          onTap: () => onSelectStance(PlayerStance.standing),
                        ),
                        const SizedBox(width: 6),
                        _MiniStanceBtn(
                          icon: Icons.airline_seat_recline_normal,
                          label: s.stanceCrouch,
                          active: stance == PlayerStance.crouching,
                          activeColor: const Color(0xFFFFB74D),
                          onTap: () => onSelectStance(PlayerStance.crouching),
                        ),
                        const SizedBox(width: 6),
                        _MiniStanceBtn(
                          icon: Icons.airline_seat_flat,
                          label: s.stanceProne,
                          active: stance == PlayerStance.prone,
                          activeColor: DeltaTheme.success,
                          badgeDot: hidden,
                          onTap: () => onSelectStance(PlayerStance.prone),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    VirtualJoystick(
                      size: 124,
                      accentColor: DeltaTheme.sandAccent,
                      centerIcon: Icons.open_with,
                      onChanged: onMoveChanged,
                    ),
                  ],
                ),

                // Right side: Variable 4x-20x Sniper Zoom + Scope/Sight + Zero-Latency Instant-Fire Trigger!
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (activeWeapon == WeaponType.sniper && scoped && onSelectSniperZoom != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFF69F0AE).withValues(alpha: 0.7)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final z in const [4, 8, 14, 20])
                              GestureDetector(
                                onTap: () => onSelectSniperZoom!(z),
                                child: Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: sniperZoom == z
                                        ? const Color(0xFF69F0AE)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${z}x',
                                    style: TextStyle(
                                      color: sniperZoom == z ? Colors.black : Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (spec.supportsScope) ...[
                      GestureDetector(
                        onTap: onToggleScope,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          decoration: BoxDecoration(
                            color: scoped
                                ? Colors.lightBlueAccent.withValues(alpha: 0.9)
                                : Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: scoped ? Colors.white : Colors.white38,
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.center_focus_strong,
                                color: scoped ? Colors.black : Colors.white,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                activeWeapon == WeaponType.sniper
                                    ? '${s.scopeBtn} ${sniperZoom}x'
                                    : s.aimSightBtn,
                                style: TextStyle(
                                  color: scoped ? Colors.black : Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Zero-Latency Raw Pointer Fire Trigger: fires IMMEDIATELY on touch-down,
                    // unleashes full-auto while held, AND smoothly tracks aim when dragging!
                    Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (_) => onFireButtonChanged(true),
                      onPointerMove: (ev) => onFireDragAim(
                        DragUpdateDetails(
                          globalPosition: ev.position,
                          localPosition: ev.localPosition,
                          delta: ev.delta,
                        ),
                      ),
                      onPointerUp: (_) => onFireButtonChanged(false),
                      onPointerCancel: (_) => onFireButtonChanged(false),
                      child: SizedBox(
                        width: 88,
                        height: 88,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const RadialGradient(
                                  colors: [Color(0xFFFF5252), Color(0xFFB71C1C)],
                                ),
                                border: Border.all(color: Colors.white70, width: 2.5),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.my_location, color: Colors.white, size: 24),
                                  const SizedBox(height: 2),
                                  Text(
                                    s.fireBtn,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (cdFrac > 0.04)
                              SizedBox(
                                width: 88,
                                height: 88,
                                child: CircularProgressIndicator(
                                  value: 1.0 - cdFrac,
                                  strokeWidth: 4,
                                  color: DeltaTheme.sandAccent,
                                  backgroundColor: Colors.transparent,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 8),

            // Bottom Compact 6-Weapon Quick-Select Bar
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: WeaponType.values.map((w) {
                  final sel = w == activeWeapon;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: GestureDetector(
                      onTap: () => onSelectWeapon(w),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: sel
                              ? DeltaTheme.sandAccent
                              : Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: sel ? Colors.white : Colors.white24,
                            width: sel ? 1.6 : 1.0,
                          ),
                        ),
                        child: Text(
                          _shortWeaponName(s, w),
                          style: TextStyle(
                            color: sel ? Colors.black : Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStanceBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final bool badgeDot;
  final VoidCallback onTap;

  const _MiniStanceBtn({
    required this.icon,
    required this.label,
    required this.active,
    this.activeColor = DeltaTheme.sandAccent,
    this.badgeDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.94)
              : Colors.black.withValues(alpha: 0.66),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? Colors.white : Colors.white38,
            width: active ? 1.6 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: active ? Colors.black : Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 12,
              ),
            ),
            if (badgeDot) ...[
              const SizedBox(width: 4),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active ? Colors.black : DeltaTheme.success,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
