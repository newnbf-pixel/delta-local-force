import 'dart:math' as math;

enum ObstacleType {
  wall,
  house, // Optional solid landmark (kept for compatibility; main buildings are enterable rooms+floors!)
  crate,
  rock,
  bush,
  trench,
  platform,
  ramp,
  signboard, // Architectural signboard mounted on building facade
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
  final double baseZ; // Elevation offset above ground (e.g. upper-floor parapet walls sit at +54!)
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
  double terrainHeight(double x, double y) {
    if (id == 'old_depot') {
      final nx = (x - width * 0.5) / (width * 0.5);
      final ny = (y - height * 0.5) / (height * 0.5);
      final edge = math.max(0.0, (nx * nx + ny * ny) - 0.58);
      return edge * 22.0 + math.sin(x * 0.0045) * math.cos(y * 0.005) * 4.0;
    }
    final h1 = math.sin(x * 0.0042) * math.cos(y * 0.0048) * 16.0;
    final h2 = math.sin((x + y) * 0.0028) * 9.0;
    final h3 = math.cos(x * 0.011 - y * 0.009) * 3.0;
    // Keep central village & HQ flatter for clean enterable building foundations
    final dx = (x - width * 0.5) / 620.0;
    final dy = (y - height * 0.5) / 480.0;
    final centerFlat = (dx * dx + dy * dy).clamp(0.08, 1.0);
    return (h1 + h2 + h3) * centerFlat;
  }

  /// Exact walkable vertical height including ground-floor interiors, upper floors,
  /// staircases/ramps, elevated sniper decks, and dug-out trenches!
  /// When [currentZ] is provided, supports multi-story buildings (walking inside ground floor
  /// under an upper-floor ceiling OR walking on top of the upper floor!).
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
        // Multi-story support: if player is walking on ground floor BELOW a high ceiling (>28 units above),
        // let them stay inside the ground floor room! If near or above platform height, stand on upper floor!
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

  /// Checks 3D Line of Sight considering vertical elevation [z1] and [z2] (eye heights!).
  /// Players on upper floors can clearly see & shoot over ground-floor walls/crates!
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
      if (rayZ >= obsBottom - 2.0 && rayZ <= obsTop + 2.0) {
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
      if (rayZ >= obsBottom - 2.0 && rayZ <= obsTop + 2.0) {
        if (bestT == null || t < bestT) bestT = t;
      }
    }
    return bestT;
  }

  /// Resolves player horizontal collision respecting vertical elevation [playerZ]
  /// (so ground-floor walls don't block you on the 2nd floor, and 2nd-floor parapets don't block ground floor!).
  (double, double) resolvePlayerPosition(
    double x,
    double y,
    double radius, {
    double? playerZ,
  }) {
    var nx = x.clamp(radius + 32, width - radius - 32);
    var ny = y.clamp(radius + 32, height - radius - 32);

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

  /// Map 1: ميدان نواف فراج العنزي — Open Desert Battlefield with ENTERABLE 2-STORY BUILDINGS!
  /// Players can walk INSIDE ground-floor rooms through open doorways, climb walkable stairs
  /// up to the 2nd floor / rooftop battle decks, take cover behind upper-floor parapets,
  /// descend into trenches, and collect rewards!
  static const GameMap desertOutpost = GameMap(
    id: 'desert_outpost',
    width: 2400,
    height: 1800,
    groundColorHex: 0xFFC5A370,
    gridColorHex: 0xFFA48453,
    spawns: [
      SpawnPoint(1190, 1210, -1.57), // Player 1 spawns right facing the iconic «ميدان نواف فراج العنزي» HQ!
      SpawnPoint(2150, 240, 2.4),
      SpawnPoint(250, 240, 0.7),
      SpawnPoint(2150, 1560, -2.4),
      SpawnPoint(250, 1560, -0.7),
      SpawnPoint(1200, 190, 1.57),
      SpawnPoint(200, 900, 0.0),
      SpawnPoint(2200, 900, 3.14),
    ],
    pickupSpawns: [
      PickupSpawnPoint(1200, 900, 'gold'),    // Inside/top of Main HQ Building!
      PickupSpawnPoint(520, 480, 'medkit'),   // NW Enterable House interior
      PickupSpawnPoint(1880, 480, 'armor'),   // NE Enterable House interior
      PickupSpawnPoint(520, 1340, 'boost'),   // SW Enterable House interior
      PickupSpawnPoint(1880, 1340, 'gold'),   // SE Enterable House interior
      PickupSpawnPoint(1200, 460, 'armor'),   // North trench
      PickupSpawnPoint(1200, 1440, 'medkit'), // South trench
      PickupSpawnPoint(340, 900, 'gold'),     // West sniper platform
      PickupSpawnPoint(2060, 900, 'boost'),   // East sniper platform
    ],
    obstacles: [
      // Outer canyon perimeter walls
      MapObstacle(x: 0, y: 0, width: 2400, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 0, y: 1770, width: 2400, height: 30, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 0, y: 0, width: 30, height: 1800, type: ObstacleType.wall, height3d: 44),
      MapObstacle(x: 2370, y: 0, width: 30, height: 1800, type: ObstacleType.wall, height3d: 44),

      // =========================================================================
      // CENTRAL ENTERABLE 2-STORY HQ BUILDING: «ميدان نواف فراج العنزي»
      // Footprint: x: 1020..1380 (360w), y: 760..1040 (280h)
      // - Open wide doorways on South (y=1040) and North (y=760) to walk INSIDE!
      // - Upper 2nd-floor Battle Roof Deck at +56 height with waist-high cover parapets!
      // - Walkable Staircase Ramps on West & East sides leading up to the 2nd Floor!
      // - Huge illuminated Arabic Signboard: «ميدان نواف فراج العنزي» on front & back!
      // =========================================================================
      // Ground floor walls with wide 100-unit open doors at center (x:1150..1250)
      MapObstacle(x: 1020, y: 760, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 1250, y: 760, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 1020, y: 1022, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 1250, y: 1022, width: 130, height: 18, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 1020, y: 760, width: 18, height: 280, type: ObstacleType.wall, height3d: 56),
      MapObstacle(x: 1362, y: 760, width: 18, height: 280, type: ObstacleType.wall, height3d: 56),
      // 2nd Floor / Upper Rooftop Combat Deck (walkable at +56; ground floor stays open below!)
      MapObstacle(x: 1020, y: 760, width: 360, height: 280, type: ObstacleType.platform, height3d: 56, label: 'ميدان نواف فراج العنزي'),
      // Waist-high firing cover parapets around 2nd floor edge (baseZ: 56, height3d: 18 — crouch to hide, stand to shoot!)
      MapObstacle(x: 1020, y: 760, width: 130, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      MapObstacle(x: 1250, y: 760, width: 130, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      MapObstacle(x: 1020, y: 1026, width: 130, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      MapObstacle(x: 1250, y: 1026, width: 130, height: 14, type: ObstacleType.wall, baseZ: 56, height3d: 18),
      // Walkable Staircase Ramps climbing from ground up to 2nd Floor (West & East sides)
      MapObstacle(x: 890, y: 855, width: 130, height: 90, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.posX),
      MapObstacle(x: 1380, y: 855, width: 130, height: 90, type: ObstacleType.ramp, height3d: 56, rampDir: RampDir.negX),
      // Prominent Arabic Signboard mounted high above 2nd-floor firing line on South & North facades!
      MapObstacle(x: 1045, y: 1038, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 92, height3d: 42, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 1045, y: 752, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 92, height3d: 42, label: 'ميدان نواف فراج العنزي'),

      // =========================================================================
      // 4 ENTERABLE 2-STORY CORNER HOUSES (walk inside + climb stairs to 2nd floor!)
      // =========================================================================
      // 1) NW Enterable 2-Story House (x: 400..640, y: 380..580)
      MapObstacle(x: 400, y: 380, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 400, y: 564, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 560, y: 564, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 400, y: 380, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 624, y: 380, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 400, y: 380, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'مبنى الشمال الغربي'),
      MapObstacle(x: 640, y: 440, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),
      MapObstacle(x: 400, y: 568, width: 100, height: 12, type: ObstacleType.wall, baseZ: 52, height3d: 18),

      // 2) NE Enterable 2-Story Barracks (x: 1760..2000, y: 380..580)
      MapObstacle(x: 1760, y: 380, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1760, y: 564, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1920, y: 564, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1760, y: 380, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1984, y: 380, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1760, y: 380, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'ثكنة الشمال الشرقي'),
      MapObstacle(x: 1645, y: 440, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),
      MapObstacle(x: 1900, y: 568, width: 100, height: 12, type: ObstacleType.wall, baseZ: 52, height3d: 18),

      // 3) SW Enterable 2-Story House (x: 400..640, y: 1240..1440)
      MapObstacle(x: 400, y: 1424, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 400, y: 1240, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 560, y: 1240, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 400, y: 1240, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 624, y: 1240, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 400, y: 1240, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'مبنى الجنوب الغربي'),
      MapObstacle(x: 640, y: 1300, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),
      MapObstacle(x: 400, y: 1240, width: 100, height: 12, type: ObstacleType.wall, baseZ: 52, height3d: 18),

      // 4) SE Enterable 2-Story Outpost (x: 1760..2000, y: 1240..1440)
      MapObstacle(x: 1760, y: 1424, width: 240, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1760, y: 1240, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1920, y: 1240, width: 80, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1760, y: 1240, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1984, y: 1240, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1760, y: 1240, width: 240, height: 200, type: ObstacleType.platform, height3d: 52, label: 'مركز الإمداد'),
      MapObstacle(x: 1645, y: 1300, width: 115, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),
      MapObstacle(x: 1900, y: 1240, width: 100, height: 12, type: ObstacleType.wall, baseZ: 52, height3d: 18),

      // --- WEST & EAST SNIPER WATCH PLATFORMS WITH RAMPS ---
      MapObstacle(x: 270, y: 820, width: 140, height: 160, type: ObstacleType.platform, height3d: 34, label: 'منصة الغرب'),
      MapObstacle(x: 410, y: 860, width: 100, height: 80, type: ObstacleType.ramp, height3d: 34, rampDir: RampDir.negX),
      MapObstacle(x: 1990, y: 820, width: 140, height: 160, type: ObstacleType.platform, height3d: 34, label: 'منصة الشرق'),
      MapObstacle(x: 1890, y: 860, width: 100, height: 80, type: ObstacleType.ramp, height3d: 34, rampDir: RampDir.posX),

      // --- DUG-OUT MILITARY TRENCHES ---
      MapObstacle(x: 860, y: 425, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الشمال'),
      MapObstacle(x: 860, y: 1400, width: 680, height: 74, type: ObstacleType.trench, height3d: 16, label: 'خندق الجنوب'),
      MapObstacle(x: 680, y: 740, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),
      MapObstacle(x: 1648, y: 740, width: 72, height: 320, type: ObstacleType.trench, height3d: 16),

      // --- TACTICAL COVER WALLS, CRATES, ROCKS & OASIS BUSHES ---
      MapObstacle(x: 880, y: 600, width: 180, height: 24, type: ObstacleType.wall, height3d: 34),
      MapObstacle(x: 1340, y: 600, width: 180, height: 24, type: ObstacleType.wall, height3d: 34),
      MapObstacle(x: 880, y: 1176, width: 180, height: 24, type: ObstacleType.wall, height3d: 34),
      MapObstacle(x: 1340, y: 1176, width: 180, height: 24, type: ObstacleType.wall, height3d: 34),

      MapObstacle(x: 560, y: 740, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 1778, y: 740, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 560, y: 1002, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 1778, y: 1002, width: 62, height: 58, type: ObstacleType.crate, height3d: 30),
      MapObstacle(x: 1020, y: 240, width: 70, height: 56, type: ObstacleType.crate, height3d: 32),
      MapObstacle(x: 1310, y: 1560, width: 70, height: 56, type: ObstacleType.crate, height3d: 32),

      MapObstacle(x: 240, y: 610, width: 76, height: 68, type: ObstacleType.rock, height3d: 46),
      MapObstacle(x: 2084, y: 610, width: 76, height: 68, type: ObstacleType.rock, height3d: 46),
      MapObstacle(x: 240, y: 1120, width: 76, height: 68, type: ObstacleType.rock, height3d: 46),
      MapObstacle(x: 2084, y: 1120, width: 76, height: 68, type: ObstacleType.rock, height3d: 46),

      MapObstacle(x: 420, y: 630, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1880, y: 630, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 420, y: 1086, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1880, y: 1086, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1150, y: 260, width: 100, height: 86, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1150, y: 1520, width: 100, height: 86, type: ObstacleType.bush, height3d: 28),
    ],
  );

  /// Map 2: Industrial Tactical Port with Enterable 2-Story Command Hangar + Signboard!
  static const GameMap oldDepot = GameMap(
    id: 'old_depot',
    width: 2400,
    height: 1800,
    groundColorHex: 0xFF4A524E,
    gridColorHex: 0xFF39413D,
    spawns: [
      SpawnPoint(1190, 1210, -1.57),
      SpawnPoint(2200, 200, 2.6),
      SpawnPoint(200, 200, 0.5),
      SpawnPoint(2200, 1600, -2.6),
      SpawnPoint(200, 1600, -0.5),
      SpawnPoint(800, 160, 1.57),
      SpawnPoint(1600, 1640, -1.57),
      SpawnPoint(180, 900, 0.0),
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

      // Central Enterable 2-Story Depot Command Hangar with Signboard!
      MapObstacle(x: 1020, y: 780, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1250, y: 780, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1020, y: 1002, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1250, y: 1002, width: 130, height: 18, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1020, y: 780, width: 18, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1362, y: 780, width: 18, height: 240, type: ObstacleType.wall, height3d: 54),
      MapObstacle(x: 1020, y: 780, width: 360, height: 240, type: ObstacleType.platform, height3d: 54, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 890, y: 855, width: 130, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.posX),
      MapObstacle(x: 1380, y: 855, width: 130, height: 90, type: ObstacleType.ramp, height3d: 54, rampDir: RampDir.negX),
      MapObstacle(x: 1045, y: 1018, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 90, height3d: 42, label: 'ميدان نواف فراج العنزي'),
      MapObstacle(x: 1045, y: 772, width: 310, height: 10, type: ObstacleType.signboard, baseZ: 90, height3d: 42, label: 'ميدان نواف فراج العنزي'),

      // North & South Concrete Trenches
      MapObstacle(x: 780, y: 340, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),
      MapObstacle(x: 780, y: 1384, width: 840, height: 76, type: ObstacleType.trench, height3d: 18),

      // Enterable NW & SE 2-Story Warehouses
      MapObstacle(x: 340, y: 340, width: 220, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 340, y: 524, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 490, y: 524, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 340, y: 340, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 544, y: 340, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 340, y: 340, width: 220, height: 200, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 560, y: 400, width: 110, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.negX),

      MapObstacle(x: 1840, y: 1444, width: 220, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1840, y: 1260, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1990, y: 1260, width: 70, height: 16, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1840, y: 1260, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 2044, y: 1260, width: 16, height: 200, type: ObstacleType.wall, height3d: 52),
      MapObstacle(x: 1840, y: 1260, width: 220, height: 200, type: ObstacleType.platform, height3d: 52),
      MapObstacle(x: 1730, y: 1320, width: 110, height: 80, type: ObstacleType.ramp, height3d: 52, rampDir: RampDir.posX),

      // Cargo Containers, Cover Walls, Rocks & Bushes
      MapObstacle(x: 680, y: 580, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 1530, y: 580, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 680, y: 1156, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 1530, y: 1156, width: 190, height: 64, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 340, y: 740, width: 72, height: 160, type: ObstacleType.crate, height3d: 44),
      MapObstacle(x: 1988, y: 900, width: 72, height: 160, type: ObstacleType.crate, height3d: 44),

      MapObstacle(x: 1165, y: 180, width: 74, height: 64, type: ObstacleType.rock, height3d: 42),
      MapObstacle(x: 1165, y: 1556, width: 74, height: 64, type: ObstacleType.rock, height3d: 42),

      MapObstacle(x: 500, y: 630, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1800, y: 630, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 500, y: 1086, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
      MapObstacle(x: 1800, y: 1086, width: 100, height: 84, type: ObstacleType.bush, height3d: 28),
    ],
  );
}
