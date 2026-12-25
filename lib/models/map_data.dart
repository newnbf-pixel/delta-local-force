import 'dart:math' as math;

enum ObstacleType {
  wall,
  house,
  crate,
  rock,
  bush,
  trench,
  platform,
  ramp,
}

/// Direction a walkable ramp rises toward (+x, -x, +y, -y).
enum RampDir { none, posX, negX, posY, negY }

class MapObstacle {
  final double x;
  final double y;
  final double width;
  final double height;
  final ObstacleType type;
  final double height3d; // Positive height for walls/houses/platforms, negative depth for trenches
  final RampDir rampDir;
  final String? label;

  const MapObstacle({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.type,
    this.height3d = 42.0,
    this.rampDir = RampDir.none,
    this.label,
  });

  double get right => x + width;
  double get bottom => y + height;
  double get centerX => x + width / 2;
  double get centerY => y + height / 2;

  bool get blocksMovement =>
      type == ObstacleType.wall ||
      type == ObstacleType.house ||
      type == ObstacleType.crate ||
      type == ObstacleType.rock;

  bool get blocksBullets => blocksMovement;
  bool get blocksVision => blocksMovement;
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
  double terrainHeight(double x, double y) {
    if (id == 'old_depot') {
      final nx = (x - width * 0.5) / (width * 0.5);
      final ny = (y - height * 0.5) / (height * 0.5);
      final edge = math.max(0.0, (nx * nx + ny * ny) - 0.58);
      return edge * 24.0 + math.sin(x * 0.0045) * math.cos(y * 0.005) * 4.5;
    }
    // Expanded Desert Valley: natural rolling dunes, ridgelines & valley basin
    final h1 = math.sin(x * 0.0042) * math.cos(y * 0.0048) * 18.0;
    final h2 = math.sin((x + y) * 0.0028) * 10.0;
    final h3 = math.cos(x * 0.011 - y * 0.009) * 3.5;
    final dx = (x - width * 0.5) / 520.0;
    final dy = (y - height * 0.5) / 400.0;
    final centerFlat = (dx * dx + dy * dy).clamp(0.18, 1.0);
    return (h1 + h2 + h3) * centerFlat;
  }

  /// Exact walkable vertical height including platforms, sloped ramps, and dug-out trenches!
  double surfaceHeight(double x, double y) {
    var base = terrainHeight(x, y);
    for (final obs in obstacles) {
      if (!obs.containsPoint(x, y)) continue;
      if (obs.type == ObstacleType.platform) {
        return base + obs.height3d;
      }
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
        return base + obs.height3d * frac;
      }
      if (obs.type == ObstacleType.trench) {
        return base - obs.height3d.abs();
      }
    }
    return base;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'width': width,
        'height': height,
        'obstacles': obstacles.map((o) => o.toJson()).toList(),
      };

  bool isInsideHidingSpot(double x, double y) {
    for (final obs in obstacles) {
      if (obs.isHidingSpot && obs.containsPoint(x, y)) {
        return true;
      }
    }
    return false;
  }

  bool isInsideTrench(double x, double y) {
    for (final obs in obstacles) {
      if (obs.type == ObstacleType.trench && obs.containsPoint(x, y)) {
        return true;
      }
    }
    return false;
  }

  bool hasLineOfSight(double x1, double y1, double x2, double y2) {
    for (final obs in obstacles) {
      if (!obs.blocksVision) continue;
      if (segmentIntersectsRect(x1, y1, x2, y2, obs)) {
        return false;
      }
    }
    return true;
  }

  double? firstBulletObstacleHit(double x1, double y1, double x2, double y2) {
    double? bestT;
    for (final obs in obstacles) {
      if (!obs.blocksBullets) continue;
      final t = segmentRectHitFraction(x1, y1, x2, y2, obs);
      if (t != null && (bestT == null || t < bestT)) {
        bestT = t;
      }
    }
    return bestT;
  }

  (double, double) resolvePlayerPosition(double x, double y, double radius) {
    var nx = x.clamp(radius + 32, width - radius - 32);
    var ny = y.clamp(radius + 32, height - radius - 32);

    for (var iter = 0; iter < 3; iter++) {
      for (final obs in obstacles) {
        if (!obs.blocksMovement) continue;
        final closestX = nx.clamp(obs.x, obs.right);
        final closestY = ny.clamp(obs.y, obs.bottom);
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
            final leftPen = (nx - obs.x).abs();
            final rightPen = (obs.right - nx).abs();
            final topPen = (ny - obs.y).abs();
            final bottomPen = (obs.bottom - ny).abs();
            final minPen = math.min(math.min(leftPen, rightPen), math.min(topPen, bottomPen));
            if (minPen == leftPen) {
              nx = obs.x - radius;
            } else if (minPen == rightPen) {
              nx = obs.right + radius;
            } else if (minPen == topPen) {
              ny = obs.y - radius;
            } else {
              ny = obs.bottom + radius;
            }
          }
        }
      }
    }

    nx = nx.clamp(radius + 32, width - radius - 32);
    ny = ny.clamp(radius + 32, height - radius - 32);
    return (nx, ny);
  }

  static bool segmentIntersectsRect(
    double x1,
    double y1,
    double x2,
    double y2,
    MapObstacle rect,
  ) =>
      segmentRectHitFraction(x1, y1, x2, y2, rect) != null;

  static double? segmentRectHitFraction(
    double x1,
    double y1,
    double x2,
    double y2,
    MapObstacle rect,
  ) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    var tMin = 0.0;
    var tMax = 1.0;

    if (dx.abs() < 1e-8) {
      if (x1 < rect.x || x1 > rect.right) return null;
    } else {
      final invD = 1.0 / dx;
      var t1 = (rect.x - x1) * invD;
      var t2 = (rect.right - x1) * invD;
      if (t1 > t2) {
        final tmp = t1;
        t1 = t2;
        t2 = tmp;
      }
      tMin = math.max(tMin, t1);
      tMax = math.min(tMax, t2);
      if (tMin > tMax) return null;
    }

    if (dy.abs() < 1e-8) {
      if (y1 < rect.y || y1 > rect.bottom) return null;
    } else {
      final invD = 1.0 / dy;
      var t1 = (rect.y - y1) * invD;
      var t2 = (rect.bottom - y1) * invD;
      if (t1 > t2) {
        final tmp = t1;
        t1 = t2;
        t2 = tmp;
      }
      tMin = math.max(tMin, t1);
      tMax = math.min(tMax, t2);
      if (tMin > tMax) return null;
    }

    if (tMin >= 0.0 && tMin <= 1.0) return tMin;
    if (tMax >= 0.0 && tMax <= 1.0) return 0.0;
    return null;
  }

  static final List<GameMap> allMaps = [
    desertOutpost,
    oldDepot,
  ];

  static GameMap byId(String id) {
    return allMaps.firstWhere((m) => m.id == id, orElse: () => desertOutpost);
  }

  /// Map 1: Expanded Open Desert Village & Military Valley (2400 x 1800)
  /// Houses, military base compound, dug-out trenches, elevated sniper platforms & ramps,
  /// tactical sandbag corridors, boulders, oasis bushes & reward drop zones!
  static const GameMap desertOutpost = GameMap(
    id: 'desert_outpost',
    width: 2400,
    height: 1800,
    groundColorHex: 0xFFC5A370,
    gridColorHex: 0xFFA48453,
    spawns: [
      SpawnPoint(180, 180, 0.7),
      SpawnPoint(2220, 180, 2.4),
      SpawnPoint(180, 1620, -0.7),
      SpawnPoint(2220, 1620, -2.4),
      SpawnPoint(1200, 160, 1.57),
      SpawnPoint(1200, 1640, -1.57),
      SpawnPoint(160, 900, 0.0),
      SpawnPoint(2240, 900, 3.14),
    ],
    pickupSpawns: [
      PickupSpawnPoint(1200, 900, 'gold'),      // Central sniper tower plaza
      PickupSpawnPoint(560, 480, 'medkit'),     // North-west house courtyard
      PickupSpawnPoint(1840, 480, 'armor'),     // North-east barracks
      PickupSpawnPoint(560, 1320, 'boost'),     // South-west village
      PickupSpawnPoint(1840, 1320, 'gold'),     // South-east supply outpost
      PickupSpawnPoint(1200, 460, 'armor'),     // North trench line
      PickupSpawnPoint(1200, 1340, 'medkit'),   // South trench line
      PickupSpawnPoint(780, 900, 'gold'),       // West corridor
      PickupSpawnPoint(1620, 900, 'boost'),     // East corridor
      PickupSpawnPoint(340, 900, 'medkit'),     // West ridge platform
      PickupSpawnPoint(2060, 900, 'armor'),     // East ridge platform
    ],
    obstacles: [
      // Perimeter canyon walls
      MapObstacle(x: 0, y: 0, width: 2400, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 0, y: 1770, width: 2400, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 0, y: 0, width: 30, height: 1800, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 2370, y: 0, width: 30, height: 1800, type: ObstacleType.wall, height3d: 44),

      // --- CENTRAL ELEVATED COMMAND PLATFORM + 4 WALKABLE RAMPS ---
      MapObstacle(x: 1090, y: 790, width: 220, height: 220, type: ObstacleType.platform, height3d: 28, label: 'منصة القيادة'),
      MapObstacle(x: 990, y: 855, width: 100, height: 90, type: ObstacleType.ramp, height3d: 28, rampDir: RampDir.posX),
      MapObstacle(x: 1310, y: 855, width: 100, height: 90, type: ObstacleType.ramp, height3d: 28, rampDir: RampDir.negX),
      MapObstacle(x: 1155, y: 690, width: 90, height: 100, type: ObstacleType.ramp, height3d: 28, rampDir: RampDir.posY),
      MapObstacle(x: 1155, y: 1010, width: 90, height: 100, type: ObstacleType.ramp, height3d: 28, rampDir: RampDir.negY),

      // --- WEST & EAST SNIPER WATCH PLATFORMS WITH RAMPS ---
      MapObstacle(x: 270, y: 820, width: 140, height: 160, type: ObstacleType.platform, height3d: 32, label: 'منصة الغرب'),
      MapObstacle(x: 410, y: 860, width: 100, height: 80, type: ObstacleType.ramp, height3d: 32, rampDir: RampDir.negX),
      MapObstacle(x: 1990, y: 820, width: 140, height: 160, type: ObstacleType.platform, height3d: 32, label: 'منصة الشرق'),
      MapObstacle(x: 1890, y: 860, width: 100, height: 80, type: ObstacleType.ramp, height3d: 32, rampDir: RampDir.posX),

      // --- DUG-OUT MILITARY TRENCHES (خنادق للحماية والتسلل) ---
      MapObstacle(x: 860, y: 425, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الشمال'),
      MapObstacle(x: 860, y: 1300, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الجنوب'),
      MapObstacle(x: 680, y: 740, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),
      MapObstacle(x: 1648, y: 740, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),

      // --- DESERT HOUSES & MILITARY FACILITIES (بيوت ومنشآت) ---
      MapObstacle(x: 340, y: 260, width: 190, height: 150, type: ObstacleType.house, height3d: 88, label: 'مبنى الشمال الغربي'),
      MapObstacle(x: 620, y: 250, width: 150, height: 120, type: ObstacleType.house, height3d: 72),
      MapObstacle(x: 1870, y: 260, width: 190, height: 150, type: ObstacleType.house, height3d: 88, label: 'ثكنة الشمال الشرقي'),
      MapObstacle(x: 1630, y: 250, width: 150, height: 120, type: ObstacleType.house, height3d: 72),
      MapObstacle(x: 340, y: 1390, width: 190, height: 150, type: ObstacleType.house, height3d: 88, label: 'منازل الجنوب الغربي'),
      MapObstacle(x: 620, y: 1430, width: 150, height: 120, type: ObstacleType.house, height3d: 72),
      MapObstacle(x: 1870, y: 1390, width: 190, height: 150, type: ObstacleType.house, height3d: 88, label: 'مركز الإمداد'),
      MapObstacle(x: 1630, y: 1430, width: 150, height: 120, type: ObstacleType.house, height3d: 72),

      // --- TACTICAL CORRIDOR WALLS & COMPOUND GATES (ممرات وجدران حماية) ---
      MapObstacle(x: 920, y: 580, width: 210, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1270, y: 580, width: 210, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 920, y: 1192, width: 210, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1270, y: 1192, width: 210, height: 28, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 840, y: 660, width: 28, height: 160, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 840, y: 980, width: 28, height: 160, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 1532, y: 660, width: 28, height: 160, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 1532, y: 980, width: 28, height: 160, type: ObstacleType.wall, height3d: 48),

      // Outer corridor sandbag barriers
      MapObstacle(x: 490, y: 590, width: 140, height: 26, type: ObstacleType.wall, height3d: 36),
      MapObstacle(x: 1770, y: 590, width: 140, height: 26, type: ObstacleType.wall, height3d: 36),
      MapObstacle(x: 490, y: 1184, width: 140, height: 26, type: ObstacleType.wall, height3d: 36),
      MapObstacle(x: 1770, y: 1184, width: 140, height: 26, type: ObstacleType.wall, height3d: 36),

      // --- MILITARY SUPPLY CRATES ---
      MapObstacle(x: 560, y: 740, width: 62, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 1778, y: 740, width: 62, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 560, y: 1002, width: 62, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 1778, y: 1002, width: 62, height: 58, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 1020, y: 250, width: 70, height: 56, type: ObstacleType.crate, height3d: 34),
      MapObstacle(x: 1310, y: 1494, width: 70, height: 56, type: ObstacleType.crate, height3d: 34),

      // --- NATURAL SANDSTONE ROCK OUTCROPS ---
      MapObstacle(x: 240, y: 560, width: 76, height: 68, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 2084, y: 560, width: 76, height: 68, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 240, y: 1172, width: 76, height: 68, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 2084, y: 1172, width: 76, height: 68, type: ObstacleType.rock, height3d: 48),
      MapObstacle(x: 1310, y: 240, width: 74, height: 64, type: ObstacleType.rock, height3d: 44),
      MapObstacle(x: 1020, y: 1496, width: 74, height: 64, type: ObstacleType.rock, height3d: 44),

      // --- OASIS BUSHES & STEALTH HIDING ZONES ---
      MapObstacle(x: 420, y: 460, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1880, y: 460, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 420, y: 1256, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1880, y: 1256, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 910, y: 840, width: 75, height: 120, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1415, y: 840, width: 75, height: 120, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1150, y: 270, width: 100, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1150, y: 1444, width: 100, height: 86, type: ObstacleType.bush, height3d: 28),
    ],
  );

  /// Map 2: Expanded Industrial Military Port & Fortified Depot (2400 x 1800)
  static const GameMap oldDepot = GameMap(
    id: 'old_depot',
    width: 2400,
    height: 1800,
    groundColorHex: 0xFF4A524E,
    gridColorHex: 0xFF39413D,
    spawns: [
      SpawnPoint(180, 180, 0.5),
      SpawnPoint(2220, 180, 2.6),
      SpawnPoint(180, 1620, -0.5),
      SpawnPoint(2220, 1620, -2.6),
      SpawnPoint(800, 150, 1.57),
      SpawnPoint(1600, 1650, -1.57),
      SpawnPoint(160, 900, 0.0),
      SpawnPoint(2240, 900, 3.14),
    ],
    pickupSpawns: [
      PickupSpawnPoint(1200, 900, 'gold'),
      PickupSpawnPoint(600, 440, 'armor'),
      PickupSpawnPoint(1800, 440, 'medkit'),
      PickupSpawnPoint(600, 1360, 'gold'),
      PickupSpawnPoint(1800, 1360, 'boost'),
      PickupSpawnPoint(1200, 380, 'boost'),
      PickupSpawnPoint(1200, 1420, 'armor'),
      PickupSpawnPoint(420, 900, 'medkit'),
      PickupSpawnPoint(1980, 900, 'gold'),
    ],
    obstacles: [
      MapObstacle(x: 0, y: 0, width: 2400, height: 30, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 0, y: 1770, width: 2400, height: 30, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 0, y: 0, width: 30, height: 1800, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 2370, y: 0, width: 30, height: 1800, type: ObstacleType.wall, height3d: 48),

      // Elevated Skybridge Catwalk across the middle depot!
      MapObstacle(x: 1020, y: 820, width: 360, height: 160, type: ObstacleType.platform, height3d: 34, label: 'جسر المراقبة'),
      MapObstacle(x: 900, y: 855, width: 120, height: 90, type: ObstacleType.ramp, height3d: 34, rampDir: RampDir.posX),
      MapObstacle(x: 1380, y: 855, width: 120, height: 90, type: ObstacleType.ramp, height3d: 34, rampDir: RampDir.negX),

      // North & South Concrete Drainage Trenches
      MapObstacle(x: 780, y: 340, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),
      MapObstacle(x: 780, y: 1384, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),

      // Industrial Warehouses & Hangars
      MapObstacle(x: 260, y: 240, width: 240, height: 170, type: ObstacleType.house, height3d: 96, label: 'مستودع A'),
      MapObstacle(x: 1900, y: 240, width: 240, height: 170, type: ObstacleType.house, height3d: 96, label: 'مستودع B'),
      MapObstacle(x: 260, y: 1390, width: 240, height: 170, type: ObstacleType.house, height3d: 96, label: 'مستودع C'),
      MapObstacle(x: 1900, y: 1390, width: 240, height: 170, type: ObstacleType.house, height3d: 96, label: 'مستودع D'),

      // Shipping Container Lanes & Corridors
      MapObstacle(x: 680, y: 580, width: 190, height: 64, type: ObstacleType.crate, height3d: 48),
      MapObstacle(x: 1530, y: 580, width: 190, height: 64, type: ObstacleType.crate, height3d: 48),
      MapObstacle(x: 680, y: 1156, width: 190, height: 64, type: ObstacleType.crate, height3d: 48),
      MapObstacle(x: 1530, y: 1156, width: 190, height: 64, type: ObstacleType.crate, height3d: 48),
      MapObstacle(x: 340, y: 740, width: 72, height: 160, type: ObstacleType.crate, height3d: 48),
      MapObstacle(x: 1988, y: 900, width: 72, height: 160, type: ObstacleType.crate, height3d: 48),

      // Fortified Concrete Walls
      MapObstacle(x: 1040, y: 520, width: 320, height: 30, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 1040, y: 1250, width: 320, height: 30, type: ObstacleType.wall, height3d: 58),
      MapObstacle(x: 560, y: 780, width: 30, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1810, y: 780, width: 30, height: 240, type: ObstacleType.wall, height3d: 54),

      // Rocks & Blast Blocks
      MapObstacle(x: 1165, y: 180, width: 74, height: 64, type: ObstacleType.rock, height3d: 42),
      MapObstacle(x: 1165, y: 1556, width: 74, height: 64, type: ObstacleType.rock, height3d: 42),

      // Overgrown Tactical Foliage
      MapObstacle(x: 500, y: 450, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1800, y: 450, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 500, y: 1266, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1800, y: 1266, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 780, y: 840, width: 88, height: 120, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1532, y: 840, width: 88, height: 120, type: ObstacleType.bush, height3d: 28),
    ],
  );
}
