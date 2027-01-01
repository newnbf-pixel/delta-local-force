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
    if (id == 'snow_fortress') {
      // Alpine Snow Fortress: flat central compound, dramatic snow ridges & glacial valleys outside!
      final dx = (x - cx) / 1450.0;
      final dy = (y - cy) / 1450.0;
      final r2 = dx * dx + dy * dy;
      final blend = (math.max(0.0, r2 - 0.85) * 0.42).clamp(0.0, 1.0);
      final h1 = math.sin(x * 0.0011) * math.cos(y * 0.00095) * 62.0;
      final h2 = math.cos((x - y) * 0.00072) * 34.0;
      final h3 = math.sin(x * 0.0022 + y * 0.0018) * 14.0;
      return (h1 + h2 + h3) * blend;
    }
    if (id == 'urban_forest') {
      // Urban Forest Compound: level paved town & crossroads, gentle rolling wooded hills beyond!
      final dx = (x - cx) / 1650.0;
      final dy = (y - cy) / 1650.0;
      final r2 = dx * dx + dy * dy;
      final blend = (math.max(0.0, r2 - 0.90) * 0.36).clamp(0.0, 1.0);
      final h1 = math.sin(x * 0.00088) * math.sin(y * 0.00092) * 38.0;
      final h2 = math.cos((x + y) * 0.00060) * 22.0;
      return (h1 + h2) * blend;
    }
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

  static List<GameMap> get allMaps => const [desertOutpost, snowFortress, urbanForest, oldDepot];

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

  /// Map 3: ALPINE SNOW FORTRESS — 20,000 × 20,000 Winter Mountain Military Base!
  /// Features:
  /// - 3-Story Reinforced Winter Command Bunker with enterable interior rooms, dividers & climbable stairs
  /// - 2 Enterable 2-Story Snow Guard Bunkers (NW & SE) with climbable ramps & shooting parapets
  /// - 2 Enterable Ground Checkpoint Cabins (NE & SW) with window slits & roofs
  /// - Snow-banked defensive trenches, concrete jersey barriers, armored supply containers, glacial boulders & snow-capped pines!
  static const snowFortress = GameMap(
    id: 'snow_fortress',
    width: 20000,
    height: 20000,
    groundColorHex: 0xFFD9E6F2,
    gridColorHex: 0xFFB8CCE0,
    spawns: [
      SpawnPoint(9990, 10440, -1.57),
      SpawnPoint(10010, 9560, 1.57),
      SpawnPoint(9220, 10000, 0.0),
      SpawnPoint(10780, 10000, 3.14),
      SpawnPoint(9400, 9380, 0.7),
      SpawnPoint(10600, 9380, 2.4),
      SpawnPoint(9400, 10620, -0.7),
      SpawnPoint(10600, 10620, -2.4),
    ],
    pickupSpawns: [
      PickupSpawnPoint(9920, 10000, 'gold'),
      PickupSpawnPoint(9400, 9560, 'armor'),
      PickupSpawnPoint(10600, 10440, 'medkit'),
      PickupSpawnPoint(10000, 9440, 'boost'),
      PickupSpawnPoint(10000, 10560, 'armor'),
      PickupSpawnPoint(7200, 10000, 'gold'),
      PickupSpawnPoint(12800, 10000, 'gold'),
    ],
    obstacles: [
      // Open-Access Winter Perimeter Fortification Walls (Huge 520u road gates!)
      MapObstacle(x: 9000, y: 9060, width: 740, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 10260, y: 9060, width: 740, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 9000, y: 10910, width: 740, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 10260, y: 10910, width: 740, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 8780, y: 9240, width: 30, height: 500, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 8780, y: 10260, width: 30, height: 500, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 11190, y: 9240, width: 30, height: 500, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 11190, y: 10260, width: 30, height: 500, type: ObstacleType.wall, height3d: 44),

      // 1) Central 3-Story Reinforced Winter Command Bunker (Enterable Ground Rooms + Floor 2 + Floor 3 Sniper Deck!)
      MapObstacle(x: 9740, y: 9810, width: 190, height: 20, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 9810, width: 190, height: 20, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10170, width: 190, height: 20, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 10170, width: 190, height: 20, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 9810, width: 20, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10060, width: 20, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10240, y: 9810, width: 20, height: 130, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10240, y: 10060, width: 20, height: 130, type: ObstacleType.wall, height3d: 58),
      // Interior tactical bunker room dividers (real indoor CQB cover!)
      MapObstacle(x: 9985, y: 9830, width: 18, height: 115, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 9985, y: 10055, width: 18, height: 115, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 9830, y: 9975, width: 70, height: 34, type: ObstacleType.crate, height3d: 24),
      MapObstacle(x: 10095, y: 9975, width: 70, height: 34, type: ObstacleType.crate, height3d: 24),
      // Floor 2 Deck (+58) & West/East Stairs
      MapObstacle(x: 9740, y: 9810, width: 520, height: 380, type: ObstacleType.platform, height3d: 58, label: 'القيادة الثلجية'),
      MapObstacle(x: 9568, y: 9945, width: 186, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.posX),
      MapObstacle(x: 10246, y: 9945, width: 186, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 9740, y: 10174, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      // Floor 3 Sniper Deck (+116) & Stairs + Roof + Signboards
      MapObstacle(x: 9740, y: 9810, width: 360, height: 380, type: ObstacleType.platform, baseZ: 58, height3d: 58),
      MapObstacle(x: 10086, y: 9845, width: 164, height: 100, type: ObstacleType.ramp, baseZ: 58, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 9740, y: 10174, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9736, y: 9806, width: 368, height: 388, type: ObstacleType.roof, baseZ: 170, height3d: 8, label: 'سقف القلعة الثلجية'),
      MapObstacle(x: 9765, y: 10188, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 9765, y: 9802, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),

      // 2) NW Enterable 2-Story Snow Guard Bunker (x: 9260..9540, y: 9440..9680)
      MapObstacle(x: 9260, y: 9440, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9440, y: 9440, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9260, y: 9662, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9440, y: 9662, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9260, y: 9440, width: 18, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9522, y: 9440, width: 18, height: 85, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9522, y: 9595, width: 18, height: 85, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9260, y: 9440, width: 280, height: 240, type: ObstacleType.platform, height3d: 54),
      MapObstacle(x: 9526, y: 9515, width: 155, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 9260, y: 9666, width: 280, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 9260, y: 9440, width: 280, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 9360, y: 9540, width: 52, height: 34, type: ObstacleType.crate, height3d: 24),

      // 3) SE Enterable 2-Story Snow Guard Bunker (x: 10460..10740, y: 10320..10560)
      MapObstacle(x: 10460, y: 10320, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10640, y: 10320, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10460, y: 10542, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10640, y: 10542, width: 100, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10722, y: 10320, width: 18, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10460, y: 10320, width: 18, height: 85, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10460, y: 10475, width: 18, height: 85, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10460, y: 10320, width: 280, height: 240, type: ObstacleType.platform, height3d: 54),
      MapObstacle(x: 10319, y: 10395, width: 155, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 10460, y: 10546, width: 280, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 10460, y: 10320, width: 280, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 10585, y: 10420, width: 52, height: 34, type: ObstacleType.crate, height3d: 24),

      // 4) NE & SW Enterable Ground Checkpoint Rooms (with wide doorways, window sills & roofs!)
      // NE Room (x: 10480..10720, y: 9460..9660)
      MapObstacle(x: 10480, y: 9460, width: 240, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10704, y: 9460, width: 16, height: 200, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10480, y: 9644, width: 75, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10645, y: 9644, width: 75, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10480, y: 9460, width: 16, height: 200, type: ObstacleType.wall, height3d: 20), // Low shooting window wall!
      MapObstacle(x: 10480, y: 9460, width: 240, height: 200, type: ObstacleType.roof, baseZ: 50, height3d: 8),
      // SW Room (x: 9280..9520, y: 10340..10540)
      MapObstacle(x: 9280, y: 10524, width: 240, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9280, y: 10340, width: 16, height: 200, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9280, y: 10340, width: 75, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9445, y: 10340, width: 75, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9504, y: 10340, width: 16, height: 200, type: ObstacleType.wall, height3d: 20), // Low shooting window wall!
      MapObstacle(x: 9280, y: 10340, width: 240, height: 200, type: ObstacleType.roof, baseZ: 50, height3d: 8),

      // 5) Tactical Winter Barricades, Jersey Barriers, Trenches, Supply Containers & Glacial Boulders
      MapObstacle(x: 9660, y: 9400, width: 680, height: 72, type: ObstacleType.trench, height3d: 16),
      MapObstacle(x: 9660, y: 10528, width: 680, height: 72, type: ObstacleType.trench, height3d: 16),
      // Low concrete jersey barriers (crouch cover across approaches!)
      MapObstacle(x: 9740, y: 9640, width: 130, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 10130, y: 9640, width: 130, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 9740, y: 10342, width: 130, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 10130, y: 10342, width: 130, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 9420, y: 9930, width: 20, height: 140, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 10560, y: 9930, width: 20, height: 140, type: ObstacleType.wall, height3d: 22),
      // Armored arctic containers
      MapObstacle(x: 9120, y: 9780, width: 160, height: 58, type: ObstacleType.crate, height3d: 42),
      MapObstacle(x: 10720, y: 10160, width: 160, height: 58, type: ObstacleType.crate, height3d: 42),
      // Glacial boulders & snowdrifts
      MapObstacle(x: 9040, y: 10160, width: 92, height: 78, type: ObstacleType.rock, height3d: 34),
      MapObstacle(x: 10860, y: 9760, width: 92, height: 78, type: ObstacleType.rock, height3d: 34),
      MapObstacle(x: 8400, y: 9820, width: 120, height: 95, type: ObstacleType.rock, height3d: 44),
      MapObstacle(x: 11520, y: 10120, width: 120, height: 95, type: ObstacleType.rock, height3d: 44),
      // Concealed snow-evergreen bushes
      MapObstacle(x: 9560, y: 9740, width: 78, height: 68, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 10370, y: 10190, width: 78, height: 68, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 9150, y: 9220, width: 96, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 10750, y: 10700, width: 96, height: 84, type: ObstacleType.bush, height3d: 28),

      // 6) Remote Outer Alpine Sniper Bunker (West & East ridges at ±2,600u)
      MapObstacle(x: 7260, y: 9880, width: 240, height: 240, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 7500, y: 9955, width: 150, height: 90, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),
      MapObstacle(x: 7260, y: 9880, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 7260, y: 10106, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 12500, y: 9880, width: 240, height: 240, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 12350, y: 9955, width: 150, height: 90, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),
      MapObstacle(x: 12500, y: 9880, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 12500, y: 10106, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),

      // 7) 32 Snow-Capped Alpine Pine Trees (Compound & 20km Winter Mountains!)
      MapObstacle(x: 9600, y: 10250, width: 56, height: 56, type: ObstacleType.tree, height3d: 126, label: 'snow_pine'),
      MapObstacle(x: 10340, y: 10250, width: 56, height: 56, type: ObstacleType.tree, height3d: 132, label: 'snow_pine'),
      MapObstacle(x: 9600, y: 9700, width: 56, height: 56, type: ObstacleType.tree, height3d: 122, label: 'snow_pine'),
      MapObstacle(x: 10340, y: 9700, width: 56, height: 56, type: ObstacleType.tree, height3d: 128, label: 'snow_pine'),
      MapObstacle(x: 8940, y: 9240, width: 58, height: 58, type: ObstacleType.tree, height3d: 136, label: 'snow_pine'),
      MapObstacle(x: 11000, y: 9240, width: 58, height: 58, type: ObstacleType.tree, height3d: 134, label: 'snow_pine'),
      MapObstacle(x: 8940, y: 10720, width: 58, height: 58, type: ObstacleType.tree, height3d: 130, label: 'snow_pine'),
      MapObstacle(x: 11000, y: 10720, width: 58, height: 58, type: ObstacleType.tree, height3d: 138, label: 'snow_pine'),
      MapObstacle(x: 9700, y: 8820, width: 58, height: 58, type: ObstacleType.tree, height3d: 134, label: 'snow_pine'),
      MapObstacle(x: 10240, y: 8820, width: 58, height: 58, type: ObstacleType.tree, height3d: 130, label: 'snow_pine'),
      MapObstacle(x: 9700, y: 11140, width: 58, height: 58, type: ObstacleType.tree, height3d: 136, label: 'snow_pine'),
      MapObstacle(x: 10240, y: 11140, width: 58, height: 58, type: ObstacleType.tree, height3d: 132, label: 'snow_pine'),
      MapObstacle(x: 8200, y: 9600, width: 60, height: 60, type: ObstacleType.tree, height3d: 142, label: 'snow_pine'),
      MapObstacle(x: 8200, y: 10400, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'snow_pine'),
      MapObstacle(x: 11800, y: 9600, width: 60, height: 60, type: ObstacleType.tree, height3d: 140, label: 'snow_pine'),
      MapObstacle(x: 11800, y: 10400, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'snow_pine'),
      MapObstacle(x: 6800, y: 9700, width: 62, height: 62, type: ObstacleType.tree, height3d: 144, label: 'snow_pine'),
      MapObstacle(x: 6800, y: 10300, width: 62, height: 62, type: ObstacleType.tree, height3d: 140, label: 'snow_pine'),
      MapObstacle(x: 13200, y: 9700, width: 62, height: 62, type: ObstacleType.tree, height3d: 146, label: 'snow_pine'),
      MapObstacle(x: 13200, y: 10300, width: 62, height: 62, type: ObstacleType.tree, height3d: 142, label: 'snow_pine'),
      MapObstacle(x: 9720, y: 7400, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'snow_pine'),
      MapObstacle(x: 10280, y: 7400, width: 60, height: 60, type: ObstacleType.tree, height3d: 140, label: 'snow_pine'),
      MapObstacle(x: 9720, y: 12600, width: 60, height: 60, type: ObstacleType.tree, height3d: 142, label: 'snow_pine'),
      MapObstacle(x: 10280, y: 12600, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'snow_pine'),
    ],
  );

  /// Map 4: URBAN FOREST COMPOUND — 20,000 × 20,000 Green Woodland Town & CQB District!
  /// Features:
  /// - 3-Story Central Urban Tactical Building with dual connected ground rooms, shooting windows & rooftop deck
  /// - 4 Enterable Corner Townhouses & Storefront Rooms (2 with climbable 2nd-floor sniper balconies!)
  /// - Paved streets, concrete street barricades, shipping containers, lush hedges & dense Oak/Pine woodland!
  static const urbanForest = GameMap(
    id: 'urban_forest',
    width: 20000,
    height: 20000,
    groundColorHex: 0xFF3E6134,
    gridColorHex: 0xFF2E4A27,
    spawns: [
      SpawnPoint(10000, 10430, -1.57),
      SpawnPoint(10000, 9570, 1.57),
      SpawnPoint(9260, 10000, 0.0),
      SpawnPoint(10740, 10000, 3.14),
      SpawnPoint(9440, 9400, 0.78),
      SpawnPoint(10560, 9400, 2.35),
      SpawnPoint(9440, 10600, -0.78),
      SpawnPoint(10560, 10600, -2.35),
    ],
    pickupSpawns: [
      PickupSpawnPoint(9860, 10000, 'gold'),
      PickupSpawnPoint(10140, 10000, 'armor'),
      PickupSpawnPoint(9380, 9540, 'medkit'),
      PickupSpawnPoint(10620, 10460, 'medkit'),
      PickupSpawnPoint(10000, 9440, 'boost'),
      PickupSpawnPoint(10000, 10560, 'gold'),
      PickupSpawnPoint(7400, 10000, 'gold'),
      PickupSpawnPoint(12600, 10000, 'gold'),
    ],
    obstacles: [
      // 1) Central 3-Story Urban Tactical Headquarters (Dual Enterable Ground Rooms + Floor 2 + Floor 3!)
      MapObstacle(x: 9740, y: 9810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 9810, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10070, y: 10172, width: 190, height: 18, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 9810, width: 18, height: 125, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 9740, y: 10065, width: 18, height: 125, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10242, y: 9810, width: 18, height: 125, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 10242, y: 10065, width: 18, height: 125, type: ObstacleType.wall, height3d: 58),
      // Internal Urban Room Partition with Center Doorway (2 distinct enterable indoor rooms!)
      MapObstacle(x: 9992, y: 9828, width: 16, height: 112, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9992, y: 10060, width: 16, height: 112, type: ObstacleType.wall, height3d: 54),
      // Floor 2 Deck (+58) & West/East Stairs
      MapObstacle(x: 9740, y: 9810, width: 520, height: 380, type: ObstacleType.platform, height3d: 58, label: 'القيادة الحضرية'),
      MapObstacle(x: 9568, y: 9945, width: 186, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.posX),
      MapObstacle(x: 10246, y: 9945, width: 186, height: 110, type: ObstacleType.ramp, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 9740, y: 10174, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 520, height: 14, type: ObstacleType.wall, baseZ: 58, height3d: 18),
      // Floor 3 Sniper Deck (+116) & Stairs + Roof + Signboards
      MapObstacle(x: 9740, y: 9810, width: 360, height: 380, type: ObstacleType.platform, baseZ: 58, height3d: 58),
      MapObstacle(x: 10086, y: 9845, width: 164, height: 100, type: ObstacleType.ramp, baseZ: 58, height3d: 58, rampDir: RampDir.negX),
      MapObstacle(x: 9740, y: 10174, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9740, y: 9810, width: 360, height: 14, type: ObstacleType.wall, baseZ: 116, height3d: 18),
      MapObstacle(x: 9736, y: 9806, width: 368, height: 388, type: ObstacleType.roof, baseZ: 170, height3d: 8, label: 'سقف المدينة'),
      MapObstacle(x: 9765, y: 10188, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 9765, y: 9802, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 182, height3d: 44, label: 'ميدان نواف فراج العنزي'),

      // 2) NE 2-Story Enterable Urban Apartment House (x: 10440..10760, y: 9380..9660)
      MapObstacle(x: 10440, y: 9380, width: 320, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10744, y: 9380, width: 16, height: 280, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10440, y: 9644, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10660, y: 9644, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10440, y: 9380, width: 16, height: 95, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10440, y: 9565, width: 16, height: 95, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 10440, y: 9380, width: 320, height: 280, type: ObstacleType.platform, height3d: 54),
      MapObstacle(x: 10290, y: 9475, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 10440, y: 9646, width: 320, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 10440, y: 9380, width: 320, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 10570, y: 9500, width: 58, height: 34, type: ObstacleType.crate, height3d: 24),

      // 3) SW 2-Story Enterable Urban Apartment House (x: 9240..9560, y: 10340..10620)
      MapObstacle(x: 9240, y: 10604, width: 320, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9240, y: 10340, width: 16, height: 280, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9240, y: 10340, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9460, y: 10340, width: 100, height: 16, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9544, y: 10340, width: 16, height: 95, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9544, y: 10525, width: 16, height: 95, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 9240, y: 10340, width: 320, height: 280, type: ObstacleType.platform, height3d: 54),
      MapObstacle(x: 9546, y: 10435, width: 164, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 9240, y: 10606, width: 320, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 9240, y: 10340, width: 320, height: 14, type: ObstacleType.wall, baseZ: 54, height3d: 18),
      MapObstacle(x: 9370, y: 10460, width: 58, height: 34, type: ObstacleType.crate, height3d: 24),

      // 4) NW & SE Enterable Street Storefront Rooms (with doorways, shooting windows & roofs!)
      // NW Storefront (x: 9260..9540, y: 9400..9620)
      MapObstacle(x: 9260, y: 9400, width: 280, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9260, y: 9400, width: 16, height: 220, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9260, y: 9604, width: 90, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9450, y: 9604, width: 90, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 9524, y: 9400, width: 16, height: 220, type: ObstacleType.wall, height3d: 20), // Street firing window!
      MapObstacle(x: 9260, y: 9400, width: 280, height: 220, type: ObstacleType.roof, baseZ: 50, height3d: 8),
      // SE Storefront (x: 10460..10740, y: 10380..10600)
      MapObstacle(x: 10460, y: 10584, width: 280, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10724, y: 10380, width: 16, height: 220, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10460, y: 10380, width: 90, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10650, y: 10380, width: 90, height: 16, type: ObstacleType.wall, height3d: 50),
      MapObstacle(x: 10460, y: 10380, width: 16, height: 220, type: ObstacleType.wall, height3d: 20), // Street firing window!
      MapObstacle(x: 10460, y: 10380, width: 280, height: 220, type: ObstacleType.roof, baseZ: 50, height3d: 8),

      // 5) Urban Concrete Street Barricades, Shipping Containers, Low Cover Walls & Roadside Hedges!
      MapObstacle(x: 9740, y: 9620, width: 150, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 10110, y: 9620, width: 150, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 9740, y: 10362, width: 150, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 10110, y: 10362, width: 150, height: 18, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 9380, y: 9890, width: 20, height: 220, type: ObstacleType.wall, height3d: 22),
      MapObstacle(x: 10600, y: 9890, width: 20, height: 220, type: ObstacleType.wall, height3d: 22),
      // Street shipping containers & supply crates
      MapObstacle(x: 9060, y: 9740, width: 170, height: 60, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 10770, y: 10200, width: 170, height: 60, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 9820, y: 9340, width: 120, height: 48, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 10060, y: 10610, width: 120, height: 48, type: ObstacleType.crate, height3d: 32),
      // Roadside lush camouflage hedges (stealth hiding!)
      MapObstacle(x: 9600, y: 9710, width: 95, height: 70, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 10310, y: 10220, width: 95, height: 70, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 9120, y: 10160, width: 110, height: 85, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 10780, y: 9760, width: 110, height: 85, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 9680, y: 9160, width: 120, height: 85, type: ObstacleType.bush, height3d: 30),
      MapObstacle(x: 10200, y: 10760, width: 120, height: 85, type: ObstacleType.bush, height3d: 30),
      // Forest Mossy Boulders
      MapObstacle(x: 8650, y: 9820, width: 105, height: 84, type: ObstacleType.rock, height3d: 38),
      MapObstacle(x: 11260, y: 10120, width: 105, height: 84, type: ObstacleType.rock, height3d: 38),

      // 6) Remote Woodland Guard Houses (West & East Forest Clearings at ±2,500u)
      MapObstacle(x: 7360, y: 9880, width: 240, height: 240, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 7600, y: 9955, width: 150, height: 90, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),
      MapObstacle(x: 7360, y: 9880, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 7360, y: 10106, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 12400, y: 9880, width: 240, height: 240, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 12250, y: 9955, width: 150, height: 90, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),
      MapObstacle(x: 12400, y: 9880, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),
      MapObstacle(x: 12400, y: 10106, width: 240, height: 14, type: ObstacleType.wall, baseZ: 52, height3d: 18),

      // 7) 34 Leafy Oak & Woodland Pine Trees (Streets, Parks & 20km Dense Forest!)
      MapObstacle(x: 9600, y: 10260, width: 58, height: 58, type: ObstacleType.tree, height3d: 118, label: 'oak'),
      MapObstacle(x: 10340, y: 10260, width: 58, height: 58, type: ObstacleType.tree, height3d: 124, label: 'oak'),
      MapObstacle(x: 9600, y: 9680, width: 58, height: 58, type: ObstacleType.tree, height3d: 120, label: 'oak'),
      MapObstacle(x: 10340, y: 9680, width: 58, height: 58, type: ObstacleType.tree, height3d: 116, label: 'oak'),
      MapObstacle(x: 8960, y: 9280, width: 60, height: 60, type: ObstacleType.tree, height3d: 132, label: 'pine'),
      MapObstacle(x: 10980, y: 9280, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'pine'),
      MapObstacle(x: 8960, y: 10680, width: 60, height: 60, type: ObstacleType.tree, height3d: 130, label: 'pine'),
      MapObstacle(x: 10980, y: 10680, width: 60, height: 60, type: ObstacleType.tree, height3d: 134, label: 'pine'),
      MapObstacle(x: 9120, y: 9020, width: 58, height: 58, type: ObstacleType.tree, height3d: 122, label: 'oak'),
      MapObstacle(x: 10840, y: 9020, width: 58, height: 58, type: ObstacleType.tree, height3d: 126, label: 'oak'),
      MapObstacle(x: 9120, y: 10940, width: 58, height: 58, type: ObstacleType.tree, height3d: 124, label: 'oak'),
      MapObstacle(x: 10840, y: 10940, width: 58, height: 58, type: ObstacleType.tree, height3d: 120, label: 'oak'),
      MapObstacle(x: 8500, y: 9540, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'pine'),
      MapObstacle(x: 8500, y: 10460, width: 60, height: 60, type: ObstacleType.tree, height3d: 126, label: 'oak'),
      MapObstacle(x: 11500, y: 9540, width: 60, height: 60, type: ObstacleType.tree, height3d: 128, label: 'oak'),
      MapObstacle(x: 11500, y: 10460, width: 60, height: 60, type: ObstacleType.tree, height3d: 138, label: 'pine'),
      MapObstacle(x: 7900, y: 9700, width: 62, height: 62, type: ObstacleType.tree, height3d: 140, label: 'pine'),
      MapObstacle(x: 7900, y: 10300, width: 62, height: 62, type: ObstacleType.tree, height3d: 130, label: 'oak'),
      MapObstacle(x: 12100, y: 9700, width: 62, height: 62, type: ObstacleType.tree, height3d: 132, label: 'oak'),
      MapObstacle(x: 12100, y: 10300, width: 62, height: 62, type: ObstacleType.tree, height3d: 142, label: 'pine'),
      MapObstacle(x: 9660, y: 8400, width: 60, height: 60, type: ObstacleType.tree, height3d: 128, label: 'oak'),
      MapObstacle(x: 10340, y: 8400, width: 60, height: 60, type: ObstacleType.tree, height3d: 136, label: 'pine'),
      MapObstacle(x: 9660, y: 11600, width: 60, height: 60, type: ObstacleType.tree, height3d: 134, label: 'pine'),
      MapObstacle(x: 10340, y: 11600, width: 60, height: 60, type: ObstacleType.tree, height3d: 126, label: 'oak'),
      MapObstacle(x: 9700, y: 6900, width: 62, height: 62, type: ObstacleType.tree, height3d: 140, label: 'pine'),
      MapObstacle(x: 10300, y: 13100, width: 62, height: 62, type: ObstacleType.tree, height3d: 138, label: 'pine'),
    ],
  );
}
