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

/// Pro Mobile 3D FPS Controls (Compact Non-Obstructive Layout):
/// - Left: Compact translucent Movement Joystick (push full forward = Sprint!)
/// - Center bottom: Slim 6-Weapon Quick Selector Strip
/// - Right edge: Compact vertically stacked Aim/Scope + Stand/Crouch/Prone buttons (+ Sniper Zoom & Hold Breath when scoped)
/// - Inside-right: Optional compact zero-latency Fire button (hidden when user chooses Screen-Tap-Only fire mode)
class TacticalTouchControls extends StatelessWidget {
  final WeaponType activeWeapon;
  final double cooldownRemaining;
  final PlayerStance stance;
  final bool hidden;
  final bool scoped;
  final bool steadyBreath;
  final int sniperZoom;
  final bool showFireButton;
  final void Function(Offset move, double mag) onMoveChanged;
  final void Function(bool pressed) onFireButtonChanged;
  final void Function(DragUpdateDetails details) onFireDragAim;
  final void Function(WeaponType weapon) onSelectWeapon;
  final void Function(PlayerStance stance) onSelectStance;
  final VoidCallback onToggleScope;
  final VoidCallback? onToggleSteadyBreath;
  final void Function(int zoom)? onSelectSniperZoom;

  const TacticalTouchControls({
    super.key,
    required this.activeWeapon,
    required this.cooldownRemaining,
    required this.stance,
    required this.hidden,
    required this.scoped,
    this.steadyBreath = false,
    this.sniperZoom = 8,
    this.showFireButton = true,
    required this.onMoveChanged,
    required this.onFireButtonChanged,
    required this.onFireDragAim,
    required this.onSelectWeapon,
    required this.onSelectStance,
    required this.onToggleScope,
    this.onToggleSteadyBreath,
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
        padding: const EdgeInsets.fromLTRB(10, 0, 8, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Left side: Clean compact movement joystick only (clear view of left battlefield!)
                VirtualJoystick(
                  size: 106,
                  accentColor: DeltaTheme.sandAccent,
                  centerIcon: Icons.open_with,
                  onChanged: onMoveChanged,
                ),

                // Right side: Optional compact Fire Trigger + Vertically Stacked Aim & Stance Column
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (showFireButton) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Listener(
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
                            width: 68,
                            height: 68,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Container(
                                  width: 68,
                                  height: 68,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: RadialGradient(
                                      colors: [
                                        const Color(0xFFFF5252).withValues(alpha: 0.86),
                                        const Color(0xFFB71C1C).withValues(alpha: 0.82),
                                      ],
                                    ),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.72),
                                      width: 2.0,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.42),
                                        blurRadius: 8,
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.my_location, color: Colors.white, size: 19),
                                      Text(
                                        s.fireBtn,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (cdFrac > 0.04)
                                  SizedBox(
                                    width: 68,
                                    height: 68,
                                    child: CircularProgressIndicator(
                                      value: 1.0 - cdFrac,
                                      strokeWidth: 3.2,
                                      color: DeltaTheme.sandAccent,
                                      backgroundColor: Colors.transparent,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],

                    // Far-Right Compact Vertical Stack: Zoom/Breath (when sniper-scoped) -> Aim -> Stand -> Crouch -> Prone
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (activeWeapon == WeaponType.sniper && scoped && onSelectSniperZoom != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFF69F0AE).withValues(alpha: 0.65),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final z in const [4, 8, 14, 20])
                                  GestureDetector(
                                    onTap: () => onSelectSniperZoom!(z),
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: sniperZoom == z
                                            ? const Color(0xFF69F0AE)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '${z}x',
                                        style: TextStyle(
                                          color: sniperZoom == z ? Colors.black : Colors.white,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        if (activeWeapon == WeaponType.sniper &&
                            scoped &&
                            onToggleSteadyBreath != null) ...[
                          _CompactRightBtn(
                            icon: Icons.air,
                            label: s.holdBreathBtn,
                            active: steadyBreath,
                            activeColor: DeltaTheme.success,
                            onTap: onToggleSteadyBreath!,
                          ),
                          const SizedBox(height: 4),
                        ],
                        if (spec.supportsScope) ...[
                          _CompactRightBtn(
                            icon: Icons.center_focus_strong,
                            label: activeWeapon == WeaponType.sniper
                                ? '${sniperZoom}x'
                                : s.aimSightBtn,
                            active: scoped,
                            activeColor: Colors.lightBlueAccent,
                            onTap: onToggleScope,
                          ),
                          const SizedBox(height: 4),
                        ],
                        _CompactRightBtn(
                          icon: Icons.accessibility_new,
                          label: s.stanceStand,
                          active: stance == PlayerStance.standing,
                          onTap: () => onSelectStance(PlayerStance.standing),
                        ),
                        const SizedBox(height: 4),
                        _CompactRightBtn(
                          icon: Icons.airline_seat_recline_normal,
                          label: s.stanceCrouch,
                          active: stance == PlayerStance.crouching,
                          activeColor: const Color(0xFFFFB74D),
                          onTap: () => onSelectStance(PlayerStance.crouching),
                        ),
                        const SizedBox(height: 4),
                        _CompactRightBtn(
                          icon: Icons.airline_seat_flat,
                          label: s.stanceProne,
                          active: stance == PlayerStance.prone,
                          activeColor: DeltaTheme.success,
                          badgeDot: hidden,
                          onTap: () => onSelectStance(PlayerStance.prone),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 5),

            // Ultra-Slim Bottom 6-Weapon Quick-Select Bar
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: WeaponType.values.map((w) {
                  final sel = w == activeWeapon;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.5),
                    child: GestureDetector(
                      onTap: () => onSelectWeapon(w),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: sel
                              ? DeltaTheme.sandAccent.withValues(alpha: 0.92)
                              : Colors.black.withValues(alpha: 0.50),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: sel ? Colors.white : Colors.white24,
                            width: sel ? 1.3 : 0.8,
                          ),
                        ),
                        child: Text(
                          _shortWeaponName(s, w),
                          style: TextStyle(
                            color: sel ? Colors.black : Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 10.5,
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

class _CompactRightBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final bool badgeDot;
  final VoidCallback onTap;

  const _CompactRightBtn({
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
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 58),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.88)
              : Colors.black.withValues(alpha: 0.52),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active ? Colors.white : Colors.white30,
            width: active ? 1.3 : 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: active ? Colors.black : Colors.white),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 10,
              ),
            ),
            if (badgeDot) ...[
              const SizedBox(width: 3),
              Container(
                width: 5,
                height: 5,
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
