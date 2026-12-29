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
  /// - Completely level inside the central compound around (10000, 10000) so buildings & stairs sit flush.
  /// - Vast rolling desert dunes, wide valleys, and gradual sniper ridges extending 10,000 units in EVERY direction!
  double terrainHeight(double x, double y) {
    final cx = width * 0.5;
    final cy = height * 0.5;
    if (id == 'old_depot') {
      final dx = (x - cx) / 1600.0;
      final dy = (y - cy) / 1600.0;
      final r2 = dx * dx + dy * dy;
      final blend = (math.max(0.0, r2 - 0.85) * 0.35).clamp(0.0, 1.0);
      final hills = (math.sin(x * 0.00095) * math.cos(y * 0.00105) * 42.0 +
              math.sin((x - y) * 0.00065) * 24.0) *
          blend;
      return hills;
    }
    // Massive 20,000x20,000 Open Desert: flat central base, natural sweeping Arabian dunes far outside!
    final dx = (x - cx) / 1550.0;
    final dy = (y - cy) / 1350.0;
    final r2 = dx * dx + dy * dy;
    final flatBlend = (math.max(0.0, r2 - 0.85) * 0.38).clamp(0.0, 1.0);
    final h1 = math.sin(x * 0.00095) * math.cos(y * 0.00105) * 46.0;
    final h2 = math.sin((x + y) * 0.00062) * 28.0;
    final h3 = math.cos(x * 0.0024 - y * 0.0021) * 11.0;
    return (h1 + h2 + h3) * flatBlend;
  }

  /// Exact walkable vertical height supporting 2-story & 3-story windowed buildings,
  /// smooth staircases (up AND down!), elevated sniper terraces, and trenches!
  double surfaceHeight(double x, double y, {double? currentZ}) {
    final base = terrainHeight(x, y);
    double? bestRampZ;
    double bestRampDiff = double.infinity;
    double? floorHeight;

    // 1. Check walkable staircases FIRST (generous 34-unit vertical catch for seamless transitions!)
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
      if (rayZ >= obsBottom - 1.2 && rayZ <= obsTop + 1.2) {
        return false;
      }
    }
    return true;
  }

  /// Checks whether a 3D bullet ray hits a solid obstacle OR terrain hills; returns fraction t in [0,1] or null.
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
      if (rayZ >= obsBottom - 1.2 && rayZ <= obsTop + 1.2) {
        if (bestT == null || t < bestT) bestT = t;
      }
    }

    // Also test against rolling terrain hills so bullets stop cleanly in sand dunes!
    final dist = math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));
    final samples = (dist / 80.0).ceil().clamp(6, 48);
    final maxSampleT = bestT ?? 1.0;
    for (var s = 1; s <= samples; s++) {
      final t = (s / samples) * maxSampleT;
      final sx = x1 + (x2 - x1) * t;
      final sy = y1 + (y2 - y1) * t;
      final sz = eye1 + (eye2 - eye1) * t;
      if (sz <= terrainHeight(sx, sy) + 0.5) {
        if (bestT == null || t < bestT) bestT = t;
        break;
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
    var nx = x.clamp(radius + 25, width - radius - 25);
    var ny = y.clamp(radius + 25, height - radius - 25);

    for (var iter = 0; iter < 3; iter++) {
      for (final obs in obstacles) {
        if (!obs.blocksMovement) continue;

        if (playerZ != null) {
          final gZ = terrainHeight(obs.centerX, obs.centerY);
          final obsBottom = gZ + obs.baseZ;
          final obsTop = gZ + obs.baseZ + obs.height3d;
          if (playerZ >= obsTop - 16.0 || playerZ + 28.0 <= obsBottom + 2.0) {
            continue;
          }
        }

        // Thin trunk collision for realistic trees so players walk smoothly under palm fronds
        final double left;
        final double right;
        final double top;
        final double bottom;
        if (obs.type == ObstacleType.tree) {
          left = obs.centerX - 8.5;
          right = obs.centerX + 8.5;
          top = obs.centerY - 8.5;
          bottom = obs.centerY + 8.5;
        } else {
          left = obs.x;
          right = obs.right;
          top = obs.y;
          bottom = obs.bottom;
        }

        final closestX = nx.clamp(left, right);
        final closestY = ny.clamp(top, bottom);
        final dx = nx - closestX;
        final dy = ny - closestY;
        final distSq = dx * dx + dy * dy;

        if (distSq < radius * radius) {
          final dist = math.sqrt(distSq);
          if (dist > 0.0001) {
            final overlap = radius - dist;
            nx += (dx / dist) * overlap;
            ny += (dy / dist) * overlap;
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
      nx = nx.clamp(radius + 25, width - radius - 25);
      ny = ny.clamp(radius + 25, height - radius - 25);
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

  /// Map 1: MASSIVE 20,000 × 20,000 Open Desert World!
  /// Center at (10000, 10000) -> roam 10,000 units freely in EVERY direction!
  /// - Open-Access Military Compound (x: 8800..11200, y: 9100..10900) with HUGE 500-unit open road approaches
  ///   + wide corner breaches so exiting into the endless desert is effortless from anywhere!
  /// - Grand 3-Story Central HQ «ميدان نواف فراج العنزي» (520x380, Ground -> +58 -> +116)
  /// - 2 Large 3-Story Sniper Apartment Towers + 2 Large 2-Story Windowed Villas inside base
  /// - 6 Remote 2-Story Sniper Outposts scattered 2,500 to 7,500 units away across outer dunes & oases!
  static const desertOutpost = GameMap(
    id: 'desert_outpost',
    width: 20000,
    height: 20000,
    groundColorHex: 0xFF3E3524,
    gridColorHex: 0xFF4F432E,
    spawns: [
      // P1 spawns right in front of the Grand 3-Story «ميدان نواف فراج العنزي» HQ looking North!
      SpawnPoint(9990, 10460, -1.57),
      SpawnPoint(10010, 9540, 1.57),
      SpawnPoint(9300, 10000, 0.0),
      SpawnPoint(10700, 10000, 3.14),
      SpawnPoint(9420, 9440, 0.7),
      SpawnPoint(10580, 9440, 2.4),
      SpawnPoint(9420, 10560, -0.7),
      SpawnPoint(10580, 10560, -2.4),
    ],
    pickupSpawns: [
      PickupSpawnPoint(9920, 10000, 'gold'), // Inside HQ
      PickupSpawnPoint(10000, 9480, 'medkit'), // North Trench
      PickupSpawnPoint(10000, 10520, 'armor'), // South Trench
      PickupSpawnPoint(9400, 10000, 'boost'), // West Courtyard
      PickupSpawnPoint(10600, 10000, 'boost'), // East Courtyard
      PickupSpawnPoint(9280, 9500, 'gold'), // NW 3-Story Tower
      PickupSpawnPoint(10720, 10500, 'gold'), // SE 3-Story Tower
      // Far outer desert high-value supply crates (thousands of units from HQ!)
      PickupSpawnPoint(6200, 10000, 'gold'), // West Ridge Outpost (3,800u away)
      PickupSpawnPoint(13800, 10000, 'gold'), // East Oasis Fortress (3,800u away)
      PickupSpawnPoint(10000, 6200, 'armor'), // North Canyon Tower (3,800u away)
      PickupSpawnPoint(10000, 13800, 'medkit'), // South Dune Oasis (3,800u away)
      PickupSpawnPoint(3200, 10000, 'gold'), // Deep West Desert Base (6,800u away!)
      PickupSpawnPoint(16800, 10000, 'gold'), // Deep East Desert Base (6,800u away!)
    ],
    obstacles: [
      // =========================================================================
      // OPEN-ACCESS COMPOUND PERIMETER (x: 8800..11200, y: 9100..10900)
      // HUGE 500-unit Road Gates + Wide Corner Openings — ZERO feeling of being trapped!
      // =========================================================================
      // North Wall segments (500u central road open x: 9750..10250 + corner roads open!)
      MapObstacle(x: 9020, y: 9100, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 10250, y: 9100, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      // South Wall segments (500u central road open x: 9750..10250 + corner roads open!)
      MapObstacle(x: 9020, y: 10872, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 10250, y: 10872, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      // West Wall segments (500u central road open y: 9750..10250 + corner roads open!)
      MapObstacle(x: 8800, y: 9280, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 8800, y: 10250, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),
      // East Wall segments (500u central road open y: 9750..10250 + corner roads open!)
      MapObstacle(x: 11172, y: 9280, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 11172, y: 10250, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),

      // =========================================================================
      // GRAND 3-STORY ENTERABLE COMMAND HQ: «ميدان نواف فراج العنزي»
      // Footprint: x: 9740..10260 (520w), y: 9810..10190 (380h)
      // - FLOOR 1 (0) -> FLOOR 2 (+58) -> FLOOR 3 (+116) with 100% open snag-free staircases!
      // =========================================================================
      MapObstacle(x: 9740, y: 9810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 9810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 10172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      // West Ground Wall SPLIT around West staircase landing (y: 9940..10060 COMPLETELY OPEN!)
      MapObstacle(x: 9740, y: 9810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      // East Ground Wall SPLIT around East staircase landing (y: 9940..10060 COMPLETELY OPEN!)
      MapObstacle(x: 10242, y: 9810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10242, y: 10060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),

      // FLOOR 2 Walkable Slab (+58)
      MapObstacle(x: 9740, y: 9810, width: 520, height: 380, type: ObstacleType.platform, height3d: 58, label: 'ميدان نواف فراج العنزي'),
      // FLOOR 1 -> FLOOR 2 Wide Exterior Staircases (extend +14 onto Floor 2 landing!)
      MapObstacle(x: 9570, y: 9945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.posX),
      MapObstacle(x: 10246, y: 9945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.negX),

      // FLOOR 2 South & North Panoramic Shooting Windows
      MapObstacle(x: 9740, y: 10176, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 9740, y: 10176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 9900, y: 10176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 10060, y: 10176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 9740, y: 10176, width: 362, height: 14, type: ObstacleType.wall, baseZ: 104, height3d: 12),

      MapObstacle(x: 9740, y: 9810, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 9900, y: 9810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 10060, y: 9810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 76, height3d: 28),
      MapObstacle(x: 9740, y: 9810, width: 362, height: 14, type: ObstacleType.wall, baseZ: 104, height3d: 12),

      MapObstacle(x: 9740, y: 9810, width: 14, height: 130, type: ObstacleType.wall, baseZ: 58, height3d: 58),
      MapObstacle(x: 9740, y: 10060, width: 14, height: 130, type: ObstacleType.wall, baseZ: 58, height3d: 58),

      // FLOOR 3 Walkable High Sniper Command Deck (+116)
      MapObstacle(x: 9740, y: 9810, width: 360, height: 380, type: ObstacleType.platform, baseZ: 58, height3d: 58, label: 'الدور الثالث - القيادة'),
      // FLOOR 2 -> FLOOR 3 Wide Concrete Staircase on open East Terrace (+58 -> +116!)
      MapObstacle(x: 10086, y: 9845, width: 164, height: 100, type: ObstacleType.ramp, baseZ: 58, height3d: 58, rampDir: RampDir.negX),

      // FLOOR 3 Panoramic Shooting Windows + Shaded Overhead Roof Canopy!
      MapObstacle(x: 9740, y: 10176, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9740, y: 10176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 9900, y: 10176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 10058, y: 10176, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 9740, y: 10176, width: 360, height: 14, type: ObstacleType.wall, baseZ: 162, height3d: 10),

      MapObstacle(x: 9740, y: 9810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 9900, y: 9810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 10058, y: 9810, width: 42, height: 14, type: ObstacleType.wall, baseZ: 134, height3d: 28),
      MapObstacle(x: 9740, y: 9810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 162, height3d: 10),

      MapObstacle(x: 9740, y: 9810, width: 14, height: 380, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9736, y: 9806, width: 368, height: 388, type: ObstacleType.roof, baseZ: 172, height3d: 8, label: 'سقف القيادة'),

      // Grand Illuminated Arabic Signboard «ميدان نواف فراج العنزي» crowning the 3-Story HQ!
      MapObstacle(x: 9765, y: 10188, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 184, height3d: 44, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 9765, y: 9802, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 184, height3d: 44, label: 'ميدان نواف فراج العنزي'),

      // =========================================================================
      // 2 LARGE 3-STORY SNIPER APARTMENT TOWERS INSIDE COMPOUND (NW & SE!)
      // =========================================================================
      // 1) NW 3-Story Sniper Tower (x: 9100..9440, y: 9360..9640)
      MapObstacle(x: 9100, y: 9360, width: 340, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 9100, y: 9624, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 9330, y: 9624, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 9100, y: 9360, width: 16, height: 280, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 9424, y: 9360, width: 16, height: 90, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 9424, y: 9560, width: 16, height: 80, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 9100, y: 9360, width: 340, height: 280, type: ObstacleType.platform, height3d: 56, label: 'برج الشمال الغربي'),
      MapObstacle(x: 9426, y: 9455, width: 160, height: 100, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.negX),
      MapObstacle(x: 9100, y: 9626, width: 340, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      MapObstacle(x: 9100, y: 9626, width: 44, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 28),
      MapObstacle(x: 9250, y: 9626, width: 44, height: 14, type: ObstacleType.wall, baseZ: 74, height3d: 28),
      MapObstacle(x: 9100, y: 9360, width: 220, height: 280, type: ObstacleType.platform, baseZ: 56, height3d: 56),
      MapObstacle(x: 9306, y: 9376, width: 130, height: 80, type: ObstacleType.ramp, baseZ: 56, height3d: 56, rampDir: RampDir.negX),
      MapObstacle(x: 9100, y: 9626, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 9100, y: 9360, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 9096, y: 9356, width: 228, height: 288, type: ObstacleType.roof, baseZ: 162, height3d: 8),

      // 2) SE 3-Story Sniper Tower (x: 10560..10900, y: 10360..10640)
      MapObstacle(x: 10560, y: 10624, width: 340, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 10560, y: 10360, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 10790, y: 10360, width: 110, height: 16, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 10884, y: 10360, width: 16, height: 280, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 10560, y: 10360, width: 16, height: 90, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 10560, y: 10560, width: 16, height: 80, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 10560, y: 10360, width: 340, height: 280, type: ObstacleType.platform, height3d: 56, label: 'برج الجنوب الشرقي'),
      MapObstacle(x: 10414, y: 10455, width: 160, height: 100, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.posX),
      MapObstacle(x: 10560, y: 10360, width: 340, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      MapObstacle(x: 10680, y: 10360, width: 220, height: 280, type: ObstacleType.platform, baseZ: 56, height3d: 56),
      MapObstacle(x: 10564, y: 10376, width: 130, height: 80, type: ObstacleType.ramp, baseZ: 56, height3d: 56, rampDir: RampDir.posX),
      MapObstacle(x: 10680, y: 10360, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 10680, y: 10626, width: 220, height: 14, type: ObstacleType.wall, baseZ: 112, height3d: 18),
      MapObstacle(x: 10676, y: 10356, width: 228, height: 288, type: ObstacleType.roof, baseZ: 162, height3d: 8),

      // =========================================================================
      // 2 LARGE 2-STORY WINDOWED VILLAS INSIDE COMPOUND (NE & SW!)
      // =========================================================================
      MapObstacle(x: 10600, y: 9380, width: 300, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10600, y: 9604, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10800, y: 9604, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10884, y: 9380, width: 16, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10600, y: 9380, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10600, y: 9550, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10600, y: 9380, width: 300, height: 240, type: ObstacleType.platform, height3d: 54, label: 'ثكنة الشمال الشرقي'),
      MapObstacle(x: 10460, y: 9455, width: 154, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 10600, y: 9606, width: 300, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 10600, y: 9606, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 10854, y: 9606, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 10596, y: 9376, width: 308, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      MapObstacle(x: 9100, y: 10380, width: 300, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9100, y: 10604, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9300, y: 10604, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9100, y: 10380, width: 16, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9384, y: 10380, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9384, y: 10550, width: 16, height: 70, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9100, y: 10380, width: 300, height: 240, type: ObstacleType.platform, height3d: 54, label: 'مبنى الجنوب الغربي'),
      MapObstacle(x: 9386, y: 10455, width: 154, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 9100, y: 10380, width: 300, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 9100, y: 10380, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 9354, y: 10380, width: 46, height: 14, type: ObstacleType.wall, baseZ: 72, height3d: 26),
      MapObstacle(x: 9096, y: 10376, width: 308, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // =========================================================================
      // 6 REMOTE 2-STORY SNIPER OUTPOSTS SCATTERED FAR ACROSS THE 20,000×20,000 DESERT!
      // =========================================================================
      // 1) West Desert Ridge Outpost (3,800 units West of HQ!)
      MapObstacle(x: 6070, y: 9880, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 6070, y: 10104, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 6070, y: 9880, width: 260, height: 240, type: ObstacleType.platform, height3d: 54, label: 'مرصد الصحراء الغربي'),
      MapObstacle(x: 5920, y: 9955, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 6316, y: 9880, width: 14, height: 240, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 6066, y: 9876, width: 268, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 2) East Oasis Fortress (3,800 units East of HQ!)
      MapObstacle(x: 13670, y: 9880, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 13670, y: 10104, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 13670, y: 9880, width: 260, height: 240, type: ObstacleType.platform, height3d: 54, label: 'مرصد الواحة الشرقي'),
      MapObstacle(x: 13916, y: 9955, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 13670, y: 9880, width: 14, height: 240, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 13666, y: 9876, width: 268, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 3) North Canyon Overlook (3,800 units North of HQ!)
      MapObstacle(x: 9870, y: 6080, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9870, y: 6080, width: 16, height: 220, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9870, y: 6080, width: 260, height: 220, type: ObstacleType.platform, height3d: 54, label: 'مرصد الوادي الشمالي'),
      MapObstacle(x: 10116, y: 6145, width: 160, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 9870, y: 6286, width: 260, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 9866, y: 6076, width: 268, height: 228, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 4) South Dune Oasis Tower (3,800 units South of HQ!)
      MapObstacle(x: 9870, y: 13700, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10114, y: 13700, width: 16, height: 220, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9870, y: 13700, width: 260, height: 220, type: ObstacleType.platform, height3d: 54, label: 'مرصد الكثبان الجنوبي'),
      MapObstacle(x: 9724, y: 13765, width: 160, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 9870, y: 13700, width: 260, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 9866, y: 13696, width: 268, height: 228, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 5) Deep West Frontier Outpost (6,800 units West of HQ!)
      MapObstacle(x: 3070, y: 9880, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3070, y: 10104, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 3070, y: 9880, width: 260, height: 240, type: ObstacleType.platform, height3d: 54, label: 'قاعدة الحدود الغربية'),
      MapObstacle(x: 2920, y: 9955, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 3316, y: 9880, width: 14, height: 240, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 3066, y: 9876, width: 268, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // 6) Deep East Frontier Outpost (6,800 units East of HQ!)
      MapObstacle(x: 16670, y: 9880, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 16670, y: 10104, width: 260, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 16670, y: 9880, width: 260, height: 240, type: ObstacleType.platform, height3d: 54, label: 'قاعدة الحدود الشرقية'),
      MapObstacle(x: 16916, y: 9955, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 16670, y: 9880, width: 14, height: 240, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 16666, y: 9876, width: 268, height: 248, type: ObstacleType.roof, baseZ: 98, height3d: 8),

      // --- DUG-OUT MILITARY TRENCHES ---
      MapObstacle(x: 9660, y: 9445, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الشمال'),
      MapObstacle(x: 9660, y: 10480, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الجنوب'),
      MapObstacle(x: 9450, y: 9840, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),
      MapObstacle(x: 10478, y: 9840, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),

      // --- TACTICAL COVER WALLS, CRATES, ROCKS & OASIS BUSHES ---
      MapObstacle(x: 9640, y: 9650, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 10180, y: 9650, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 9640, y: 10326, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),
      MapObstacle(x: 10180, y: 10326, width: 180, height: 24, type: ObstacleType.wall, height3d: 32),

      MapObstacle(x: 9320, y: 9840, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 10616, y: 9840, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 9320, y: 10102, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 10616, y: 10102, width: 64, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 9780, y: 9260, width: 74, height: 58, type: ObstacleType.crate, height3d: 34),
      MapObstacle(x: 10150, y: 10680, width: 74, height: 58, type: ObstacleType.crate, height3d: 34),

      // Desert Boulders & Sniper Cover Rocks across the vast 20,000×20,000 valley
      MapObstacle(x: 9000, y: 9740, width: 88, height: 78, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 10920, y: 9740, width: 88, height: 78, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 7800, y: 9520, width: 140, height: 110, type: ObstacleType.rock, height3d: 72),
      MapObstacle(x: 12100, y: 9520, width: 140, height: 110, type: ObstacleType.rock, height3d: 72),
      MapObstacle(x: 7800, y: 10420, width: 140, height: 110, type: ObstacleType.rock, height3d: 68),
      MapObstacle(x: 12100, y: 10420, width: 140, height: 110, type: ObstacleType.rock, height3d: 68),
      MapObstacle(x: 5200, y: 7400, width: 190, height: 145, type: ObstacleType.rock, height3d: 96),
      MapObstacle(x: 14600, y: 7400, width: 190, height: 145, type: ObstacleType.rock, height3d: 96),
      MapObstacle(x: 5200, y: 12400, width: 190, height: 145, type: ObstacleType.rock, height3d: 92),
      MapObstacle(x: 14600, y: 12400, width: 190, height: 145, type: ObstacleType.rock, height3d: 92),
      MapObstacle(x: 9520, y: 7600, width: 160, height: 120, type: ObstacleType.rock, height3d: 78),
      MapObstacle(x: 10320, y: 12200, width: 160, height: 120, type: ObstacleType.rock, height3d: 78),

      // Bushes (Hiding Spots)
      MapObstacle(x: 9200, y: 9740, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 10700, y: 9740, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 9200, y: 10180, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 10700, y: 10180, width: 104, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 7400, y: 9960, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 12500, y: 9960, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 9940, y: 7400, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 9940, y: 12500, width: 120, height: 96, type: ObstacleType.bush, height3d: 30),

      // =========================================================================
      // 42 REALISTIC 3D DATE PALM & DESERT ACACIA TREES (Compound + 20km Desert Oases!)
      // =========================================================================
      MapObstacle(x: 9630, y: 10240, width: 54, height: 54, type: ObstacleType.tree, height3d: 124, label: 'palm'),
      MapObstacle(x: 10320, y: 10240, width: 54, height: 54, type: ObstacleType.tree, height3d: 132, label: 'palm'),
      MapObstacle(x: 9630, y: 9710, width: 54, height: 54, type: ObstacleType.tree, height3d: 118, label: 'palm'),
      MapObstacle(x: 10320, y: 9710, width: 54, height: 54, type: ObstacleType.tree, height3d: 126, label: 'palm'),
      MapObstacle(x: 8960, y: 9260, width: 56, height: 56, type: ObstacleType.tree, height3d: 128, label: 'palm'),
      MapObstacle(x: 10980, y: 9260, width: 56, height: 56, type: ObstacleType.tree, height3d: 130, label: 'palm'),
      MapObstacle(x: 8960, y: 10700, width: 56, height: 56, type: ObstacleType.tree, height3d: 122, label: 'palm'),
      MapObstacle(x: 10980, y: 10700, width: 56, height: 56, type: ObstacleType.tree, height3d: 125, label: 'palm'),
      MapObstacle(x: 8920, y: 9980, width: 58, height: 58, type: ObstacleType.tree, height3d: 102, label: 'acacia'),
      MapObstacle(x: 11020, y: 9980, width: 58, height: 58, type: ObstacleType.tree, height3d: 106, label: 'acacia'),
      // Outer Oases & Frontier Trails
      MapObstacle(x: 9740, y: 11250, width: 56, height: 56, type: ObstacleType.tree, height3d: 134, label: 'palm'),
      MapObstacle(x: 10220, y: 11250, width: 56, height: 56, type: ObstacleType.tree, height3d: 128, label: 'palm'),
      MapObstacle(x: 9960, y: 12600, width: 60, height: 60, type: ObstacleType.tree, height3d: 140, label: 'palm'),
      MapObstacle(x: 8600, y: 12100, width: 60, height: 60, type: ObstacleType.tree, height3d: 104, label: 'acacia'),
      MapObstacle(x: 11400, y: 12100, width: 60, height: 60, type: ObstacleType.tree, height3d: 106, label: 'acacia'),
      MapObstacle(x: 9740, y: 8700, width: 56, height: 56, type: ObstacleType.tree, height3d: 130, label: 'palm'),
      MapObstacle(x: 10220, y: 8700, width: 56, height: 56, type: ObstacleType.tree, height3d: 136, label: 'palm'),
      MapObstacle(x: 8600, y: 7800, width: 60, height: 60, type: ObstacleType.tree, height3d: 104, label: 'acacia'),
      MapObstacle(x: 11400, y: 7800, width: 60, height: 60, type: ObstacleType.tree, height3d: 108, label: 'acacia'),
      MapObstacle(x: 8200, y: 9780, width: 56, height: 56, type: ObstacleType.tree, height3d: 128, label: 'palm'),
      MapObstacle(x: 8200, y: 10180, width: 56, height: 56, type: ObstacleType.tree, height3d: 124, label: 'palm'),
      MapObstacle(x: 6600, y: 9740, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'palm'),
      MapObstacle(x: 6600, y: 10240, width: 60, height: 60, type: ObstacleType.tree, height3d: 132, label: 'palm'),
      MapObstacle(x: 4200, y: 9560, width: 62, height: 62, type: ObstacleType.tree, height3d: 108, label: 'acacia'),
      MapObstacle(x: 4200, y: 10440, width: 62, height: 62, type: ObstacleType.tree, height3d: 110, label: 'acacia'),
      MapObstacle(x: 11800, y: 9780, width: 56, height: 56, type: ObstacleType.tree, height3d: 130, label: 'palm'),
      MapObstacle(x: 11800, y: 10180, width: 56, height: 56, type: ObstacleType.tree, height3d: 126, label: 'palm'),
      MapObstacle(x: 13400, y: 9740, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'palm'),
      MapObstacle(x: 13400, y: 10240, width: 60, height: 60, type: ObstacleType.tree, height3d: 134, label: 'palm'),
      MapObstacle(x: 15800, y: 9560, width: 62, height: 62, type: ObstacleType.tree, height3d: 140, label: 'palm'),
      MapObstacle(x: 15800, y: 10440, width: 62, height: 62, type: ObstacleType.tree, height3d: 134, label: 'palm'),
      MapObstacle(x: 9700, y: 5700, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'palm'),
      MapObstacle(x: 10300, y: 5700, width: 60, height: 60, type: ObstacleType.tree, height3d: 132, label: 'palm'),
      MapObstacle(x: 9700, y: 14200, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'palm'),
      MapObstacle(x: 10300, y: 14200, width: 60, height: 60, type: ObstacleType.tree, height3d: 134, label: 'palm'),
    ],
  );

  /// Map 2: Massive 20,000 × 20,000 Industrial Tactical Port with 3-Story Command Hangar!
  static const oldDepot = GameMap(
    id: 'old_depot',
    width: 20000,
    height: 20000,
    groundColorHex: 0xFF282E2D,
    gridColorHex: 0xFF353D3C,
    spawns: [
      SpawnPoint(9990, 10460, -1.57),
      SpawnPoint(10010, 9540, 1.57),
      SpawnPoint(9300, 10000, 0.0),
      SpawnPoint(10700, 10000, 3.14),
      SpawnPoint(9420, 9440, 0.7),
      SpawnPoint(10580, 9440, 2.4),
      SpawnPoint(9420, 10560, -0.7),
      SpawnPoint(10580, 10560, -2.4),
    ],
    pickupSpawns: [
      PickupSpawnPoint(9920, 10000, 'gold'),
      PickupSpawnPoint(10000, 9480, 'armor'),
      PickupSpawnPoint(10000, 10520, 'medkit'),
      PickupSpawnPoint(9400, 10000, 'boost'),
      PickupSpawnPoint(10600, 10000, 'boost'),
      PickupSpawnPoint(6200, 10000, 'gold'),
      PickupSpawnPoint(13800, 10000, 'gold'),
    ],
    obstacles: [
      // Wide-Open Harbor Perimeter Fence
      MapObstacle(x: 9020, y: 9100, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 10250, y: 9100, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 9020, y: 10872, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 10250, y: 10872, width: 730, height: 28, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 8800, y: 9280, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 8800, y: 10250, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 11172, y: 9280, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 11172, y: 10250, width: 28, height: 470, type: ObstacleType.wall, height3d: 48),

      // Central 3-Story Windowed Command Hangar
      MapObstacle(x: 9740, y: 9810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 9810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 10172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 9810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10242, y: 9810, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10242, y: 10060, width: 18, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 9810, width: 520, height: 380, type: ObstacleType.platform, height3d: 58, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 9570, y: 9945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.posX),
      MapObstacle(x: 10246, y: 9945, width: 184, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 9740, y: 10176, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 360, height: 380, type: ObstacleType.platform, baseZ: 58, height3d: 58),
      MapObstacle(x: 10086, y: 9845, width: 164, height: 100, type: ObstacleType.ramp, baseZ: 58, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 9740, y: 10176, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9736, y: 9806, width: 368, height: 388, type: ObstacleType.roof, baseZ: 170, height3d: 8, label: 'سقف القيادة'),
      MapObstacle(x: 9765, y: 10188, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 9765, y: 9802, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),

      // North & South Concrete Trenches
      MapObstacle(x: 9580, y: 9440, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),
      MapObstacle(x: 9580, y: 10484, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),

      // Cargo Containers
      MapObstacle(x: 9420, y: 9680, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 10390, y: 9680, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 9420, y: 10256, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 10390, y: 10256, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),

      // Pine Forests inside & far across the 20km hills
      MapObstacle(x: 9630, y: 10240, width: 56, height: 56, type: ObstacleType.tree, height3d: 126, label: 'pine'),
      MapObstacle(x: 10320, y: 10240, width: 56, height: 56, type: ObstacleType.tree, height3d: 132, label: 'pine'),
      MapObstacle(x: 7800, y: 9740, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'pine'),
      MapObstacle(x: 7800, y: 10240, width: 60, height: 60, type: ObstacleType.tree, height3d: 134, label: 'pine'),
      MapObstacle(x: 12200, y: 9740, width: 60, height: 60, type: ObstacleType.tree, height3d: 140, label: 'pine'),
      MapObstacle(x: 12200, y: 10240, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'pine'),
      MapObstacle(x: 5800, y: 9960, width: 62, height: 62, type: ObstacleType.tree, height3d: 144, label: 'pine'),
      MapObstacle(x: 14200, y: 9960, width: 62, height: 62, type: ObstacleType.tree, height3d: 142, label: 'pine'),
      MapObstacle(x: 9800, y: 6500, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'pine'),
      MapObstacle(x: 10200, y: 13500, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'pine'),
    ],
  );
}
