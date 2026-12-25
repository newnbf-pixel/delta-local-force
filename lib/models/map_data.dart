import 'dart:math' as math;

enum ObstacleType {
  wall,
  crate,
  rock,
  bush,
}

class MapObstacle {
  final double x;
  final double y;
  final double width;
  final double height;
  final ObstacleType type;
  final double height3d; // Vertical 3D height in world units

  const MapObstacle({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.type,
    this.height3d = 42.0,
  });

  double get right => x + width;
  double get bottom => y + height;
  double get centerX => x + width / 2;
  double get centerY => y + height / 2;

  bool get blocksMovement => type != ObstacleType.bush;
  bool get blocksBullets => type != ObstacleType.bush;
  bool get blocksVision => type != ObstacleType.bush;
  bool get isHidingSpot => type == ObstacleType.bush;

  bool containsPoint(double px, double py) =>
      px >= x && px <= right && py >= y && py <= bottom;

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'w': width,
        'h': height,
        't': type.name,
        'h3d': height3d,
      };
}

class SpawnPoint {
  final double x;
  final double y;
  final double facingAngle;

  const SpawnPoint(this.x, this.y, this.facingAngle);
}

class GameMap {
  final String id;
  final double width;
  final double height;
  final int groundColorHex;
  final int gridColorHex;
  final List<MapObstacle> obstacles;
  final List<SpawnPoint> spawns;

  const GameMap({
    required this.id,
    required this.width,
    required this.height,
    required this.groundColorHex,
    required this.gridColorHex,
    required this.obstacles,
    required this.spawns,
  });

  /// Deterministic 3D terrain elevation shared identically between Dart & Three.js!
  double terrainHeight(double x, double y) {
    if (id == 'old_depot') {
      // Gently sloping concrete depot yard with raised rocky perimeter edges
      final nx = (x - width * 0.5) / (width * 0.5);
      final ny = (y - height * 0.5) / (height * 0.5);
      final edge = math.max(0.0, (nx * nx + ny * ny) - 0.55);
      return edge * 18.0 + math.sin(x * 0.008) * math.cos(y * 0.009) * 3.5;
    }
    // Desert Valley: natural rolling sand dunes & ridge hills
    final h1 = math.sin(x * 0.0065) * math.cos(y * 0.0075) * 14.0;
    final h2 = math.sin((x + y) * 0.0042) * 8.0;
    final h3 = math.cos(x * 0.015 - y * 0.012) * 3.0;
    // Keep central compound slightly flatter for clean building foundations
    final dx = (x - width * 0.5) / 260.0;
    final dy = (y - height * 0.5) / 200.0;
    final centerFlat = (dx * dx + dy * dy).clamp(0.15, 1.0);
    return (h1 + h2 + h3) * centerFlat;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'width': width,
        'height': height,
        'obstacles': obstacles.map((o) => o.toJson()).toList(),
      };

  /// Returns true if (x, y) is inside any hiding spot (bush/foliage).
  bool isInsideHidingSpot(double x, double y) {
    for (final obs in obstacles) {
      if (obs.isHidingSpot && obs.containsPoint(x, y)) {
        return true;
      }
    }
    return false;
  }

  /// Checks unobstructed Line of Sight between two points against solid obstacles.
  bool hasLineOfSight(double x1, double y1, double x2, double y2) {
    for (final obs in obstacles) {
      if (!obs.blocksVision) continue;
      if (segmentIntersectsRect(x1, y1, x2, y2, obs)) {
        return false;
      }
    }
    return true;
  }

  /// Checks whether a bullet segment hits a solid obstacle; returns fraction t in [0,1] or null.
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

  /// Resolves circle position against map boundaries and solid obstacles.
  (double, double) resolvePlayerPosition(double x, double y, double radius) {
    var nx = x.clamp(radius + 24, width - radius - 24);
    var ny = y.clamp(radius + 24, height - radius - 24);

    for (var iter = 0; iter < 2; iter++) {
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

    nx = nx.clamp(radius + 24, width - radius - 24);
    ny = ny.clamp(radius + 24, height - radius - 24);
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

  /// Map 1: Open Desert Valley — rolling dunes, military bunker walls, crates, desert boulders & foliage.
  static const GameMap desertOutpost = GameMap(
    id: 'desert_outpost',
    width: 1200,
    height: 800,
    groundColorHex: 0xFFC2A373,
    gridColorHex: 0xFFA6895B,
    spawns: [
      SpawnPoint(90, 90, 0.7),
      SpawnPoint(1110, 90, 2.4),
      SpawnPoint(90, 710, -0.7),
      SpawnPoint(1110, 710, -2.4),
      SpawnPoint(600, 80, 1.57),
      SpawnPoint(600, 720, -1.57),
      SpawnPoint(90, 400, 0.0),
      SpawnPoint(1110, 400, 3.14),
    ],
    obstacles: [
      // Low canyon perimeter barriers (tall open sky & mountain vista beyond!)
      MapObstacle(x: 0, y: 0, width: 1200, height: 24, type: ObstacleType.wall, height3d: 36),
      MapObstacle(x: 0, y: 776, width: 1200, height: 24, type: ObstacleType.wall, height3d: 36),
      MapObstacle(x: 0, y: 0, width: 24, height: 800, type: ObstacleType.wall, height3d: 36),
      MapObstacle(x: 1176, y: 0, width: 24, height: 800, type: ObstacleType.wall, height3d: 36),

      // Central military desert compound walls
      MapObstacle(x: 470, y: 290, width: 110, height: 26, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 620, y: 290, width: 110, height: 26, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 470, y: 484, width: 110, height: 26, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 620, y: 484, width: 110, height: 26, type: ObstacleType.wall, height3d: 56),

      // Corner outpost bastions
      MapObstacle(x: 210, y: 170, width: 130, height: 26, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 210, y: 170, width: 26, height: 110, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 860, y: 170, width: 130, height: 26, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 964, y: 170, width: 26, height: 110, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 210, y: 604, width: 130, height: 26, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 210, y: 520, width: 26, height: 110, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 860, y: 604, width: 130, height: 26, type: ObstacleType.wall, height3d: 48),
      MapObstacle(x: 964, y: 520, width: 26, height: 110, type: ObstacleType.wall, height3d: 48),

      // Wooden military supply crate stacks
      MapObstacle(x: 568, y: 368, width: 64, height: 64, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 340, y: 365, width: 52, height: 70, type: ObstacleType.crate, height3d: 28),
      MapObstacle(x: 808, y: 365, width: 52, height: 70, type: ObstacleType.crate, height3d: 28),
      MapObstacle(x: 440, y: 150, width: 56, height: 48, type: ObstacleType.crate, height3d: 26),
      MapObstacle(x: 704, y: 602, width: 56, height: 48, type: ObstacleType.crate, height3d: 26),

      // Natural sandstone boulders
      MapObstacle(x: 155, y: 365, width: 56, height: 56, type: ObstacleType.rock, height3d: 42),
      MapObstacle(x: 989, y: 365, width: 56, height: 56, type: ObstacleType.rock, height3d: 42),
      MapObstacle(x: 700, y: 145, width: 58, height: 52, type: ObstacleType.rock, height3d: 38),
      MapObstacle(x: 440, y: 600, width: 58, height: 52, type: ObstacleType.rock, height3d: 38),

      // Dense desert shrubs / stealth hiding spots
      MapObstacle(x: 260, y: 225, width: 90, height: 78, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 850, y: 225, width: 90, height: 78, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 260, y: 495, width: 90, height: 78, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 850, y: 495, width: 90, height: 78, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 555, y: 155, width: 90, height: 72, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 555, y: 573, width: 90, height: 72, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 390, y: 350, width: 65, height: 95, type: ObstacleType.bush, height3d: 26),
      MapObstacle(x: 745, y: 350, width: 65, height: 95, type: ObstacleType.bush, height3d: 26),
    ],
  );

  /// Map 2: Industrial Tactical Depot — shipping containers, concrete walls, sniper lanes & foliage.
  static const GameMap oldDepot = GameMap(
    id: 'old_depot',
    width: 1200,
    height: 800,
    groundColorHex: 0xFF4B524E,
    gridColorHex: 0xFF3E4541,
    spawns: [
      SpawnPoint(85, 85, 0.5),
      SpawnPoint(1115, 85, 2.6),
      SpawnPoint(85, 715, -0.5),
      SpawnPoint(1115, 715, -2.6),
      SpawnPoint(400, 80, 1.57),
      SpawnPoint(800, 720, -1.57),
      SpawnPoint(85, 420, 0.0),
      SpawnPoint(1115, 380, 3.14),
    ],
    obstacles: [
      // Perimeter concrete walls
      MapObstacle(x: 0, y: 0, width: 1200, height: 24, type: ObstacleType.wall, height3d: 40),
      MapObstacle(x: 0, y: 776, width: 1200, height: 24, type: ObstacleType.wall, height3d: 40),
      MapObstacle(x: 0, y: 0, width: 24, height: 800, type: ObstacleType.wall, height3d: 40),
      MapObstacle(x: 1176, y: 0, width: 24, height: 800, type: ObstacleType.wall, height3d: 40),

      // Tall concrete depot walls
      MapObstacle(x: 240, y: 150, width: 28, height: 210, type: ObstacleType.wall, height3d: 62),
      MapObstacle(x: 240, y: 460, width: 28, height: 190, type: ObstacleType.wall, height3d: 62),
      MapObstacle(x: 932, y: 150, width: 28, height: 190, type: ObstacleType.wall, height3d: 62),
      MapObstacle(x: 932, y: 440, width: 28, height: 210, type: ObstacleType.wall, height3d: 62),

      // Mid compound concrete dividers
      MapObstacle(x: 450, y: 210, width: 300, height: 28, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 450, y: 562, width: 300, height: 28, type: ObstacleType.wall, height3d: 54),

      // Steel shipping containers & cargo stacks
      MapObstacle(x: 410, y: 345, width: 72, height: 55, type: ObstacleType.crate, height3d: 42),
      MapObstacle(x: 718, y: 400, width: 72, height: 55, type: ObstacleType.crate, height3d: 42),
      MapObstacle(x: 565, y: 365, width: 70, height: 70, type: ObstacleType.crate, height3d: 46),
      MapObstacle(x: 110, y: 270, width: 64, height: 52, type: ObstacleType.crate, height3d: 38),
      MapObstacle(x: 1026, y: 478, width: 64, height: 52, type: ObstacleType.crate, height3d: 38),

      // Granite boulders / blast blocks
      MapObstacle(x: 340, y: 630, width: 62, height: 52, type: ObstacleType.rock, height3d: 38),
      MapObstacle(x: 798, y: 118, width: 62, height: 52, type: ObstacleType.rock, height3d: 38),

      // Overgrown ambush bushes
      MapObstacle(x: 130, y: 510, width: 88, height: 82, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 982, y: 205, width: 88, height: 82, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 310, y: 140, width: 92, height: 74, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 798, y: 585, width: 92, height: 74, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 555, y: 260, width: 90, height: 72, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 555, y: 468, width: 90, height: 72, type: ObstacleType.bush, height3d: 28),
    ],
  );
}
