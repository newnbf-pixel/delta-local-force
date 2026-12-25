import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/theme.dart';
import '../models/weapon.dart';

/// Virtual thumb joystick widget returning normalized offset in [-1, 1].
class VirtualJoystick extends StatefulWidget {
  final double size;
  final Color accentColor;
  final IconData centerIcon;
  final void Function(Offset delta, double magnitude) onChanged;
  final VoidCallback? onReleased;

  const VirtualJoystick({
    super.key,
    this.size = 130,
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
                color: Colors.black.withValues(alpha: 0.36),
                border: Border.all(
                  color: widget.accentColor.withValues(alpha: 0.55),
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
                  color: widget.accentColor.withValues(alpha: 0.85),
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

/// Complete bottom touch control overlay (left move stick, right aim/fire stick,
/// dedicated Fire button, Switch Weapon button, and Hide/Crouch toggle).
class TacticalTouchControls extends StatelessWidget {
  final WeaponType activeWeapon;
  final double cooldownRemaining;
  final bool crouching;
  final bool hidden;
  final void Function(Offset move) onMoveChanged;
  final void Function(double angle, bool autoFire) onAimChanged;
  final VoidCallback onAimReleased;
  final void Function(bool pressed) onFireButtonChanged;
  final VoidCallback onSwitchWeapon;
  final VoidCallback onToggleCrouch;

  const TacticalTouchControls({
    super.key,
    required this.activeWeapon,
    required this.cooldownRemaining,
    required this.crouching,
    required this.hidden,
    required this.onMoveChanged,
    required this.onAimChanged,
    required this.onAimReleased,
    required this.onFireButtonChanged,
    required this.onSwitchWeapon,
    required this.onToggleCrouch,
  });

  String _weaponLabel(AppStrings s, WeaponType w) => switch (w) {
        WeaponType.sniper => s.weaponSniper,
        WeaponType.pistol => s.weaponPistol,
        WeaponType.knife => s.weaponKnife,
      };

  IconData _weaponIcon(WeaponType w) => switch (w) {
        WeaponType.sniper => Icons.gps_fixed,
        WeaponType.pistol => Icons.my_location,
        WeaponType.knife => Icons.carpenter,
      };

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final maxCd = WeaponSpec.of(activeWeapon).cooldownSec;
    final cdFrac = (cooldownRemaining / maxCd).clamp(0.0, 1.0);

    // Keep joystick orientation physically consistent (Left = Move, Right = Aim/Fire)
    // regardless of Arabic RTL text direction.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Left side: Move joystick + Crouch/Hide toggle
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ActionPillButton(
                  icon: crouching ? Icons.visibility_off : Icons.accessibility_new,
                  label: hidden
                      ? s.hiddenBadge
                      : (crouching ? s.crouchingBadge : s.hideBtn),
                  active: crouching || hidden,
                  activeColor: DeltaTheme.success,
                  onTap: onToggleCrouch,
                ),
                const SizedBox(height: 12),
                VirtualJoystick(
                  size: 126,
                  accentColor: DeltaTheme.sandAccent,
                  centerIcon: Icons.open_with,
                  onChanged: (delta, _) => onMoveChanged(delta),
                ),
              ],
            ),

            // Right side: Switch Weapon + Fire Button + Aim/Auto-fire joystick
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ActionPillButton(
                      icon: _weaponIcon(activeWeapon),
                      label: _weaponLabel(s, activeWeapon),
                      active: true,
                      activeColor: DeltaTheme.olivePrimary,
                      progress: cdFrac,
                      onTap: onSwitchWeapon,
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTapDown: (_) => onFireButtonChanged(true),
                      onTapUp: (_) => onFireButtonChanged(false),
                      onTapCancel: () => onFireButtonChanged(false),
                      child: Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: DeltaTheme.danger.withValues(alpha: 0.9),
                          border: Border.all(color: Colors.white70, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          s.fireBtn,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                VirtualJoystick(
                  size: 126,
                  accentColor: DeltaTheme.danger,
                  centerIcon: Icons.adjust,
                  onChanged: (delta, mag) {
                    if (mag > 0.15) {
                      final angle = math.atan2(delta.dy, delta.dx);
                      onAimChanged(angle, mag > 0.78);
                    }
                  },
                  onReleased: onAimReleased,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final double progress;
  final VoidCallback onTap;

  const _ActionPillButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    this.progress = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.88)
              : Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: active ? Colors.white70 : Colors.white30,
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 19),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            if (progress > 0.02) ...[
              const SizedBox(width: 6),
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  value: 1.0 - progress,
                  strokeWidth: 2.2,
                  color: Colors.white,
                  backgroundColor: Colors.black38,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
