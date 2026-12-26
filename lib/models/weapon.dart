import 'dart:math' as math;

/// Expanded 6-weapon tactical arsenal for Delta Local Force 3D.
enum WeaponType {
  assault,
  sniper,
  smg,
  shotgun,
  pistol,
  knife;

  String get id => name;

  static WeaponType fromId(String? id) {
    for (final w in values) {
      if (w.name == id) return w;
    }
    return WeaponType.assault;
  }

  WeaponType get next => values[(index + 1) % values.length];
}

class WeaponSpec {
  final WeaponType type;
  final double damage;
  final double range;
  final double cooldownSec;
  final double projectileSpeed; // 0 for melee
  final int pellets; // >1 for shotgun spread
  final double spreadRad; // angular inaccuracy / pellet cone
  final double meleeHalfAngleRad;
  final double postShotSlowSec;
  final double postShotSpeedFactor;
  final double moveSpeedBonus; // e.g. faster movement with knife/SMG
  final bool supportsScope;
  final double scopeFov;

  const WeaponSpec({
    required this.type,
    required this.damage,
    required this.range,
    required this.cooldownSec,
    required this.projectileSpeed,
    this.pellets = 1,
    this.spreadRad = 0.0,
    this.meleeHalfAngleRad = 0,
    this.postShotSlowSec = 0,
    this.postShotSpeedFactor = 1.0,
    this.moveSpeedBonus = 1.0,
    this.supportsScope = false,
    this.scopeFov = 72,
  });

  bool get isMelee => projectileSpeed <= 0;

  static const Map<WeaponType, WeaponSpec> specs = {
    WeaponType.assault: WeaponSpec(
      type: WeaponType.assault,
      damage: 24,
      range: 1200,
      cooldownSec: 0.13,
      projectileSpeed: 1050,
      spreadRad: 0.020,
      supportsScope: true,
      scopeFov: 42, // 2x Red-Dot Tactical Sight
    ),
    WeaponType.sniper: WeaponSpec(
      type: WeaponType.sniper,
      damage: 85,
      range: 4800,
      cooldownSec: 1.38,
      projectileSpeed: 1650,
      spreadRad: 0.0008,
      postShotSlowSec: 0.42,
      postShotSpeedFactor: 0.68,
      moveSpeedBonus: 0.95,
      supportsScope: true,
      scopeFov: 18, // Variable 4x / 8x / 14x / 20x Long-Range Sniper Optic
    ),
    WeaponType.smg: WeaponSpec(
      type: WeaponType.smg,
      damage: 17,
      range: 430,
      cooldownSec: 0.095,
      projectileSpeed: 900,
      spreadRad: 0.045,
      moveSpeedBonus: 1.08,
      supportsScope: true,
      scopeFov: 52,
    ),
    WeaponType.shotgun: WeaponSpec(
      type: WeaponType.shotgun,
      damage: 19,
      range: 260,
      cooldownSec: 0.88,
      projectileSpeed: 880,
      pellets: 6,
      spreadRad: 0.18,
      postShotSlowSec: 0.25,
      postShotSpeedFactor: 0.78,
    ),
    WeaponType.pistol: WeaponSpec(
      type: WeaponType.pistol,
      damage: 30,
      range: 460,
      cooldownSec: 0.30,
      projectileSpeed: 920,
      spreadRad: 0.018,
      moveSpeedBonus: 1.05,
    ),
    WeaponType.knife: WeaponSpec(
      type: WeaponType.knife,
      damage: 58,
      range: 76,
      cooldownSec: 0.28,
      projectileSpeed: 0,
      meleeHalfAngleRad: math.pi / 2.8,
      moveSpeedBonus: 1.18,
    ),
  };

  static WeaponSpec of(WeaponType type) => specs[type]!;
}
