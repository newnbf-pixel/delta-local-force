import 'dart:math' as math;

/// The 3 simple weapons in Delta Local Force.
enum WeaponType {
  sniper,
  pistol,
  knife;

  String get id => name;

  static WeaponType fromId(String? id) {
    switch (id) {
      case 'sniper':
        return WeaponType.sniper;
      case 'knife':
        return WeaponType.knife;
      case 'pistol':
      default:
        return WeaponType.pistol;
    }
  }

  WeaponType get next {
    switch (this) {
      case WeaponType.pistol:
        return WeaponType.sniper;
      case WeaponType.sniper:
        return WeaponType.knife;
      case WeaponType.knife:
        return WeaponType.pistol;
    }
  }
}

class WeaponSpec {
  final WeaponType type;
  final double damage;
  final double range;
  final double cooldownSec;
  final double projectileSpeed; // 0 for melee
  final double meleeHalfAngleRad; // non-zero for knife
  final double postShotSlowSec; // slowdown after shot (used by sniper)
  final double postShotSpeedFactor;

  const WeaponSpec({
    required this.type,
    required this.damage,
    required this.range,
    required this.cooldownSec,
    required this.projectileSpeed,
    this.meleeHalfAngleRad = 0,
    this.postShotSlowSec = 0,
    this.postShotSpeedFactor = 1.0,
  });

  bool get isMelee => projectileSpeed <= 0;

  static const Map<WeaponType, WeaponSpec> specs = {
    WeaponType.sniper: WeaponSpec(
      type: WeaponType.sniper,
      damage: 65,
      range: 720,
      cooldownSec: 1.55,
      projectileSpeed: 1180,
      postShotSlowSec: 0.70,
      postShotSpeedFactor: 0.50,
    ),
    WeaponType.pistol: WeaponSpec(
      type: WeaponType.pistol,
      damage: 28,
      range: 360,
      cooldownSec: 0.36,
      projectileSpeed: 720,
    ),
    WeaponType.knife: WeaponSpec(
      type: WeaponType.knife,
      damage: 45,
      range: 68,
      cooldownSec: 0.30,
      projectileSpeed: 0,
      meleeHalfAngleRad: math.pi / 3.2, // ~56 deg half-angle (~112 deg cone)
    ),
  };

  static WeaponSpec of(WeaponType type) => specs[type]!;
}
