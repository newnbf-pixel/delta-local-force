import 'dart:math' as math;

enum ObstacleType {
  wall,
  house, // Optional solid landmark
  crate,
  rock,
  bush,
  trench,
  platform, // Walkable 2nd-floor slab (ground floor open underneath!)
  ramp, // Walkable staircase connecting ground to 2nd floor
  signboard, // Architectural signboard mounted on building facade
  tree, // Realistic 3D date palm / acacia / pine tree (thin trunk collision)
  roof, // Overhead 2nd-floor ceiling/roof canopy (doesn't block walking beneath!)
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
  /// Flat inside the central fortified compound, rolling desert hills & sniper ridges outside the walls!
  double terrainHeight(double x, double y) {
    final cx = width * 0.5;
    final cy = height * 0.5;
    if (id == 'old_depot') {
      final nx = (x - cx) / (width * 0.5);
      final ny = (y - cy) / (height * 0.5);
      final edge = math.max(0.0, (nx * nx + ny * ny) - 0.38);
      return edge * 52.0 + math.sin(x * 0.0038) * math.cos(y * 0.0042) * 5.0;
    }
    // Desert Open World: flat fortified compound center, sweeping sand dunes & hills beyond the compound walls!
    final dx = (x - cx) / 1150.0;
    final dy = (y - cy) / 900.0;
    final r2 = dx * dx + dy * dy;
    final centerFlat = (r2 * 0.55).clamp(0.06, 1.0);
    final outerRise = math.max(0.0, r2 - 0.92) * 26.0;
    final h1 = math.sin(x * 0.0032) * math.cos(y * 0.0036) * 20.0;
    final h2 = math.sin((x + y) * 0.0022) * 12.0;
    final h3 = math.cos(x * 0.009 - y * 0.008) * 3.5;
    return (h1 + h2 + h3) * centerFlat + outerRise;
  }

  /// Exact walkable vertical height supporting multi-story windowed buildings, staircases, and trenches!
  double surfaceHeight(double x, double y, {double? currentZ}) {
    final base = terrainHeight(x, y);
    double? floorHeight;

    for (final obs in obstacles) {
      if (!obs.containsPoint(x, y)) continue;
      if (obs.type == ObstacleType.ramp) {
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
        if (currentZ == null || (rampZ - currentZ).abs() <= 28.0) {
          return rampZ;
        }
      } else if (obs.type == ObstacleType.platform) {
        final platZ = base + obs.baseZ + obs.height3d;
        if (currentZ == null) {
          floorHeight = math.max(floorHeight ?? base, platZ);
        } else if (currentZ >= platZ - 20.0) {
          floorHeight = math.max(floorHeight ?? base, platZ);
        }
      } else if (obs.type == ObstacleType.trench) {
        if (currentZ == null || currentZ <= base + 14.0) {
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

  /// True when the player is inside an enterable building (ground room OR 2nd-floor windowed room),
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
  /// Players inside 2nd-floor rooms can aim & fire cleanly through open windows down onto the streets!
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
  /// (ground-floor walls don't block 2nd floor, 2nd-floor window walls don't block ground floor,
  /// and players can freely roam all the way out past the compound gates to 4400x3400!).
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
          // Player completely above or completely below this vertical wall segment -> no collision!
          if (playerZ >= obsTop - 4.0 || playerZ + 28.0 <= obsBottom + 2.0) {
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

  /// Map 1: Expansive 4400x3400 Open Desert World!
  /// - Fortified Military Compound in center (x:1000..3400, y:800..2600) with 4 WIDE OPEN GATES
  ///   so players can freely exit BEYOND THE COMPOUND WALLS into the vast outer desert hills & palm oases!
  /// - Central 2-Story Windowed HQ «ميدان نواف فراج العنزي» (enterable ground room, twin stairs,
  ///   enclosed 2nd-floor sniper room with real open shooting windows overlooking the arena!).
  /// - 4 Enterable 2-Story Windowed Corner Houses + 2 Outer Desert Watchhouses beyond the walls!
  /// - Realistic Date Palm & Acacia Trees across the courtyard, oases, and rolling desert dunes!
  static const desertOutpost = GameMap(
    id: 'desert_outpost',
    width: 4400,
    height: 3400,
    groundColorHex: 0xFF3E3524,
    gridColorHex: 0xFF4F432E,
    spawns: [
      // P1 spawns right in front of «ميدان نواف فراج العنزي» HQ entrance looking North!
      SpawnPoint(2190, 2030, -1.57),
      SpawnPoint(2210, 1340, 1.57),
      SpawnPoint(1520, 1700, 0.0),
      SpawnPoint(2880, 1700, 3.14),
      SpawnPoint(1600, 1180, 0.7),
      SpawnPoint(2800, 1180, 2.4),
      SpawnPoint(1600, 2220, -0.7),
      SpawnPoint(2800, 2220, -2.4),
    ],
    pickupSpawns: [
      PickupSpawnPoint(2200, 1700, 'gold'), // Inside HQ 2nd floor / center
      PickupSpawnPoint(2200, 1260, 'medkit'), // North Trench
      PickupSpawnPoint(2200, 2140, 'armor'), // South Trench
      PickupSpawnPoint(1620, 1700, 'boost'), // West Courtyard
      PickupSpawnPoint(2780, 1700, 'boost'), // East Courtyard
      PickupSpawnPoint(1520, 1280, 'gold'), // NW Windowed House
      PickupSpawnPoint(2880, 1280, 'gold'), // NE Windowed House
      PickupSpawnPoint(1520, 2140, 'medkit'), // SW Windowed House
      PickupSpawnPoint(2880, 2140, 'armor'), // SE Windowed House
      // High-value rewards OUTSIDE the compound walls!
      PickupSpawnPoint(560, 1700, 'gold'), // Western Desert Hill Outpost
      PickupSpawnPoint(3840, 1700, 'gold'), // Eastern Oasis Outpost
      PickupSpawnPoint(2200, 420, 'armor'), // Northern Outer Ridge
      PickupSpawnPoint(2200, 2980, 'medkit'), // Southern Outer Oasis
    ],
    obstacles: [
      // =========================================================================
      // COMPOUND PERIMETER WALLS (x:1000..3400, y:800..2600) WITH 4 WIDE OPEN GATES!
      // Players can walk/run freely OUT THROUGH EVERY GATE into the 4400x3400 open desert!
      // =========================================================================
      // North Compound Wall (wide 260-unit open gate at x:2070..2330)
      MapObstacle(x: 1000, y: 800, width: 1070, height: 26, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2330, y: 800, width: 1070, height: 26, type: ObstacleType.wall, height3d: 54),
      // South Compound Wall (wide 260-unit open gate at x:2070..2330)
      MapObstacle(x: 1000, y: 2574, width: 1070, height: 26, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2330, y: 2574, width: 1070, height: 26, type: ObstacleType.wall, height3d: 54),
      // West Compound Wall (wide 240-unit open gate at y:1580..1820)
      MapObstacle(x: 1000, y: 800, width: 26, height: 780, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1000, y: 1820, width: 26, height: 780, type: ObstacleType.wall, height3d: 54),
      // East Compound Wall (wide 240-unit open gate at y:1580..1820)
      MapObstacle(x: 3374, y: 800, width: 26, height: 780, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3374, y: 1820, width: 26, height: 780, type: ObstacleType.wall, height3d: 54),

      // =========================================================================
      // CENTRAL ENTERABLE 2-STORY WINDOWED HQ: «ميدان نواف فراج العنزي»
      // Footprint: x: 2020..2380 (360w), y: 1560..1840 (280h)
      // - Ground floor: wide 100-unit open doors North & South to walk inside!
      // - Twin exterior staircases rising to +56 2nd Floor!
      // - 2nd floor: ENCLOSED SNIPER ROOM with real open shooting windows looking DOWN!
      // - Shaded roof canopy + grand Arabic signboard mounted above roof!
      // =========================================================================
      // Ground floor walls
      MapObstacle(x: 2020, y: 1560, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 2250, y: 1560, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 2020, y: 1822, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 2250, y: 1822, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 2020, y: 1560, width: 18, height: 280, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 2362, y: 1560, width: 18, height: 280, type: ObstacleType.wall, height3d: 56),
      // 2nd Floor Walkable Slab (+56)
      MapObstacle(x: 2020, y: 1560, width: 360, height: 280, type: ObstacleType.platform, height3d: 56, label: 'ميدان نواف فراج العنزي'),
      // 2nd Floor South Window Wall (sill + 3 piers + header -> TWO wide panoramic shooting windows!)
      MapObstacle(x: 2020, y: 1826, width: 360, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18), // Continuous waist-high sill
      MapObstacle(x: 2020, y: 1826, width: 42, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 26), // Left pier
      MapObstacle(x: 2178, y: 1826, width: 44, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 26), // Center pier
      MapObstacle(x: 2338, y: 1826, width: 42, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 26), // Right pier
      MapObstacle(x: 2020, y: 1826, width: 360, height: 14, type: ObstacleType.wall, baseZ: 100, height3d: 12), // Top lintel
      // 2nd Floor North Window Wall (mirror panoramic shooting windows looking North!)
      MapObstacle(x: 2020, y: 1560, width: 360, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      MapObstacle(x: 2020, y: 1560, width: 42, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 26),
      MapObstacle(x: 2178, y: 1560, width: 44, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 26),
      MapObstacle(x: 2338, y: 1560, width: 42, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 26),
      MapObstacle(x: 2020, y: 1560, width: 360, height: 14, type: ObstacleType.wall, baseZ: 100, height3d: 12),
      // 2nd Floor Side Wall Piers (leave center open for West & East staircase entrances!)
      MapObstacle(x: 2020, y: 1560, width: 14, height: 90, type: ObstacleType.wall, baseZ: 56, height3d: 56),
      MapObstacle(x: 2020, y: 1750, width: 14, height: 90, type: ObstacleType.wall, baseZ: 56, height3d: 56),
      MapObstacle(x: 2366, y: 1560, width: 14, height: 90, type: ObstacleType.wall, baseZ: 56, height3d: 56),
      MapObstacle(x: 2366, y: 1750, width: 14, height: 90, type: ObstacleType.wall, baseZ: 56, height3d: 56),
      // Shaded 2nd-Floor Overhead Roof Canopy (creates realistic shaded indoor room!)
      MapObstacle(x: 2016, y: 1556, width: 368, height: 288, type: ObstacleType.roof, baseZ: 112, height3d: 8, label: 'سقف القيادة'),
      // Walkable 3D Staircases climbing from ground to 2nd floor
      MapObstacle(x: 1890, y: 1655, width: 130, height: 90, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.posX),
      MapObstacle(x: 2380, y: 1655, width: 130, height: 90, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.negX),
      // Grand Illuminated Arabic Signboard mounted right above 2nd-floor roofline!
      MapObstacle(x: 2045, y: 1838, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 122, height3d: 42, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 2045, y: 1552, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 122, height3d: 42, label: 'ميدان نواف فراج العنزي'),

      // =========================================================================
      // 4 ENTERABLE 2-STORY WINDOWED CORNER HOUSES INSIDE THE COMPOUND
      // =========================================================================
      // 1) NW Windowed Sniper House (x: 1400..1640, y: 1180..1380)
      MapObstacle(x: 1400, y: 1180, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1400, y: 1364, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1560, y: 1364, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1400, y: 1180, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1624, y: 1180, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1400, y: 1180, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'مبنى الشمال الغربي'),
      // 2nd floor shooting window wall facing South + shaded roof
      MapObstacle(x: 1400, y: 1366, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 1400, y: 1366, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 1594, y: 1366, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 1400, y: 1180, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 1396, y: 1176, width: 248, height: 208, type: ObstacleType.roof, baseZ: 96, height3d: 8),
      MapObstacle(x: 1640, y: 1240, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),

      // 2) NE Windowed Barracks (x: 2760..3000, y: 1180..1380)
      MapObstacle(x: 2760, y: 1180, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2760, y: 1364, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2920, y: 1364, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2760, y: 1180, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2984, y: 1180, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2760, y: 1180, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'ثكنة الشمال الشرقي'),
      MapObstacle(x: 2760, y: 1366, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 2760, y: 1366, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 2954, y: 1366, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 2760, y: 1180, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 2756, y: 1176, width: 248, height: 208, type: ObstacleType.roof, baseZ: 96, height3d: 8),
      MapObstacle(x: 2645, y: 1240, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),

      // 3) SW Windowed House (x: 1400..1640, y: 2040..2240)
      MapObstacle(x: 1400, y: 2224, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1400, y: 2040, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1560, y: 2040, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1400, y: 2040, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1624, y: 2040, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1400, y: 2040, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'مبنى الجنوب الغربي'),
      MapObstacle(x: 1400, y: 2040, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 1400, y: 2040, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 1594, y: 2040, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 1400, y: 2226, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 1396, y: 2036, width: 248, height: 208, type: ObstacleType.roof, baseZ: 96, height3d: 8),
      MapObstacle(x: 1640, y: 2100, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),

      // 4) SE Windowed Outpost (x: 2760..3000, y: 2040..2240)
      MapObstacle(x: 2760, y: 2224, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2760, y: 2040, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2920, y: 2040, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2760, y: 2040, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2984, y: 2040, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2760, y: 2040, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'مركز الإمداد'),
      MapObstacle(x: 2760, y: 2040, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 2760, y: 2040, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 2954, y: 2040, width: 46, height: 14, type: ObstacleType.wall, baseZ: 70, height3d: 26),
      MapObstacle(x: 2760, y: 2226, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 2756, y: 2036, width: 248, height: 208, type: ObstacleType.roof, baseZ: 96, height3d: 8),
      MapObstacle(x: 2645, y: 2100, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),

      // =========================================================================
      // 2 OUTER DESERT SNIPER WATCHHOUSES OUTSIDE THE COMPOUND WALLS!
      // =========================================================================
      // West Desert Hill Sniper Post (x: 420..640, y: 1600..1800)
      MapObstacle(x: 420, y: 1600, width: 220, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 420, y: 1784, width: 220, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 420, y: 1600, width: 16, height: 200, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 420, y: 1600, width: 220, height: 200, type: ObstacleType.platform, height3d: 54, label: 'برج الصحراء الغربي'),
      MapObstacle(x: 626, y: 1600, width: 14, height: 200, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 416, y: 1596, width: 228, height: 208, type: ObstacleType.roof, baseZ: 98, height3d: 8),
      MapObstacle(x: 310, y: 1660, width: 110, height: 80, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),

      // East Desert Oasis Sniper Post (x: 3760..3980, y: 1600..1800)
      MapObstacle(x: 3760, y: 1600, width: 220, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3760, y: 1784, width: 220, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3964, y: 1600, width: 16, height: 200, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3760, y: 1600, width: 220, height: 200, type: ObstacleType.platform, height3d: 54, label: 'برج الواحة الشرقي'),
      MapObstacle(x: 3760, y: 1600, width: 14, height: 200, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 3756, y: 1596, width: 228, height: 208, type: ObstacleType.roof, baseZ: 98, height3d: 8),
      MapObstacle(x: 3980, y: 1660, width: 110, height: 80, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),

      // --- DUG-OUT MILITARY TRENCHES ---
      MapObstacle(x: 1860, y: 1225, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الشمال'),
      MapObstacle(x: 1860, y: 2200, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الجنوب'),
      MapObstacle(x: 1680, y: 1540, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),
      MapObstacle(x: 2648, y: 1540, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),

      // --- TACTICAL COVER WALLS, CRATES, ROCKS & OASIS BUSHES ---
      MapObstacle(x: 1880, y: 1400, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 2340, y: 1400, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 1880, y: 1976, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 2340, y: 1976, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),

      MapObstacle(x: 1560, y: 1540, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 2778, y: 1540, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 1560, y: 1802, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 2778, y: 1802, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 2020, y: 1040, width: 70, height: 56, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 2310, y: 2360, width: 70, height: 56, type: ObstacleType.crate, height3d: 32),

      // Desert Boulders inside & outside compound
      MapObstacle(x: 1240, y: 1410, width: 82, height: 74, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 3084, y: 1410, width: 82, height: 74, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 1240, y: 1920, width: 82, height: 74, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 3084, y: 1920, width: 82, height: 74, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 720, y: 1250, width: 110, height: 90, type: ObstacleType.rock, height3d: 62),
      MapObstacle(x: 3620, y: 1250, width: 110, height: 90, type: ObstacleType.rock, height3d: 62),
      MapObstacle(x: 740, y: 2150, width: 110, height: 90, type: ObstacleType.rock, height3d: 58),
      MapObstacle(x: 3620, y: 2150, width: 110, height: 90, type: ObstacleType.rock, height3d: 58),
      MapObstacle(x: 1920, y: 460, width: 120, height: 96, type: ObstacleType.rock, height3d: 64),
      MapObstacle(x: 2420, y: 2880, width: 120, height: 96, type: ObstacleType.rock, height3d: 64),

      // Oasis Bushes (Hiding Spots)
      MapObstacle(x: 1420, y: 1430, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 2880, y: 1430, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1420, y: 1886, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 2880, y: 1886, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 2150, y: 1060, width: 100, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 2150, y: 2320, width: 100, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 680, y: 1680, width: 110, height: 92, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 3600, y: 1680, width: 110, height: 92, type: ObstacleType.bush, height3d: 30),

      // =========================================================================
      // REALISTIC 3D DATE PALM & DESERT ACACIA TREES (Inside Courtyard + Outer Oases!)
      // =========================================================================
      // Flanking «ميدان نواف فراج العنزي» HQ Courtyard
      MapObstacle(x: 1920, y: 1875, width: 52, height: 52, type: ObstacleType.tree, height3d: 108, label: 'palm'),
      MapObstacle(x: 2430, y: 1875, width: 52, height: 52, type: ObstacleType.tree, height3d: 114, label: 'palm'),
      MapObstacle(x: 1920, y: 1470, width: 52, height: 52, type: ObstacleType.tree, height3d: 104, label: 'palm'),
      MapObstacle(x: 2430, y: 1470, width: 52, height: 52, type: ObstacleType.tree, height3d: 112, label: 'palm'),
      // Inside Compound Groves
      MapObstacle(x: 1270, y: 1040, width: 54, height: 54, type: ObstacleType.tree, height3d: 118, label: 'palm'),
      MapObstacle(x: 1140, y: 1680, width: 56, height: 56, type: ObstacleType.tree, height3d: 96, label: 'acacia'),
      MapObstacle(x: 3200, y: 1680, width: 56, height: 56, type: ObstacleType.tree, height3d: 98, label: 'acacia'),
      MapObstacle(x: 3080, y: 1040, width: 54, height: 54, type: ObstacleType.tree, height3d: 120, label: 'palm'),
      MapObstacle(x: 1270, y: 2320, width: 54, height: 54, type: ObstacleType.tree, height3d: 115, label: 'palm'),
      MapObstacle(x: 3080, y: 2320, width: 54, height: 54, type: ObstacleType.tree, height3d: 110, label: 'palm'),
      MapObstacle(x: 1790, y: 2430, width: 52, height: 52, type: ObstacleType.tree, height3d: 106, label: 'palm'),
      MapObstacle(x: 2560, y: 2430, width: 52, height: 52, type: ObstacleType.tree, height3d: 109, label: 'palm'),
      // Outer Open-World Desert Palm Oases & Acacia Trees BEYOND THE COMPOUND WALLS!
      MapObstacle(x: 1980, y: 2740, width: 54, height: 54, type: ObstacleType.tree, height3d: 122, label: 'palm'),
      MapObstacle(x: 2370, y: 2740, width: 54, height: 54, type: ObstacleType.tree, height3d: 116, label: 'palm'),
      MapObstacle(x: 2160, y: 3040, width: 58, height: 58, type: ObstacleType.tree, height3d: 126, label: 'palm'),
      MapObstacle(x: 1620, y: 2920, width: 58, height: 58, type: ObstacleType.tree, height3d: 94, label: 'acacia'),
      MapObstacle(x: 2780, y: 2940, width: 58, height: 58, type: ObstacleType.tree, height3d: 96, label: 'acacia'),
      MapObstacle(x: 1980, y: 580, width: 54, height: 54, type: ObstacleType.tree, height3d: 118, label: 'palm'),
      MapObstacle(x: 2370, y: 580, width: 54, height: 54, type: ObstacleType.tree, height3d: 124, label: 'palm'),
      MapObstacle(x: 1480, y: 420, width: 58, height: 58, type: ObstacleType.tree, height3d: 92, label: 'acacia'),
      MapObstacle(x: 2880, y: 440, width: 58, height: 58, type: ObstacleType.tree, height3d: 98, label: 'acacia'),
      MapObstacle(x: 780, y: 1480, width: 54, height: 54, type: ObstacleType.tree, height3d: 118, label: 'palm'),
      MapObstacle(x: 780, y: 1880, width: 54, height: 54, type: ObstacleType.tree, height3d: 112, label: 'palm'),
      MapObstacle(x: 520, y: 1320, width: 58, height: 58, type: ObstacleType.tree, height3d: 94, label: 'acacia'),
      MapObstacle(x: 520, y: 2040, width: 58, height: 58, type: ObstacleType.tree, height3d: 98, label: 'acacia'),
      MapObstacle(x: 3580, y: 1480, width: 54, height: 54, type: ObstacleType.tree, height3d: 120, label: 'palm'),
      MapObstacle(x: 3580, y: 1880, width: 54, height: 54, type: ObstacleType.tree, height3d: 116, label: 'palm'),
      MapObstacle(x: 3860, y: 1340, width: 56, height: 56, type: ObstacleType.tree, height3d: 124, label: 'palm'),
      MapObstacle(x: 3860, y: 2040, width: 56, height: 56, type: ObstacleType.tree, height3d: 118, label: 'palm'),
    ],
  );

  /// Map 2: Expansive 4400x3400 Industrial Tactical Port with Open Harbor Gates,
  /// Enterable 2-Story Windowed HQ + Signboard, Pine/Courtyard Trees & Outer Hills!
  static const oldDepot = GameMap(
    id: 'old_depot',
    width: 4400,
    height: 3400,
    groundColorHex: 0xFF282E2D,
    gridColorHex: 0xFF353D3C,
    spawns: [
      SpawnPoint(2190, 2040, -1.57),
      SpawnPoint(2210, 1340, 1.57),
      SpawnPoint(1500, 1700, 0.0),
      SpawnPoint(2900, 1700, 3.14),
      SpawnPoint(1600, 1180, 0.7),
      SpawnPoint(2800, 1180, 2.4),
      SpawnPoint(1600, 2220, -0.7),
      SpawnPoint(2800, 2220, -2.4),
    ],
    pickupSpawns: [
      PickupSpawnPoint(2200, 1700, 'gold'),
      PickupSpawnPoint(2200, 1160, 'armor'),
      PickupSpawnPoint(2200, 2240, 'medkit'),
      PickupSpawnPoint(1600, 1700, 'boost'),
      PickupSpawnPoint(2800, 1700, 'boost'),
      PickupSpawnPoint(620, 1700, 'gold'),
      PickupSpawnPoint(3780, 1700, 'gold'),
    ],
    obstacles: [
      // Open-Gate Harbor Perimeter Fence (x:1000..3400, y:800..2600)
      MapObstacle(x: 1000, y: 800, width: 1060, height: 26, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 2340, y: 800, width: 1060, height: 26, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 1000, y: 2574, width: 1060, height: 26, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 2340, y: 2574, width: 1060, height: 26, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 1000, y: 800, width: 26, height: 780, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 1000, y: 1820, width: 26, height: 780, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 3374, y: 800, width: 26, height: 780, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 3374, y: 1820, width: 26, height: 780, type: ObstacleType.wall, height3d: 50),

      // Central Enterable 2-Story Windowed Command Hangar + Signboard!
      MapObstacle(x: 2020, y: 1580, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2250, y: 1580, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2020, y: 1802, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2250, y: 1802, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2020, y: 1580, width: 18, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2362, y: 1580, width: 18, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 2020, y: 1580, width: 360, height: 240, type: ObstacleType.platform, height3d: 54, label: 'ميدان نواف فراج العنزي'),
      // 2nd Floor Shooting Windows
      MapObstacle(x: 2020, y: 1806, width: 360, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 2020, y: 1806, width: 44, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 2336, y: 1806, width: 44, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 2020, y: 1580, width: 360, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 2020, y: 1580, width: 44, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 2336, y: 1580, width: 44, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 2016, y: 1576, width: 368, height: 248, type: ObstacleType.roof, baseZ: 100, height3d: 8),
      MapObstacle(x: 1890, y: 1655, width: 130, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 2380, y: 1655, width: 130, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 2045, y: 1818, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 112, height3d: 42, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 2045, y: 1572, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 112, height3d: 42, label: 'ميدان نواف فراج العنزي'),

      // North & South Concrete Trenches
      MapObstacle(x: 1780, y: 1140, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),
      MapObstacle(x: 1780, y: 2184, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),

      // 2 Enterable 2-Story Windowed Warehouses
      MapObstacle(x: 1340, y: 1140, width: 220, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1340, y: 1324, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1490, y: 1324, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1340, y: 1140, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1544, y: 1140, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1340, y: 1140, width: 220, height: 200, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 1340, y: 1326, width: 220, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 1336, y: 1136, width: 228, height: 208, type: ObstacleType.roof, baseZ: 96, height3d: 8),
      MapObstacle(x: 1560, y: 1200, width: 110, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),

      MapObstacle(x: 2840, y: 2244, width: 220, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2840, y: 2060, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2990, y: 2060, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2840, y: 2060, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 3044, y: 2060, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2840, y: 2060, width: 220, height: 200, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 2840, y: 2060, width: 220, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 2836, y: 2056, width: 228, height: 208, type: ObstacleType.roof, baseZ: 96, height3d: 8),
      MapObstacle(x: 2730, y: 2120, width: 110, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),

      // Cargo Containers
      MapObstacle(x: 1680, y: 1380, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 2530, y: 1380, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 1680, y: 1956, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 2530, y: 1956, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 1340, y: 1540, width: 72, height: 160, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 2988, y: 1700, width: 72, height: 160, type: ObstacleType.crate, height3d: 44),

      // Tactical Pine / Forest Trees inside & outside harbor walls
      MapObstacle(x: 1920, y: 1875, width: 54, height: 54, type: ObstacleType.tree, height3d: 112, label: 'pine'),
      MapObstacle(x: 2430, y: 1875, width: 54, height: 54, type: ObstacleType.tree, height3d: 118, label: 'pine'),
      MapObstacle(x: 1180, y: 1460, width: 56, height: 56, type: ObstacleType.tree, height3d: 114, label: 'pine'),
      MapObstacle(x: 3180, y: 1460, width: 56, height: 56, type: ObstacleType.tree, height3d: 120, label: 'pine'),
      MapObstacle(x: 740, y: 1500, width: 58, height: 58, type: ObstacleType.tree, height3d: 126, label: 'pine'),
      MapObstacle(x: 740, y: 1900, width: 58, height: 58, type: ObstacleType.tree, height3d: 122, label: 'pine'),
      MapObstacle(x: 3640, y: 1500, width: 58, height: 58, type: ObstacleType.tree, height3d: 124, label: 'pine'),
      MapObstacle(x: 3640, y: 1900, width: 58, height: 58, type: ObstacleType.tree, height3d: 120, label: 'pine'),
      MapObstacle(x: 1960, y: 540, width: 58, height: 58, type: ObstacleType.tree, height3d: 128, label: 'pine'),
      MapObstacle(x: 2400, y: 540, width: 58, height: 58, type: ObstacleType.tree, height3d: 124, label: 'pine'),
      MapObstacle(x: 1960, y: 2820, width: 58, height: 58, type: ObstacleType.tree, height3d: 122, label: 'pine'),
      MapObstacle(x: 2400, y: 2820, width: 58, height: 58, type: ObstacleType.tree, height3d: 126, label: 'pine'),

      // Bushes
      MapObstacle(x: 1500, y: 1430, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 2800, y: 1430, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1500, y: 1886, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 2800, y: 1886, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
    ],
  );
}
