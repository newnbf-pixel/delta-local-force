import 'dart:math' as math;

enum ObstacleType {
  wall,
  house, // Optional solid landmark
  crate,
  rock,
  bush,
  trench,
  platform, // Walkable upper floor slab (ground floor open underneath!)
  ramp, // Walkable staircase connecting floors (supports 1st->2nd & 2nd->3rd!)
  signboard, // Architectural signboard mounted on building facade
  tree, // Realistic 3D date palm / acacia / pine tree (thin trunk collision)
  roof, // Overhead roof canopy (doesn't block walking beneath!)
}

/// Direction a walkable ramp/staircase rises toward (+x, -x, +y, -y).
enum RampDir { none, posX, negX, posY, negY }

class MapObstacle {
  final double x;
  final double y;
  final double width;
  final double height;
  final ObstacleType type;
  final double height3d; // Vertical height (or trench depth)
  final double baseZ; // Elevation offset above ground
  final RampDir rampDir;
  final String? label;

  const MapObstacle({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.type,
    this.height3d = 42.0,
    this.baseZ = 0.0,
    this.rampDir = RampDir.none,
    this.label,
  });

  double get right => x + width;
  double get bottom => y + height;
  double get centerX => x + width / 2;
  double get centerY => y + height / 2;
  double get topZ => baseZ + height3d;

  bool get blocksMovement =>
      type == ObstacleType.wall ||
      type == ObstacleType.house ||
      type == ObstacleType.crate ||
      type == ObstacleType.rock ||
      type == ObstacleType.tree;

  bool get blocksBullets =>
      type == ObstacleType.wall ||
      type == ObstacleType.house ||
      type == ObstacleType.crate ||
      type == ObstacleType.rock ||
      type == ObstacleType.roof;

  bool get blocksVision => blocksBullets;
  bool get isHidingSpot => type == ObstacleType.bush || type == ObstacleType.trench;

  bool containsPoint(double px, double py) =>
      px >= x && px <= right && py >= y && py <= bottom;

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'w': width,
        'h': height,
        't': type.name,
        'h3d': height3d,
        if (baseZ != 0) 'bz': baseZ,
        if (rampDir != RampDir.none) 'rd': rampDir.name,
        if (label != null) 'lb': label,
      };
}

class SpawnPoint {
  final double x;
  final double y;
  final double facingAngle;

  const SpawnPoint(this.x, this.y, this.facingAngle);
}

class PickupSpawnPoint {
  final double x;
  final double y;
  final String preferredType; // gold, medkit, armor, boost

  const PickupSpawnPoint(this.x, this.y, this.preferredType);
}

class GameMap {
  final String id;
  final double width;
  final double height;
  final int groundColorHex;
  final int gridColorHex;
  final List<MapObstacle> obstacles;
  final List<SpawnPoint> spawns;
  final List<PickupSpawnPoint> pickupSpawns;

  const GameMap({
    required this.id,
    required this.width,
    required this.height,
    required this.groundColorHex,
    required this.gridColorHex,
    required this.obstacles,
    required this.spawns,
    required this.pickupSpawns,
  });

  /// Deterministic base 3D terrain elevation shared identically between Dart & Three.js.
  /// Flat inside the central fortified compound, rolling desert dunes & high sniper ridges far outside!
  double terrainHeight(double x, double y) {
    final cx = width * 0.5;
    final cy = height * 0.5;
    if (id == 'old_depot') {
      final nx = (x - cx) / (width * 0.5);
      final ny = (y - cy) / (height * 0.5);
      final edge = math.max(0.0, (nx * nx + ny * ny) - 0.30);
      return edge * 85.0 + math.sin(x * 0.0028) * math.cos(y * 0.0032) * 8.0;
    }
    // Massive 8000x6000 Open Desert: flat compound center, sweeping sand dunes & sniper ridges outside walls!
    final dx = (x - cx) / 1450.0;
    final dy = (y - cy) / 1100.0;
    final r2 = dx * dx + dy * dy;
    final centerFlat = (math.max(0.0, r2 - 0.72) * 0.55).clamp(0.03, 1.0);
    final outerRidge = math.max(0.0, r2 - 1.15) * 28.0;
    final h1 = math.sin(x * 0.0022) * math.cos(y * 0.0025) * 32.0;
    final h2 = math.sin((x + y) * 0.0015) * 18.0;
    final h3 = math.cos(x * 0.006 - y * 0.0055) * 5.0;
    return (h1 + h2 + h3) * centerFlat + outerRidge;
  }

  /// Exact walkable vertical height supporting 2-story & 3-story windowed buildings,
  /// smooth staircases (up AND down!), elevated sniper terraces, and trenches!
  double surfaceHeight(double x, double y, {double? currentZ}) {
    final base = terrainHeight(x, y);
    double? bestRampZ;
    double bestRampDiff = double.infinity;
    double? floorHeight;

    // 1. Check walkable staircases FIRST (with generous 34-unit vertical catch for silky transitions!)
    for (final obs in obstacles) {
      if (obs.type != ObstacleType.ramp || !obs.containsPoint(x, y)) continue;
      double frac = 0.0;
      switch (obs.rampDir) {
        case RampDir.posX:
          frac = ((x - obs.x) / obs.width).clamp(0.0, 1.0);
          break;
        case RampDir.negX:
          frac = (1.0 - (x - obs.x) / obs.width).clamp(0.0, 1.0);
          break;
        case RampDir.posY:
          frac = ((y - obs.y) / obs.height).clamp(0.0, 1.0);
          break;
        case RampDir.negY:
          frac = (1.0 - (y - obs.y) / obs.height).clamp(0.0, 1.0);
          break;
        case RampDir.none:
          frac = 0.5;
          break;
      }
      final rampZ = base + obs.baseZ + obs.height3d * frac;
      if (currentZ == null) {
        if (bestRampZ == null || rampZ > bestRampZ) bestRampZ = rampZ;
      } else {
        final diff = (rampZ - currentZ).abs();
        if (diff <= 34.0 && diff < bestRampDiff) {
          bestRampDiff = diff;
          bestRampZ = rampZ;
        }
      }
    }
    if (bestRampZ != null) return bestRampZ;

    // 2. Check multi-story floor decks (Floor 2 at +58, Floor 3 at +116) & trenches
    for (final obs in obstacles) {
      if (!obs.containsPoint(x, y)) continue;
      if (obs.type == ObstacleType.platform) {
        final platZ = base + obs.baseZ + obs.height3d;
        if (currentZ == null) {
          floorHeight = math.max(floorHeight ?? base, platZ);
        } else if (currentZ >= platZ - 26.0) {
          floorHeight = math.max(floorHeight ?? base, platZ);
        }
      } else if (obs.type == ObstacleType.trench) {
        if (currentZ == null || currentZ <= base + 16.0) {
          return base - obs.height3d.abs();
        }
      }
    }
    return floorHeight ?? base;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'width': width,
        'height': height,
        'obstacles': obstacles.map((o) => o.toJson()).toList(),
      };

  bool isInsideHidingSpot(double x, double y) {
    for (final obs in obstacles) {
      if (obs.isHidingSpot && obs.containsPoint(x, y)) return true;
    }
    return false;
  }

  /// True when the player is inside an enterable building (ground room OR upper windowed floors),
  /// granting tactical indoor concealment so outdoor enemies cannot automatically spot them!
  bool isInsideBuilding(double x, double y) {
    for (final obs in obstacles) {
      if (obs.type == ObstacleType.platform && obs.containsPoint(x, y)) {
        return true;
      }
    }
    return false;
  }

  /// Checks 3D Line of Sight considering vertical elevation [z1] and [z2] (eye heights!).
  bool hasLineOfSight(
    double x1,
    double y1,
    double x2,
    double y2, {
    double? z1,
    double? z2,
  }) {
    final eye1 = z1 ?? (terrainHeight(x1, y1) + 26.0);
    final eye2 = z2 ?? (terrainHeight(x2, y2) + 26.0);

    for (final obs in obstacles) {
      if (!obs.blocksVision) continue;
      final t = segmentRectHitFraction(x1, y1, x2, y2, obs);
      if (t == null) continue;
      final hitX = x1 + (x2 - x1) * t;
      final hitY = y1 + (y2 - y1) * t;
      final rayZ = eye1 + (eye2 - eye1) * t;
      final gZ = terrainHeight(hitX, hitY);
      final obsBottom = gZ + obs.baseZ;
      final obsTop = gZ + obs.baseZ + obs.height3d;
      if (rayZ >= obsBottom - 1.5 && rayZ <= obsTop + 1.5) {
        return false;
      }
    }
    return true;
  }

  /// Checks whether a 3D bullet ray hits a solid obstacle; returns fraction t in [0,1] or null.
  double? firstBulletObstacleHit(
    double x1,
    double y1,
    double x2,
    double y2, {
    double? z1,
    double? z2,
  }) {
    final eye1 = z1 ?? (terrainHeight(x1, y1) + 24.0);
    final eye2 = z2 ?? (terrainHeight(x2, y2) + 24.0);
    double? bestT;

    for (final obs in obstacles) {
      if (!obs.blocksBullets) continue;
      final t = segmentRectHitFraction(x1, y1, x2, y2, obs);
      if (t == null) continue;
      final hitX = x1 + (x2 - x1) * t;
      final hitY = y1 + (y2 - y1) * t;
      final rayZ = eye1 + (eye2 - eye1) * t;
      final gZ = terrainHeight(hitX, hitY);
      final obsBottom = gZ + obs.baseZ;
      final obsTop = gZ + obs.baseZ + obs.height3d;
      if (rayZ >= obsBottom - 1.5 && rayZ <= obsTop + 1.5) {
        if (bestT == null || t < bestT) bestT = t;
      }
    }
    return bestT;
  }

  /// Resolves player horizontal collision respecting vertical elevation [playerZ]
  /// with generous step-over clearance so climbing staircases onto Floor 2 & Floor 3 NEVER snags!
  (double, double) resolvePlayerPosition(
    double x,
    double y,
    double radius, {
    double? playerZ,
  }) {
    var nx = x.clamp(radius + 20, width - radius - 20);
    var ny = y.clamp(radius + 20, height - radius - 20);

    for (var iter = 0; iter < 3; iter++) {
      for (final obs in obstacles) {
        if (!obs.blocksMovement) continue;

        if (playerZ != null) {
          final gZ = terrainHeight(obs.centerX, obs.centerY);
          final obsBottom = gZ + obs.baseZ;
          final obsTop = gZ + obs.baseZ + obs.height3d;
          // Generous step-over tolerance (16 units) ensures players glide straight off staircases onto upper floors!
          if (playerZ >= obsTop - 16.0 || playerZ + 28.0 <= obsBottom + 2.0) {
            continue;
          }
        }

        // For trees, only collide with the central trunk (16x16), not the wide leafy canopy!
        final left = obs.type == ObstacleType.tree ? obs.centerX - 8 : obs.x;
        final right = obs.type == ObstacleType.tree ? obs.centerX + 8 : obs.right;
        final top = obs.type == ObstacleType.tree ? obs.centerY - 8 : obs.y;
        final bottom = obs.type == ObstacleType.tree ? obs.centerY + 8 : obs.bottom;

        final closestX = nx.clamp(left, right);
        final closestY = ny.clamp(top, bottom);
        final dx = nx - closestX;
        final dy = ny - closestY;
        final distSq = dx * dx + dy * dy;

        if (distSq < radius * radius) {
          if (distSq > 0.0001) {
            final dist = math.sqrt(distSq);
            final push = radius - dist;
            nx += (dx / dist) * push;
            ny += (dy / dist) * push;
          } else {
            final dLeft = (nx - left).abs();
            final dRight = (right - nx).abs();
            final dTop = (ny - top).abs();
            final dBottom = (bottom - ny).abs();
            final m = math.min(math.min(dLeft, dRight), math.min(dTop, dBottom));
            if (m == dLeft) {
              nx = left - radius;
            } else if (m == dRight) {
              nx = right + radius;
            } else if (m == dTop) {
              ny = top - radius;
            } else {
              ny = bottom + radius;
            }
          }
        }
      }
      nx = nx.clamp(radius + 20, width - radius - 20);
      ny = ny.clamp(radius + 20, height - radius - 20);
    }
    return (nx, ny);
  }

  static double? segmentRectHitFraction(
    double x1,
    double y1,
    double x2,
    double y2,
    MapObstacle r,
  ) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    double tMin = 0.0;
    double tMax = 1.0;

    if (dx.abs() < 1e-6) {
      if (x1 < r.x || x1 > r.right) return null;
    } else {
      var t1 = (r.x - x1) / dx;
      var t2 = (r.right - x1) / dx;
      if (t1 > t2) {
        final tmp = t1;
        t1 = t2;
        t2 = tmp;
      }
      tMin = math.max(tMin, t1);
      tMax = math.min(tMax, t2);
      if (tMin > tMax) return null;
    }

    if (dy.abs() < 1e-6) {
      if (y1 < r.y || y1 > r.bottom) return null;
    } else {
      var t1 = (r.y - y1) / dy;
      var t2 = (r.bottom - y1) / dy;
      if (t1 > t2) {
        final tmp = t1;
        t1 = t2;
        t2 = tmp;
      }
      tMin = math.max(tMin, t1);
      tMax = math.min(tMax, t2);
      if (tMin > tMax) return null;
    }

    if (tMin <= 1.0 && tMax >= 0.0) {
      return math.max(0.0, tMin);
    }
    return null;
  }

  static GameMap byId(String id) {
    for (final m in allMaps) {
      if (m.id == id) return m;
    }
    return desertOutpost;
  }

  static List<GameMap> get allMaps => const [desertOutpost, oldDepot];

  /// Map 1: MASSIVE 8000x6000 Open Desert World!
  /// - Fortified Military Compound in center (x:2800..5200, y:2100..3900) with 4 HUGE 320-unit Open Gates
  ///   + 2 Wall Breaches so you can hike thousands of meters outside the walls into vast dunes, ridges & oases!
  /// - Grand 3-Story Central HQ «ميدان نواف فراج العنزي» (520x380):
  ///   Ground Floor (0) -> 2nd-Floor Windowed Gallery (+58) -> 3rd-Floor High Sniper Command Deck (+116)!
  ///   Every staircase has a completely open carved landing with ZERO blocking walls!
  /// - 2 Large 3-Story Sniper Apartment Towers + 2 Large 2-Story Windowed Villas inside compound!
  /// - 4 Remote 2-Story Sniper Watchhouses FAR OUTSIDE the compound walls!
  static const desertOutpost = GameMap(
    id: 'desert_outpost',
    width: 8000,
    height: 6000,
    groundColorHex: 0xFF3E3524,
    gridColorHex: 0xFF4F432E,
    spawns: [
      // P1 spawns right in front of the Grand 3-Story «ميدان نواف فراج العنزي» HQ looking North!
      SpawnPoint(3990, 3440, -1.57),
      SpawnPoint(4010, 2560, 1.57),
      SpawnPoint(3300, 3000, 0.0),
      SpawnPoint(4700, 3000, 3.14),
      SpawnPoint(3420, 2440, 0.7),
      SpawnPoint(4580, 2440, 2.4),
      SpawnPoint(3420, 3560, -0.7),
      SpawnPoint(4580, 3560, -2.4),
    ],
    pickupSpawns: [
      PickupSpawnPoint(3920, 3000, 'gold'), // Inside HQ
      PickupSpawnPoint(4000, 2480, 'medkit'), // North Trench
      PickupSpawnPoint(4000, 3520, 'armor'), // South Trench
      PickupSpawnPoint(3400, 3000, 'boost'), // West Courtyard
      PickupSpawnPoint(4600, 3000, 'boost'), // East Courtyard
      PickupSpawnPoint(3280, 2500, 'gold'), // NW 3-Story Tower
      PickupSpawnPoint(4720, 3500, 'gold'), // SE 3-Story Tower
      // Far outer desert high-value rewards (thousands of units outside compound walls!)
      PickupSpawnPoint(1450, 3000, 'gold'), // Far West Desert Ridge Outpost
      PickupSpawnPoint(6550, 3000, 'gold'), // Far East Oasis Fortress
      PickupSpawnPoint(4000, 1050, 'armor'), // Far North Canyon Tower
      PickupSpawnPoint(4000, 4950, 'medkit'), // Far South Dune Oasis
    ],
    obstacles: [
      // =========================================================================
      // COMPOUND PERIMETER WALLS (x:2800..5200, y:2100..3900)
      // 4 HUGE 320-unit OPEN GATES + 2 Side Breaches — roam 2800 units beyond the walls!
      // =========================================================================
      // North Compound Wall (wide gate x:3840..4160 + NW breach x:3180..3320)
      MapObstacle(x: 2800, y: 2100, width: 380, height: 28, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3320, y: 2100, width: 520, height: 28, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4160, y: 2100, width: 1040, height: 28, type: ObstacleType.wall, height3d: 54),
      // South Compound Wall (wide gate x:3840..4160 + SE breach x:4680..4820)
      MapObstacle(x: 2800, y: 3872, width: 1040, height: 28, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4160, y: 3872, width: 520, height: 28, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4820, y: 3872, width: 380, height: 28, type: ObstacleType.wall, height3d: 54),
      // West Compound Wall (wide gate y:2840..3160)
      MapObstacle(x: 2800, y: 2100, width: 28, height: 740, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2800, y: 3160, width: 28, height: 740, type: ObstacleType.wall, height3d: 54),
      // East Compound Wall (wide gate y:2840..3160)
      MapObstacle(x: 5172, y: 2100, width: 28, height: 740, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 5172, y: 3160, width: 28, height: 740, type: ObstacleType.wall, height3d: 54),

      // =========================================================================
      // GRAND 3-STORY ENTERABLE COMMAND HQ: «ميدان نواف فراج العنزي»
      // Footprint: x: 3740..4260 (520w), y: 2810..3190 (380h)
      // - FLOOR 1 (0): Spacious enterable lobby with wide South & North arches!
      // - UNOBSTRUCTED STAIRS (1st -> 2nd): West & East wide stairs with OPEN carved wall doorways!
      // - FLOOR 2 (+58): Large windowed sniper gallery + open East terrace!
      // - UNOBSTRUCTED STAIRS (2nd -> 3rd): Wide concrete stairs rising from East terrace (+58 -> +116)!
      // - FLOOR 3 (+116): Commanding 3-story Sniper Tower Deck + panoramic windows + roof + Signboard!
      // =========================================================================
      // Ground Floor Walls (carved wide open doorways North/South AND open staircase landings West/East!)
      MapObstacle(x: 3740, y: 2810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 4070, y: 2810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 3740, y: 3172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 4070, y: 3172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      // West Ground Wall SPLIT around West staircase landing (y: 2940..3060 COMPLETELY OPEN!)
      MapObstacle(x: 3740, y: 2810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 3740, y: 3060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      // East Ground Wall SPLIT around East staircase landing (y: 2940..3060 COMPLETELY OPEN!)
      MapObstacle(x: 4242, y: 2810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 4242, y: 3060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),

      // FLOOR 2 Walkable Slab (+58) covering full 520x380 building
      MapObstacle(x: 3740, y: 2810, width: 520, height: 380, type: ObstacleType.platform, height3d: 58, label: 'ميدان نواف فراج العنزي'),
      // FLOOR 1 -> FLOOR 2 Wide Exterior Staircases (extend +14 onto Floor 2 landing — 100% snag-free!)
      MapObstacle(x: 3570, y: 2945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.posX),
      MapObstacle(x: 4246, y: 2945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.negX),

      // FLOOR 2 South & North Panoramic Shooting Windows (x: 3740..4100 enclosed sniper gallery!)
      MapObstacle(x: 3740, y: 3176, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18), // Continuous waist sill
      MapObstacle(x: 3740, y: 3176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 3900, y: 3176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 4060, y: 3176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 3740, y: 3176, width: 362, height: 14, type: ObstacleType.wall, baseZ: 104, height3d: 12),

      MapObstacle(x: 3740, y: 2810, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 3740, y: 2810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 3900, y: 2810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 4060, y: 2810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 3740, y: 2810, width: 362, height: 14, type: ObstacleType.wall, baseZ: 104, height3d: 12),
      // Floor 2 West corner piers (center y: 2940..3060 wide open for West stairs!)
      MapObstacle(x: 3740, y: 2810, width: 14, height: 130, type: ObstacleType.wall, baseZ: 58, height3d: 58),
      MapObstacle(x: 3740, y: 3060, width: 14, height: 130, type: ObstacleType.wall, baseZ: 58, height3d: 58),

      // FLOOR 3 Walkable High Sniper Command Deck (+116) over West/Center 360x380 wing!
      MapObstacle(x: 3740, y: 2810, width: 360, height: 380, type: ObstacleType.platform, baseZ: 58, height3d: 58, label: 'الدور الثالث - القيادة'),
      // FLOOR 2 -> FLOOR 3 Wide Unobstructed Concrete Staircase on open East Terrace (z: +58 -> +116!)
      // Enter at x=4240 on Floor 2 East terrace, walk West straight up onto Floor 3 at x=4090!
      MapObstacle(x: 4086, y: 2845, width: 164, height: 100, type: ObstacleType.ramp, baseZ: 58, height3d: 58, rampDir: RampDir.negX),

      // FLOOR 3 Panoramic Shooting Windows + Shaded Overhead Roof Canopy!
      MapObstacle(x: 3740, y: 3176, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 3740, y: 3176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 3900, y: 3176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 4058, y: 3176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 3740, y: 3176, width: 360, height: 14, type: ObstacleType.wall, baseZ: 162, height3d: 10),

      MapObstacle(x: 3740, y: 2810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 3740, y: 2810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 3900, y: 2810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 4058, y: 2810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 3740, y: 2810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 162, height3d: 10),

      MapObstacle(x: 3740, y: 2810, width: 14, height: 380, type: ObstacleType.wall, baseZ: 116, height3d: 18), // West waist parapet
      MapObstacle(x: 3736, y: 2806, width: 368, height: 388, type: ObstacleType.roof, baseZ: 172, height3d: 8, label: 'سقف القيادة'),

      // Grand Illuminated Arabic Signboard «ميدان نواف فراج العنزي» crowning the 3-Story HQ!
      MapObstacle(x: 3765, y: 3188, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 184, height3d: 44, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 3765, y: 2802, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 184, height3d: 44, label: 'ميدان نواف فراج العنزي'),

      // =========================================================================
      // 2 LARGE 3-STORY SNIPER APARTMENT TOWERS INSIDE COMPOUND (NW & SE!)
      // =========================================================================
      // 1) NW 3-Story Sniper Tower (x: 3100..3440, y: 2360..2640 — 340x280!)
      MapObstacle(x: 3100, y: 2360, width: 340, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 3100, y: 2624, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 3330, y: 2624, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 3100, y: 2360, width: 16, height: 280, type: ObstacleType.wall, height3d: 56),
      // East wall split open for stairs (y: 2450..2560 open!)
      MapObstacle(x: 3424, y: 2360, width: 16, height: 90, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 3424, y: 2560, width: 16, height: 80, type: ObstacleType.wall, height3d: 56),
      // Floor 2 (+56) & Unobstructed East Staircase (1st -> 2nd)
      MapObstacle(x: 3100, y: 2360, width: 340, height: 280, type: ObstacleType.platform, height3d: 56, label: 'برج الشمال الغربي'),
      MapObstacle(x: 3426, y: 2455, width: 160, height: 100, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.negX),
      // Floor 2 South window sill & piers
      MapObstacle(x: 3100, y: 2626, width: 340, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      MapObstacle(x: 3100, y: 2626, width: 44, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 28),
      MapObstacle(x: 3250, y: 2626, width: 44, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 28),
      // Floor 3 (+112) over West 220x280 + Floor 2 -> Floor 3 Staircase!
      MapObstacle(x: 3100, y: 2360, width: 220, height: 280, type: ObstacleType.platform, baseZ: 56, height3d: 56),
      MapObstacle(x: 3306, y: 2376, width: 130, height: 80, type: ObstacleType.ramp, baseZ: 56, height3d: 56, rampDir: RampDir.negX),
      MapObstacle(x: 3100, y: 2626, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 3100, y: 2360, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 3096, y: 2356, width: 228, height: 288, type: ObstacleType.roof, baseZ: 162, height3d: 8),

      // 2) SE 3-Story Sniper Tower (x: 4560..4900, y: 3360..3640 — 340x280!)
      MapObstacle(x: 4560, y: 3624, width: 340, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 4560, y: 3360, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 4790, y: 3360, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 4884, y: 3360, width: 16, height: 280, type: ObstacleType.wall, height3d: 56),
      // West wall split open for stairs (y: 3450..3560 open!)
      MapObstacle(x: 4560, y: 3360, width: 16, height: 90, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 4560, y: 3560, width: 16, height: 80, type: ObstacleType.wall, height3d: 56),
      // Floor 2 (+56) & Unobstructed West Staircase (1st -> 2nd)
      MapObstacle(x: 4560, y: 3360, width: 340, height: 280, type: ObstacleType.platform, height3d: 56, label: 'برج الجنوب الشرقي'),
      MapObstacle(x: 4414, y: 3455, width: 160, height: 100, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.posX),
      MapObstacle(x: 4560, y: 3360, width: 340, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      // Floor 3 (+112) over East 220x280 + Floor 2 -> Floor 3 Staircase!
      MapObstacle(x: 4680, y: 3360, width: 220, height: 280, type: ObstacleType.platform, baseZ: 56, height3d: 56),
      MapObstacle(x: 4564, y: 3376, width: 130, height: 80, type: ObstacleType.ramp, baseZ: 56, height3d: 56, rampDir: RampDir.posX),
      MapObstacle(x: 4680, y: 3360, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 4680, y: 3626, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 4676, y: 3356, width: 228, height: 288, type: ObstacleType.roof, baseZ: 162, height3d: 8),

      // =========================================================================
      // 2 LARGE 2-STORY WINDOWED VILLAS INSIDE COMPOUND (NE & SW!)
      // =========================================================================
      // NE 2-Story Villa (x: 4600..4900, y: 2380..2620)
      MapObstacle(x: 4600, y: 2380, width: 300, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4600, y: 2604, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4800, y: 2604, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4884, y: 2380, width: 16, height: 240, type: ObstacleType.wall, height3d: 54),
      // West wall split open for stairs!
      MapObstacle(x: 4600, y: 2380, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4600, y: 2550, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4600, y: 2380, width: 300, height: 240, type: ObstacleType.platform, height3d: 54, label: 'ثكنة الشمال الشرقي'),
      MapObstacle(x: 4460, y: 2455, width: 154, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 4600, y: 2606, width: 300, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 4600, y: 2606, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 4854, y: 2606, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 4596, y: 2376, width: 308, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // SW 2-Story Villa (x: 3100..3400, y: 3380..3620)
      MapObstacle(x: 3100, y: 3604, width: 300, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3100, y: 3380, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3300, y: 3380, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3100, y: 3380, width: 16, height: 240, type: ObstacleType.wall, height3d: 54),
      // East wall split open for stairs!
      MapObstacle(x: 3384, y: 3380, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3384, y: 3550, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3100, y: 3380, width: 300, height: 240, type: ObstacleType.platform, height3d: 54, label: 'مبنى الجنوب الغربي'),
      MapObstacle(x: 3386, y: 3455, width: 154, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 3100, y: 3380, width: 300, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 3100, y: 3380, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 3354, y: 3380, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 3096, y: 3376, width: 308, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // =========================================================================
      // 4 REMOTE 2-STORY SNIPER OUTPOSTS FAR OUTSIDE THE COMPOUND WALLS!
      // =========================================================================
      // 1) Far West Desert Ridge Sniper House (x: 1320..1580, y: 2880..3120 — 1500 units outside West Gate!)
      MapObstacle(x: 1320, y: 2880, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1320, y: 3104, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1320, y: 2880, width: 260, height: 240, type: ObstacleType.platform, height3d: 54, label: 'مرصد الصحراء الغربي'),
      MapObstacle(x: 1170, y: 2955, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 1566, y: 2880, width: 14, height: 240, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 1316, y: 2876, width: 268, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 2) Far East Oasis Fortress (x: 6420..6680, y: 2880..3120 — 1200 units outside East Gate!)
      MapObstacle(x: 6420, y: 2880, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 6420, y: 3104, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 6420, y: 2880, width: 260, height: 240, type: ObstacleType.platform, height3d: 54, label: 'مرصد الواحة الشرقي'),
      MapObstacle(x: 6666, y: 2955, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 6420, y: 2880, width: 14, height: 240, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 6416, y: 2876, width: 268, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 3) Far North Desert Overlook Tower (x: 3870..4130, y: 920..1140)
      MapObstacle(x: 3870, y: 920, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3870, y: 920, width: 16, height: 220, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3870, y: 920, width: 260, height: 220, type: ObstacleType.platform, height3d: 54, label: 'مرصد التل الشمالي'),
      MapObstacle(x: 4116, y: 985, width: 160, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 3870, y: 1126, width: 260, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 3866, y: 916, width: 268, height: 228, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 4) Far South Dune Oasis Tower (x: 3870..4130, y: 4860..5080)
      MapObstacle(x: 3870, y: 5064, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 4114, y: 4860, width: 16, height: 220, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3870, y: 4860, width: 260, height: 220, type: ObstacleType.platform, height3d: 54, label: 'مرصد الكثبان الجنوبي'),
      MapObstacle(x: 3724, y: 4925, width: 160, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 3870, y: 4860, width: 260, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 3866, y: 4856, width: 268, height: 228, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // --- DUG-OUT MILITARY TRENCHES ---
      MapObstacle(x: 3660, y: 2445, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الشمال'),
      MapObstacle(x: 3660, y: 3480, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الجنوب'),
      MapObstacle(x: 3450, y: 2840, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),
      MapObstacle(x: 4478, y: 2840, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),

      // --- TACTICAL COVER WALLS, CRATES, ROCKS & OASIS BUSHES ---
      MapObstacle(x: 3640, y: 2650, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 4180, y: 2650, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 3640, y: 3326, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 4180, y: 3326, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),

      MapObstacle(x: 3320, y: 2840, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 4616, y: 2840, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 3320, y: 3102, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 4616, y: 3102, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 3780, y: 2260, width: 74, height: 58, type: ObstacleType.crate, height3d: 34),
      MapObstacle(x: 4150, y: 3680, width: 74, height: 58, type: ObstacleType.crate, height3d: 34),

      // Desert Boulders & Sniper Cover Rocks across the 8000x6000 open desert!
      MapObstacle(x: 3000, y: 2740, width: 88, height: 78, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 4920, y: 2740, width: 88, height: 78, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 2240, y: 2620, width: 130, height: 105, type: ObstacleType.rock, height3d: 72),
      MapObstacle(x: 5640, y: 2620, width: 130, height: 105, type: ObstacleType.rock, height3d: 72),
      MapObstacle(x: 2240, y: 3380, width: 130, height: 105, type: ObstacleType.rock, height3d: 68),
      MapObstacle(x: 5640, y: 3380, width: 130, height: 105, type: ObstacleType.rock, height3d: 68),
      MapObstacle(x: 1750, y: 1750, width: 160, height: 125, type: ObstacleType.rock, height3d: 88),
      MapObstacle(x: 6150, y: 1750, width: 160, height: 125, type: ObstacleType.rock, height3d: 88),
      MapObstacle(x: 1750, y: 4250, width: 160, height: 125, type: ObstacleType.rock, height3d: 84),
      MapObstacle(x: 6150, y: 4250, width: 160, height: 125, type: ObstacleType.rock, height3d: 84),
      MapObstacle(x: 3560, y: 1520, width: 145, height: 110, type: ObstacleType.rock, height3d: 74),
      MapObstacle(x: 4320, y: 4380, width: 145, height: 110, type: ObstacleType.rock, height3d: 74),

      // Bushes (Hiding Spots)
      MapObstacle(x: 3200, y: 2740, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 4700, y: 2740, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 3200, y: 3180, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 4700, y: 3180, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1880, y: 2960, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 6020, y: 2960, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 3940, y: 1420, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 3940, y: 4480, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),

      // =========================================================================
      // 38+ REALISTIC 3D DATE PALM & DESERT ACACIA TREES (Courtyard + Vast Outer Desert!)
      // =========================================================================
      // Framing «ميدان نواف فراج العنزي» 3-Story HQ
      MapObstacle(x: 3630, y: 3240, width: 54, height: 54, type: ObstacleType.tree, height3d: 124, label: 'palm'),
      MapObstacle(x: 4320, y: 3240, width: 54, height: 54, type: ObstacleType.tree, height3d: 132, label: 'palm'),
      MapObstacle(x: 3630, y: 2710, width: 54, height: 54, type: ObstacleType.tree, height3d: 118, label: 'palm'),
      MapObstacle(x: 4320, y: 2710, width: 54, height: 54, type: ObstacleType.tree, height3d: 126, label: 'palm'),
      // Compound Courtyard & Gates
      MapObstacle(x: 2960, y: 2260, width: 56, height: 56, type: ObstacleType.tree, height3d: 128, label: 'palm'),
      MapObstacle(x: 4980, y: 2260, width: 56, height: 56, type: ObstacleType.tree, height3d: 130, label: 'palm'),
      MapObstacle(x: 2960, y: 3700, width: 56, height: 56, type: ObstacleType.tree, height3d: 122, label: 'palm'),
      MapObstacle(x: 4980, y: 3700, width: 56, height: 56, type: ObstacleType.tree, height3d: 125, label: 'palm'),
      MapObstacle(x: 2920, y: 2980, width: 58, height: 58, type: ObstacleType.tree, height3d: 102, label: 'acacia'),
      MapObstacle(x: 5020, y: 2980, width: 58, height: 58, type: ObstacleType.tree, height3d: 106, label: 'acacia'),
      // Outer Open-World Desert Oases FAR BEYOND THE COMPOUND WALLS!
      MapObstacle(x: 3760, y: 4120, width: 56, height: 56, type: ObstacleType.tree, height3d: 134, label: 'palm'),
      MapObstacle(x: 4200, y: 4120, width: 56, height: 56, type: ObstacleType.tree, height3d: 128, label: 'palm'),
      MapObstacle(x: 3960, y: 4620, width: 60, height: 60, type: ObstacleType.tree, height3d: 140, label: 'palm'),
      MapObstacle(x: 3320, y: 4480, width: 60, height: 60, type: ObstacleType.tree, height3d: 102, label: 'acacia'),
      MapObstacle(x: 4680, y: 4520, width: 60, height: 60, type: ObstacleType.tree, height3d: 104, label: 'acacia'),
      MapObstacle(x: 2540, y: 4820, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'palm'),
      MapObstacle(x: 5480, y: 4820, width: 60, height: 60, type: ObstacleType.tree, height3d: 132, label: 'palm'),
      MapObstacle(x: 3760, y: 1840, width: 56, height: 56, type: ObstacleType.tree, height3d: 130, label: 'palm'),
      MapObstacle(x: 4200, y: 1840, width: 56, height: 56, type: ObstacleType.tree, height3d: 136, label: 'palm'),
      MapObstacle(x: 3250, y: 1320, width: 60, height: 60, type: ObstacleType.tree, height3d: 104, label: 'acacia'),
      MapObstacle(x: 4750, y: 1320, width: 60, height: 60, type: ObstacleType.tree, height3d: 108, label: 'acacia'),
      MapObstacle(x: 2420, y: 2780, width: 56, height: 56, type: ObstacleType.tree, height3d: 128, label: 'palm'),
      MapObstacle(x: 2420, y: 3180, width: 56, height: 56, type: ObstacleType.tree, height3d: 124, label: 'palm'),
      MapObstacle(x: 1720, y: 2740, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'palm'),
      MapObstacle(x: 1720, y: 3240, width: 60, height: 60, type: ObstacleType.tree, height3d: 132, label: 'palm'),
      MapObstacle(x: 980, y: 2560, width: 62, height: 62, type: ObstacleType.tree, height3d: 106, label: 'acacia'),
      MapObstacle(x: 980, y: 3440, width: 62, height: 62, type: ObstacleType.tree, height3d: 110, label: 'acacia'),
      MapObstacle(x: 5540, y: 2780, width: 56, height: 56, type: ObstacleType.tree, height3d: 130, label: 'palm'),
      MapObstacle(x: 5540, y: 3180, width: 56, height: 56, type: ObstacleType.tree, height3d: 126, label: 'palm'),
      MapObstacle(x: 6180, y: 2740, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'palm'),
      MapObstacle(x: 6180, y: 3240, width: 60, height: 60, type: ObstacleType.tree, height3d: 134, label: 'palm'),
      MapObstacle(x: 7020, y: 2560, width: 62, height: 62, type: ObstacleType.tree, height3d: 140, label: 'palm'),
      MapObstacle(x: 7020, y: 3440, width: 62, height: 62, type: ObstacleType.tree, height3d: 134, label: 'palm'),
    ],
  );

  /// Map 2: Massive 8000x6000 Industrial Tactical Port with 3-Story Command Hangar,
  /// Unobstructed Staircases, Open Harbor Gates, Pine Forests & Outer Hills!
  static const oldDepot = GameMap(
    id: 'old_depot',
    width: 8000,
    height: 6000,
    groundColorHex: 0xFF282E2D,
    gridColorHex: 0xFF353D3C,
    spawns: [
      SpawnPoint(3990, 3440, -1.57),
      SpawnPoint(4010, 2560, 1.57),
      SpawnPoint(3300, 3000, 0.0),
      SpawnPoint(4700, 3000, 3.14),
      SpawnPoint(3420, 2440, 0.7),
      SpawnPoint(4580, 2440, 2.4),
      SpawnPoint(3420, 3560, -0.7),
      SpawnPoint(4580, 3560, -2.4),
    ],
    pickupSpawns: [
      PickupSpawnPoint(3920, 3000, 'gold'),
      PickupSpawnPoint(4000, 2480, 'armor'),
      PickupSpawnPoint(4000, 3520, 'medkit'),
      PickupSpawnPoint(3400, 3000, 'boost'),
      PickupSpawnPoint(4600, 3000, 'boost'),
      PickupSpawnPoint(1500, 3000, 'gold'),
      PickupSpawnPoint(6500, 3000, 'gold'),
    ],
    obstacles: [
      // Open-Gate Harbor Perimeter Fence (x:2800..5200, y:2100..3900)
      MapObstacle(x: 2800, y: 2100, width: 1040, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 4160, y: 2100, width: 1040, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2800, y: 3872, width: 1040, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 4160, y: 3872, width: 1040, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2800, y: 2100, width: 28, height: 740, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2800, y: 3160, width: 28, height: 740, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 5172, y: 2100, width: 28, height: 740, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 5172, y: 3160, width: 28, height: 740, type: ObstacleType.wall, height3d: 52),

      // Central 3-Story Windowed Command Hangar (unobstructed stairs 0 -> +58 -> +116!)
      MapObstacle(x: 3740, y: 2810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 4070, y: 2810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 3740, y: 3172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 4070, y: 3172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 3740, y: 2810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 3740, y: 3060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 4242, y: 2810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 4242, y: 3060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 3740, y: 2810, width: 520, height: 380, type: ObstacleType.platform, height3d: 58, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 3570, y: 2945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.posX),
      MapObstacle(x: 4246, y: 2945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 3740, y: 3176, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 3740, y: 2810, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 3740, y: 2810, width: 360, height: 380, type: ObstacleType.platform, baseZ: 58, height3d: 58),
      MapObstacle(x: 4086, y: 2845, width: 164, height: 100, type: ObstacleType.ramp, baseZ: 58, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 3740, y: 3176, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 3740, y: 2810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 3736, y: 2806, width: 368, height: 388, type: ObstacleType.roof, baseZ: 170, height3d: 8, label: 'سقف القيادة'),
      MapObstacle(x: 3765, y: 3188, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 3765, y: 2802, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),

      // North & South Concrete Trenches
      MapObstacle(x: 3580, y: 2440, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),
      MapObstacle(x: 3580, y: 3484, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),

      // Cargo Containers
      MapObstacle(x: 3420, y: 2680, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 4390, y: 2680, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 3420, y: 3256, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 4390, y: 3256, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),

      // Tactical Pine Forests inside & far outside harbor walls!
      MapObstacle(x: 3630, y: 3240, width: 56, height: 56, type: ObstacleType.tree, height3d: 126, label: 'pine'),
      MapObstacle(x: 4320, y: 3240, width: 56, height: 56, type: ObstacleType.tree, height3d: 132, label: 'pine'),
      MapObstacle(x: 2240, y: 2740, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'pine'),
      MapObstacle(x: 2240, y: 3240, width: 60, height: 60, type: ObstacleType.tree, height3d: 134, label: 'pine'),
      MapObstacle(x: 5740, y: 2740, width: 60, height: 60, type: ObstacleType.tree, height3d: 140, label: 'pine'),
      MapObstacle(x: 5740, y: 3240, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'pine'),
      MapObstacle(x: 1450, y: 2960, width: 62, height: 62, type: ObstacleType.tree, height3d: 144, label: 'pine'),
      MapObstacle(x: 6550, y: 2960, width: 62, height: 62, type: ObstacleType.tree, height3d: 142, label: 'pine'),
      MapObstacle(x: 3800, y: 1500, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'pine'),
      MapObstacle(x: 4200, y: 4500, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'pine'),
    ],
  );
}
