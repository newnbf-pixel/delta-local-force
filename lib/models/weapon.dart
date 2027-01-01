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
      damage: 24,
      range: 2400,
      cooldownSec: 0.085, // Crisp ~705 RPM full-auto M4A1 cadence
      projectileSpeed: 2200,
      spreadRad: 0.0028, // Tightened match barrel dispersion
      supportsScope: true,
      scopeFov: 40, // 2x Holographic Tactical Sight
    ),
    WeaponType.sniper: WeaponSpec(
      type: WeaponType.sniper,
      damage: 78, // Chest: 78 dmg; True Headshot (2.2x): 171 dmg (1-shot kill!); Limb (0.60-0.65x): 47-51 dmg
      range: 9500, // True multi-kilometer long-range sniping across 20,000x20,000 world!
      cooldownSec: 0.90, // Crisp tactical bolt-action cycle
      projectileSpeed: 3400,
      spreadRad: 0.00005, // Sub-MOA pinpoint sniper precision
      postShotSlowSec: 0.28,
      postShotSpeedFactor: 0.78,
      moveSpeedBonus: 0.96,
      supportsScope: true,
      scopeFov: 16, // Variable 4x / 8x / 14x / 20x Long-Range Mil-Dot Optic
    ),
    WeaponType.smg: WeaponSpec(
      type: WeaponType.smg,
      damage: 17,
      range: 980,
      cooldownSec: 0.068, // Rapid ~880 RPM CQB MP5 burst
      projectileSpeed: 1850,
      spreadRad: 0.0075,
      moveSpeedBonus: 1.06,
      supportsScope: true,
      scopeFov: 48,
    ),
    WeaponType.shotgun: WeaponSpec(
      type: WeaponType.shotgun,
      damage: 20,
      range: 380,
      cooldownSec: 0.56, // Snappy tactical pump cycle
      projectileSpeed: 1450,
      pellets: 6,
      spreadRad: 0.105,
      postShotSlowSec: 0.18,
      postShotSpeedFactor: 0.82,
    ),
    WeaponType.pistol: WeaponSpec(
      type: WeaponType.pistol,
      damage: 28,
      range: 850,
      cooldownSec: 0.16, // Fast semi-auto M9 trigger response
      projectileSpeed: 1650,
      spreadRad: 0.0025,
      moveSpeedBonus: 1.04,
    ),
    WeaponType.knife: WeaponSpec(
      type: WeaponType.knife,
      damage: 65,
      range: 76,
      cooldownSec: 0.22,
      projectileSpeed: 0,
      meleeHalfAngleRad: math.pi / 2.8,
      moveSpeedBonus: 1.12,
    ),
  };

  static WeaponSpec of(WeaponType type) => specs[type]!;
}
