import 'dart:math' as math;

/// Expanded 6-weapon tactical arsenal for Delta NAWAF 3D.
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
    this.scopeFov = 68,
  });

  bool get isMelee => projectileSpeed <= 0;

  static const Map<WeaponType, WeaponSpec> specs = {
    WeaponType.assault: WeaponSpec(
      type: WeaponType.assault,
      damage: 25,
      range: 2400,
      cooldownSec: 0.13,
      projectileSpeed: 1450,
      spreadRad: 0.011,
      supportsScope: true,
      scopeFov: 40, // 2x Holographic Tactical Sight
    ),
    WeaponType.sniper: WeaponSpec(
      type: WeaponType.sniper,
      damage: 78, // Chest: 78 dmg; True Headshot (2.2x): 171 dmg (1-shot kill!); Limb (0.65x): 51 dmg
      range: 9500, // True multi-kilometer long-range sniping across 20,000x20,000 world!
      cooldownSec: 1.35,
      projectileSpeed: 2800,
      spreadRad: 0.0002, // Match-grade pinpoint barrel precision
      postShotSlowSec: 0.40,
      postShotSpeedFactor: 0.70,
      moveSpeedBonus: 0.96,
      supportsScope: true,
      scopeFov: 16, // Variable 4x / 8x / 14x / 20x Long-Range Mil-Dot Optic
    ),
    WeaponType.smg: WeaponSpec(
      type: WeaponType.smg,
      damage: 18,
      range: 950,
      cooldownSec: 0.095,
      projectileSpeed: 1150,
      spreadRad: 0.025,
      moveSpeedBonus: 1.08,
      supportsScope: true,
      scopeFov: 48,
    ),
    WeaponType.shotgun: WeaponSpec(
      type: WeaponType.shotgun,
      damage: 20,
      range: 360,
      cooldownSec: 0.86,
      projectileSpeed: 980,
      pellets: 6,
      spreadRad: 0.13,
      postShotSlowSec: 0.25,
      postShotSpeedFactor: 0.78,
    ),
    WeaponType.pistol: WeaponSpec(
      type: WeaponType.pistol,
      damage: 30,
      range: 800,
      cooldownSec: 0.28,
      projectileSpeed: 1050,
      spreadRad: 0.009,
      moveSpeedBonus: 1.05,
    ),
    WeaponType.knife: WeaponSpec(
      type: WeaponType.knife,
      damage: 65,
      range: 76,
      cooldownSec: 0.28,
      projectileSpeed: 0,
      meleeHalfAngleRad: math.pi / 2.8,
      moveSpeedBonus: 1.18,
    ),
  };

  static WeaponSpec of(WeaponType type) => specs[type]!;
}
