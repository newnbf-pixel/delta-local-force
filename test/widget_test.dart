import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:delta_local_force/core/settings_service.dart';
import 'package:delta_local_force/main.dart';
import 'package:delta_local_force/models/game_models.dart';
import 'package:delta_local_force/models/map_data.dart';
import 'package:delta_local_force/models/weapon.dart';
import 'package:delta_local_force/network/game_client.dart';
import 'package:delta_local_force/network/game_simulation.dart';
import 'package:delta_local_force/network/host_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Massive 20,000x20,000 Open World, Unobstructed 3-Story Stairs, Windowed HQ & Trees', () {
    test('HQ has 3 climbable floors, shooting windows, signboard, palm trees, and 10,000-unit roam radius beyond center', () {
      const map = GameMap.desertOutpost;
      expect(map.width, 20000);
      expect(map.height, 20000);

      // Signboard «ميدان نواف فراج العنزي» mounted on 3-Story HQ
      final signboards = map.obstacles.where((o) => o.type == ObstacleType.signboard).toList();
      expect(signboards.isNotEmpty, isTrue);
      expect(signboards.first.label, 'ميدان نواف فراج العنزي');

      // Realistic Date Palm & Acacia trees exist
      final trees = map.obstacles.where((o) => o.type == ObstacleType.tree).toList();
      expect(trees.length, greaterThanOrEqualTo(30));

      // Players can walk freely OUT through huge 500-unit open gates and roam 8,200+ units from center in all directions!
      for (final pt in const [(1800.0, 10000.0), (18200.0, 10000.0), (10000.0, 1800.0), (10000.0, 18200.0)]) {
        final (rx, ry) = map.resolvePlayerPosition(pt.$1, pt.$2, 17.5, playerZ: map.terrainHeight(pt.$1, pt.$2));
        expect(rx, closeTo(pt.$1, 1.0));
        expect(ry, closeTo(pt.$2, 1.0));
      }

      // Grand 3-Story Central HQ at (9920, 10000): Floor 1 (0), Floor 2 (+58), Floor 3 (+116)
      final baseCenter = map.terrainHeight(9920, 10000);
      expect(map.isInsideBuilding(9920, 10000), isTrue);
      expect(map.surfaceHeight(9920, 10000, currentZ: baseCenter), closeTo(baseCenter, 0.01));
      expect(map.surfaceHeight(9920, 10000, currentZ: baseCenter + 58), closeTo(baseCenter + 58, 0.01));
      expect(map.surfaceHeight(9920, 10000, currentZ: baseCenter + 116), closeTo(baseCenter + 116, 0.01));

      // Shooting DOWN from near the 3rd-floor South open window bay (x=9840, y=10155, eye z=base+148) to outdoor courtyard!
      final southOutBase = map.terrainHeight(9840, 10420);
      expect(
        map.hasLineOfSight(9840, 10155, 9840, 10420, z1: baseCenter + 148, z2: southOutBase + 24),
        isTrue,
      );

      // North trench lowers surfaceHeight by -16
      final baseTrench = map.terrainHeight(10000, 9480);
      expect(map.surfaceHeight(10000, 9480), closeTo(baseTrench - 16, 0.01));

      // Oasis bush is a hiding spot
      expect(map.isInsideHidingSpot(9250, 9780), isTrue);
    });

    test('REAL WALKING TEST: player smoothly climbs HQ stairs Ground -> Floor 2 (+58) -> Floor 3 (+116) with zero snagging', () {
      const map = GameMap.desertOutpost;
      final testMap = GameMap(
        id: map.id,
        width: map.width,
        height: map.height,
        groundColorHex: map.groundColorHex,
        gridColorHex: map.gridColorHex,
        obstacles: map.obstacles,
        spawns: const [
          SpawnPoint(9550, 10000, 0.0), // Foot of West HQ stairs facing East
          SpawnPoint(6200, 10000, 0.0), // Far West outpost dummy
        ],
        pickupSpawns: const [],
      );

      final sim = GameSimulationEngine(map: testMap, mode: MatchMode.endless);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'نواف', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'p2', name: 'Bravo', isHost: false, ready: true, connected: true, colorIndex: 1),
      ]);
      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }

      // 1) Walk straight East up West HQ stairs (x: 9550 -> 9820) onto FLOOR 2 (+58)
      sim.applyInput('p1', const PlayerInput(moveX: 1.0, moveY: 0.0, aimAngle: 0.0));
      WorldSnapshot? snap;
      for (var i = 0; i < 45; i++) {
        snap = sim.step(0.05);
        final p1 = snap.players.firstWhere((p) => p.id == 'p1');
        if (p1.x >= 9810) break;
      }
      final p1Floor2 = snap!.players.firstWhere((p) => p.id == 'p1');
      final baseF2 = map.terrainHeight(p1Floor2.x, p1Floor2.y);
      expect(p1Floor2.x, greaterThan(9780), reason: 'Must glide completely past top of West stairs without snagging!');
      expect(p1Floor2.z, closeTo(baseF2 + 58.0, 2.0), reason: 'Must reach Floor 2 (+58)!');

      // 2) Walk across Floor 2 to the East Terrace (x: ~10240, y: 9895)
      for (var i = 0; i < 120; i++) {
        final cur = snap!.players.firstWhere((p) => p.id == 'p1');
        final dx = 10240.0 - cur.x;
        final dy = 9895.0 - cur.y;
        if (dx.abs() < 8 && dy.abs() < 8) break;
        final len = math.sqrt(dx * dx + dy * dy);
        sim.applyInput('p1', PlayerInput(moveX: dx / len, moveY: dy / len, aimAngle: 0.0));
        snap = sim.step(0.05);
      }
      final p1Terrace = snap!.players.firstWhere((p) => p.id == 'p1');
      expect(p1Terrace.x, greaterThan(10210));
      expect(p1Terrace.z, greaterThan(map.terrainHeight(p1Terrace.x, p1Terrace.y) + 54.0));

      // 3) Walk straight West up Floor 2 -> Floor 3 stairs onto FLOOR 3 (+116)!
      sim.applyInput('p1', const PlayerInput(moveX: -1.0, moveY: 0.0, aimAngle: math.pi));
      for (var i = 0; i < 45; i++) {
        snap = sim.step(0.05);
        final p1 = snap.players.firstWhere((p) => p.id == 'p1');
        if (p1.x <= 10020) break;
      }
      final p1Floor3 = snap!.players.firstWhere((p) => p.id == 'p1');
      final baseF3 = map.terrainHeight(p1Floor3.x, p1Floor3.y);
      expect(p1Floor3.x, lessThan(10060), reason: 'Must glide completely onto Floor 3 deck without snagging!');
      expect(p1Floor3.z, closeTo(baseF3 + 116.0, 2.0), reason: 'Must reach Floor 3 (+116)!');
    });

    test('multi-IP QR invite payload round-trips all candidate IPs cleanly', () {
      const invite = RoomInvitePayload(
        hostIp: '192.168.43.1',
        allIps: ['192.168.43.1', '192.168.1.55'],
        port: 45454,
        roomCode: '4821',
        roomName: 'غرفة دلتا',
      );
      final parsed = RoomInvitePayload.tryParseQr(invite.toQrString());
      expect(parsed, isNotNull);
      expect(parsed!.candidateIps, containsAll(['192.168.43.1', '192.168.1.55']));
    });
  });

  group('Simulation: True Anatomical Ballistics (ZERO Auto-Aim!), Endless Mode, Rename & Pause', () {
    test('TRUE BALLISTICS: off-target aim MISSES, chest shot damages realistically, true headshot scores 1-shot kill!', () {
      const rangeMap = GameMap(
        id: 'test_ballistics',
        width: 1200,
        height: 600,
        groundColorHex: 0xFF333333,
        gridColorHex: 0xFF444444,
        obstacles: [],
        spawns: [
          SpawnPoint(150, 300, 0),
          SpawnPoint(450, 300, math.pi), // Exactly 300 units East
        ],
        pickupSpawns: [],
      );

      final sim = GameSimulationEngine(map: rangeMap, mode: MatchMode.endless, trueBallistics: true);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'نواف', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'p2', name: 'Target', isHost: false, ready: true, connected: true, colorIndex: 1),
      ]);
      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }

      // 1) Aim 4 degrees sideways (0.07 rad) -> MUST MISS! (No fake magnetic auto-aim!)
      sim.applyInput('p1', const PlayerInput(aimAngle: 0.07, aimPitch: 0.0, firing: true, weapon: WeaponType.sniper));
      var snap = sim.step(0.05);
      sim.applyInput('p1', const PlayerInput(aimAngle: 0.07, aimPitch: 0.0, firing: false, weapon: WeaponType.sniper));
      expect(snap.players.firstWhere((p) => p.id == 'p2').hp, 100.0, reason: '4 deg off-target MUST miss!');

      // Wait out sniper bolt cooldown
      for (var i = 0; i < 35; i++) {
        sim.step(0.05);
      }

      // 2) Aim 5 degrees ABOVE helmet (aimPitch = 0.09 -> passes ~27 units above eye level!) -> MUST MISS!
      sim.applyInput('p1', const PlayerInput(aimAngle: 0.0, aimPitch: 0.09, firing: true, weapon: WeaponType.sniper));
      snap = sim.step(0.05);
      sim.applyInput('p1', const PlayerInput(aimAngle: 0.0, aimPitch: 0.09, firing: false, weapon: WeaponType.sniper));
      expect(snap.players.firstWhere((p) => p.id == 'p2').hp, 100.0, reason: 'Shooting over helmet MUST miss!');

      for (var i = 0; i < 35; i++) {
        sim.step(0.05);
      }

      // 3) Aim squarely at CHEST (z=22 vs eye=32.5 over 300u -> pitch = atan2(-10.5, 300)) -> damages torso WITHOUT instant 1-shot!
      final chestPitch = math.atan2(22.0 - 32.5, 300.0);
      sim.applyInput('p1', PlayerInput(aimAngle: 0.0, aimPitch: chestPitch, firing: true, weapon: WeaponType.sniper));
      snap = sim.step(0.05);
      sim.applyInput('p1', PlayerInput(aimAngle: 0.0, aimPitch: chestPitch, firing: false, weapon: WeaponType.sniper));
      final afterChest = snap.players.firstWhere((p) => p.id == 'p2');
      expect(afterChest.hp, lessThan(100.0), reason: 'Accurate chest shot MUST hit!');
      expect(afterChest.alive, isTrue, reason: 'Armored chest hit should not instant-kill on first shot!');

      for (var i = 0; i < 35; i++) {
        sim.step(0.05);
      }

      // 4) Aim squarely at HEAD (z=34.5 vs eye=32.5 over 300u -> pitch = atan2(2.0, 300)) -> TRUE HEADSHOT KILL!
      final headPitch = math.atan2(34.5 - 32.5, 300.0);
      sim.applyInput('p1', PlayerInput(aimAngle: 0.0, aimPitch: headPitch, firing: true, weapon: WeaponType.sniper));
      snap = sim.step(0.05);
      final afterHead = snap.players.firstWhere((p) => p.id == 'p2');
      expect(afterHead.alive, isFalse, reason: 'Pinpoint sniper headshot MUST eliminate target!');
      expect(snap.players.firstWhere((p) => p.id == 'p1').kills, 1);
      final killEv = snap.events.firstWhere((e) => e.type == 'kill');
      expect(killEv.hitZone, 'head');
      expect(killEv.damage, greaterThan(100));
    });

    test('ANATOMICAL HIT ZONES: Crouch & Prone oriented hitboxes, limb multipliers, armor bypass on head, and event round-trip', () {
      const rangeMap = GameMap(
        id: 'test_zones',
        width: 1200,
        height: 600,
        groundColorHex: 0xFF333333,
        gridColorHex: 0xFF444444,
        obstacles: [],
        spawns: [
          SpawnPoint(150, 300, 0),
          SpawnPoint(450, 300, math.pi), // 300 units East, facing West (toward P1)
        ],
        pickupSpawns: [],
      );

      final sim = GameSimulationEngine(map: rangeMap, mode: MatchMode.endless, trueBallistics: true);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'نواف', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'p2', name: 'Target', isHost: false, ready: true, connected: true, colorIndex: 1),
      ]);
      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }

      // 1) Leg hit (z=8.0 over 300u): hits 'leg', deals ~0.65x damage (~51), does NOT consume vest armor (armor stays 25)!
      final legPitch = math.atan2(8.0 - 32.5, 300.0);
      final legYaw = math.atan2(3.2, 300.0); // aim at right leg
      sim.applyInput('p1', PlayerInput(aimAngle: legYaw, aimPitch: legPitch, firing: true, weapon: WeaponType.sniper));
      var snap = sim.step(0.05);
      sim.applyInput('p1', PlayerInput(aimAngle: legYaw, aimPitch: legPitch, firing: false, weapon: WeaponType.sniper));
      final legEv = snap.events.firstWhere((e) => e.type == 'hit');
      expect(legEv.hitZone, 'leg');
      expect(snap.players.firstWhere((p) => p.id == 'p2').armor, closeTo(25.0, 0.5), reason: 'Leg shot must not hit chest armor!');
      expect(snap.players.firstWhere((p) => p.id == 'p2').hp, closeTo(100 - 78 * 0.65, 2.0));

      // CombatEvent hitZone & damage JSON round-trip
      final decodedEv = CombatEvent.fromJson(legEv.toJson());
      expect(decodedEv.hitZone, 'leg');
      expect(decodedEv.damage, legEv.damage);

      for (var i = 0; i < 35; i++) {
        sim.step(0.05);
      }

      // 2) Arm hit (z=24.0, lateral +8.2u over 300u): hits 'arm', deals 0.60x damage (~47), does NOT consume armor!
      final armPitch = math.atan2(24.0 - 32.5, 300.0);
      final armYaw = math.atan2(8.2, 300.0);
      sim.applyInput('p1', PlayerInput(aimAngle: armYaw, aimPitch: armPitch, firing: true, weapon: WeaponType.sniper));
      snap = sim.step(0.05);
      sim.applyInput('p1', PlayerInput(aimAngle: armYaw, aimPitch: armPitch, firing: false, weapon: WeaponType.sniper));
      final armEv = snap.events.firstWhere((e) => e.type == 'hit');
      expect(armEv.hitZone, 'arm');
      expect(snap.players.firstWhere((p) => p.id == 'p2').armor, closeTo(25.0, 0.5));

      for (var i = 0; i < 35; i++) {
        sim.step(0.05);
      }

      // 3) Target CROUCHES: standing head height (z=34.8) MUST now MISS, while crouched head (z=25.5) scores 1-shot KILL!
      sim.applyInput('p2', const PlayerInput(aimAngle: math.pi, stance: PlayerStance.crouching));
      sim.step(0.05);
      final standHeadPitch = math.atan2(34.8 - 32.5, 300.0);
      sim.applyInput('p1', PlayerInput(aimAngle: 0.0, aimPitch: standHeadPitch, firing: true, weapon: WeaponType.sniper));
      snap = sim.step(0.05);
      sim.applyInput('p1', PlayerInput(aimAngle: 0.0, aimPitch: standHeadPitch, firing: false, weapon: WeaponType.sniper));
      expect(snap.events.where((e) => e.type == 'hit'), isEmpty, reason: 'Standing head height must miss crouched enemy!');

      for (var i = 0; i < 35; i++) {
        sim.step(0.05);
      }

      final crouchHeadPitch = math.atan2(25.5 - 32.5, 300.0 - 2.2);
      sim.applyInput('p1', PlayerInput(aimAngle: 0.0, aimPitch: crouchHeadPitch, firing: true, weapon: WeaponType.sniper));
      snap = sim.step(0.05);
      sim.applyInput('p1', PlayerInput(aimAngle: 0.0, aimPitch: crouchHeadPitch, firing: false, weapon: WeaponType.sniper));
      final crouchKill = snap.events.firstWhere((e) => e.type == 'kill');
      expect(crouchKill.hitZone, 'head');
      expect(snap.players.firstWhere((p) => p.id == 'p2').alive, isFalse);

      // 4) Respawn P2 and test PRONE oriented forward head hitbox!
      for (var i = 0; i < 80; i++) {
        sim.step(0.05);
      }
      // P2 respawns at one of the spawns; force P2 to lie prone facing perpendicular (South, +pi/2)
      final p2Now = sim.step(0.05).players.firstWhere((p) => p.id == 'p2');
      expect(p2Now.alive, isTrue);
      sim.applyInput('p2', const PlayerInput(aimAngle: math.pi / 2, stance: PlayerStance.prone));
      sim.step(0.05);
      final p1Now = sim.step(0.05).players.firstWhere((p) => p.id == 'p1');
      // Prone head is +17.5 units in P2's facing direction (+Y = South) at z = 9.5!
      final headX = p2Now.x;
      final headY = p2Now.y + 17.5;
      final dx = headX - p1Now.x;
      final dy = headY - p1Now.y;
      final dist2d = math.sqrt(dx * dx + dy * dy);
      final proneHeadYaw = math.atan2(dy, dx);
      final proneHeadPitch = math.atan2((p2Now.z + 9.5) - (p1Now.z + 32.5), dist2d);
      sim.applyInput('p1', PlayerInput(aimAngle: proneHeadYaw, aimPitch: proneHeadPitch, firing: true, weapon: WeaponType.sniper));
      snap = sim.step(0.05);
      final proneKill = snap.events.firstWhere((e) => e.type == 'kill');
      expect(proneKill.hitZone, 'head', reason: 'Prone forward-offset head hitbox MUST register headshot kill!');
    });

    test('endless mode never expires, precision sniper scores kill, renamePlayer works, and finishes manually', () {
      const openMap = GameMap(
        id: 'test_open',
        width: 800,
        height: 600,
        groundColorHex: 0xFF333333,
        gridColorHex: 0xFF444444,
        obstacles: [
          MapObstacle(x: 0, y: 0, width: 800, height: 24, type: ObstacleType.wall),
          MapObstacle(x: 0, y: 576, width: 800, height: 24, type: ObstacleType.wall),
          MapObstacle(x: 0, y: 0, width: 24, height: 600, type: ObstacleType.wall),
          MapObstacle(x: 776, y: 0, width: 24, height: 600, type: ObstacleType.wall),
        ],
        spawns: [
          SpawnPoint(150, 300, 0),
          SpawnPoint(350, 300, math.pi),
        ],
        pickupSpawns: [
          PickupSpawnPoint(160, 300, 'gold'), // Right next to P1!
        ],
      );

      final sim = GameSimulationEngine(map: openMap, mode: MatchMode.endless);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'Alpha', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'p2', name: 'Bravo', isHost: false, ready: true, connected: true, colorIndex: 1),
      ]);

      sim.renamePlayer('p1', 'نواف');

      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }
      expect(sim.phase, GamePhase.playing);

      final snapAfterPickup = sim.step(0.05);
      final p1AfterPickup = snapAfterPickup.players.firstWhere((p) => p.id == 'p1');
      expect(p1AfterPickup.name, 'نواف');
      expect(p1AfterPickup.score, 100);

      sim.setPaused(true);
      final beforePause = sim.step(0.05).elapsedTimeSec;
      final duringPause = sim.step(10.0).elapsedTimeSec;
      expect(duringPause, beforePause);
      sim.setPaused(false);

      // P1 aims accurately at P2's head (z=34.5 vs eye=32.5 over 200u) -> 1-shot headshot kill (+200 pts -> total 300)
      final headPitch = math.atan2(34.5 - 32.5, 200.0);
      sim.applyInput(
        'p1',
        PlayerInput(aimAngle: 0, aimPitch: headPitch, firing: true, weapon: WeaponType.sniper, stance: PlayerStance.standing),
      );
      WorldSnapshot? snap;
      for (var i = 0; i < 40; i++) {
        snap = sim.step(0.05);
        if (snap.players.firstWhere((p) => p.id == 'p1').kills >= 1) break;
      }
      final p1AfterKill = snap!.players.firstWhere((p) => p.id == 'p1');
      expect(p1AfterKill.kills, greaterThanOrEqualTo(1));
      expect(p1AfterKill.score, greaterThanOrEqualTo(250));
      expect(sim.phase, GamePhase.playing);

      final finalSnap = sim.finishMatchNow();
      expect(finalSnap.phase, GamePhase.finished);
      expect(finalSnap.result?.winnerId, 'p1');
      expect(finalSnap.result?.reason, 'manual_finish');
    });

    test('lastStanding mode ends immediately when only 1 survivor remains', () {
      final sim = GameSimulationEngine(map: GameMap.desertOutpost, mode: MatchMode.lastStanding);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'Alpha', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'p2', name: 'Bravo', isHost: false, ready: true, connected: true, colorIndex: 1),
      ]);
      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }
      sim.markDisconnected('p2');
      expect(sim.phase, GamePhase.finished);
      expect(sim.result?.winnerId, 'p1');
      expect(sim.result?.reason, 'all_disconnected');
    });

    test('AI bots patrol at a calm, realistic aimable pace without frantic dashing or auto-hiding', () {
      final sim = GameSimulationEngine(map: GameMap.desertOutpost, mode: MatchMode.endless);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'Player', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'bot_1', name: 'صقر AI', isHost: false, ready: true, connected: true, colorIndex: 1, transport: 'ai'),
      ]);

      final startBot = sim.step(0).players.firstWhere((p) => p.id == 'bot_1');
      var prevX = startBot.x;
      var prevY = startBot.y;
      var maxSpeed = 0.0;
      WorldSnapshot? latest;
      for (var i = 0; i < 110; i++) {
        latest = sim.step(0.05);
        final cur = latest.players.firstWhere((p) => p.id == 'bot_1');
        final stepDist = math.sqrt(math.pow(cur.x - prevX, 2) + math.pow(cur.y - prevY, 2));
        final speed = stepDist / 0.05;
        if (speed > maxSpeed) maxSpeed = speed;
        prevX = cur.x;
        prevY = cur.y;
      }
      final afterBot = latest!.players.firstWhere((p) => p.id == 'bot_1');
      final dist = math.sqrt(math.pow(afterBot.x - startBot.x, 2) + math.pow(afterBot.y - startBot.y, 2));
      expect(dist, greaterThan(20));
      expect(maxSpeed, lessThan(115.0), reason: 'Soldiers must walk at a calm, aimable human speed!');
      expect(afterBot.stance, PlayerStance.standing);
    });
  });

  group('Local Multi-IP WebSocket, Profile Sync & /info Discovery Integration', () {
    test('multi-IP race connects, syncs outfits/headwear & live profile updates, enforces maxPlayers, and starts match', () async {
      final server = HostGameServer(
        config: const RoomConfig(
          roomName: 'Test Room',
          roomCode: '7777',
          mapId: 'desert_outpost',
          maxPlayers: 2,
          mode: MatchMode.endless,
        ),
        hostPlayerName: 'HostUser',
        hostOutfitId: 'black_ops',
        hostHeadwearId: 'red_shemagh',
      );
      await server.start(preferredPort: 0);

      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final httpClient = HttpClient();
        final req = await httpClient.getUrl(Uri.parse('http://127.0.0.1:${server.port}/info'));
        final resp = await req.close();
        expect(resp.statusCode, 200);
        final body = jsonDecode(await resp.transform(utf8.decoder).join()) as Map<String, dynamic>;
        expect(body['game'], 'Delta Local Force');
        httpClient.close(force: true);
      } finally {
        HttpOverrides.global = prevOverrides;
      }

      final client1Snap = Completer<WorldSnapshot>();
      final client1 = GameClient(
        onSnapshot: (snap) {
          if (!client1Snap.isCompleted) client1Snap.complete(snap);
        },
      );

      final join1 = await client1.connectMultiIp(
        hostIps: ['192.0.2.99', '127.0.0.1'],
        port: server.port,
        playerName: 'Guest1',
        roomCode: '7777',
        outfitId: 'olive_ranger',
        headwearId: 'tactical_cap',
      );
      expect(join1.ok, isTrue);

      final client2 = GameClient();
      final join2 = await client2.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerName: 'Guest2',
        roomCode: '7777',
      );
      expect(join2.ok, isFalse);
      expect(join2.errorCode, 'room_full');

      // Live Guest profile update (name + outfit + headwear) must sync cleanly on Host!
      client1.sendProfileUpdate(name: 'سالم', outfitId: 'navy_maritime', headwearId: 'white_shemagh');
      client1.sendReady(true);
      await Future.delayed(const Duration(milliseconds: 100));
      expect(server.startMatch(), isTrue);

      final snap = await client1Snap.future.timeout(const Duration(seconds: 3));
      expect(snap.players.length, 2);
      expect(snap.pickups.isNotEmpty, isTrue);

      final hostSnap = snap.players.firstWhere((p) => p.name == 'HostUser');
      expect(hostSnap.outfitId, 'black_ops');
      expect(hostSnap.headwearId, 'red_shemagh');

      final guestSnap = snap.players.firstWhere((p) => p.name == 'سالم');
      expect(guestSnap.outfitId, 'navy_maritime');
      expect(guestSnap.headwearId, 'white_shemagh');

      await client1.disconnect();
      await client2.disconnect();
      await server.stop();
    });

    test('PlayerInput preserves steep downward aimPitch, scoped ADS flag, and 4-decimal aim precision', () {
      const input = PlayerInput(
        aimAngle: 1.2346,
        aimPitch: -0.9512,
        firing: true,
        scoped: true,
        weapon: WeaponType.sniper,
      );
      final decoded = PlayerInput.fromJson(input.toJson());
      expect(decoded.aimAngle, closeTo(1.2346, 0.00015));
      expect(decoded.aimPitch, closeTo(-0.9512, 0.00015));
      expect(decoded.scoped, isTrue);
    });
  });

  group('v4.5 New Environments, ADS Precision & Fire Control Modes', () {
    test('snow_fortress and urban_forest provide 20km open worlds, enterable rooms, stairs, signboards & biome cover', () {
      expect(GameMap.allMaps.map((m) => m.id), containsAll(['desert_outpost', 'snow_fortress', 'urban_forest', 'old_depot']));

      for (final map in [GameMap.snowFortress, GameMap.urbanForest]) {
        expect(map.width, 20000);
        expect(map.height, 20000);
        // Enterable HQ center is concealed indoors!
        expect(map.isInsideBuilding(10000, 10000), isTrue, reason: '${map.id} HQ interior must conceal player');
        // Contains signboard 'ميدان نواف فراج العنزي'
        expect(
          map.obstacles.any((o) => o.type == ObstacleType.signboard && (o.label ?? '').contains('ميدان نواف فراج العنزي')),
          isTrue,
          reason: '${map.id} must display ميدان نواف فراج العنزي signboard',
        );
        // Contains climbable ramps, multi-story platforms, cover/barricades, and biome trees
        expect(map.obstacles.where((o) => o.type == ObstacleType.ramp).length, greaterThanOrEqualTo(4));
        expect(map.obstacles.where((o) => o.type == ObstacleType.platform).length, greaterThanOrEqualTo(3));
        expect(map.obstacles.where((o) => o.type == ObstacleType.tree).length, greaterThanOrEqualTo(20));
        expect(map.spawns.length, greaterThanOrEqualTo(8));
      }

      // Snow Fortress specifically has snow_pine trees; Urban Forest has oak trees
      expect(
        GameMap.snowFortress.obstacles.any((o) => o.type == ObstacleType.tree && o.label == 'snow_pine'),
        isTrue,
      );
      expect(
        GameMap.urbanForest.obstacles.any((o) => o.type == ObstacleType.tree && o.label == 'oak'),
        isTrue,
      );
    });

    test('scoped sniper achieves zero-spread pinpoint headshot at 1000u long range', () {
      const rangeMap = GameMap(
        id: 'test_range',
        width: 2400,
        height: 800,
        groundColorHex: 0xFF333333,
        gridColorHex: 0xFF444444,
        obstacles: [],
        spawns: [
          SpawnPoint(200, 400, 0),
          SpawnPoint(1200, 400, math.pi),
        ],
        pickupSpawns: [],
      );
      final sim = GameSimulationEngine(map: rangeMap, mode: MatchMode.endless);
      sim.setTrueBallistics(true);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'Sniper', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'p2', name: 'Target', isHost: false, ready: true, connected: true, colorIndex: 1),
      ]);
      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }

      // At 1000u with trueBallistics, drop = 0.0000055 * (1000 - 700)^2 = 0.495u -> aim slightly above head z=34.8
      final compensatedPitch = math.atan2((34.8 + 0.495) - 32.5, 1000.0);
      sim.applyInput(
        'p1',
        PlayerInput(
          aimAngle: 0.0,
          aimPitch: compensatedPitch,
          firing: true,
          scoped: true,
          weapon: WeaponType.sniper,
        ),
      );
      final snap = sim.step(0.05);
      final killEv = snap.events.firstWhere((e) => e.type == 'kill');
      expect(killEv.hitZone, 'head');
    });

    test('SettingsService persists FireControlMode (button, screenTap, both) and resets to button', () async {
      SharedPreferences.setMockInitialValues({});
      final s1 = SettingsService();
      await s1.load();
      expect(s1.fireControlMode, FireControlMode.button);

      await s1.setFireControlMode(FireControlMode.screenTap);
      final s2 = SettingsService();
      await s2.load();
      expect(s2.fireControlMode, FireControlMode.screenTap);

      await s2.setFireControlMode(FireControlMode.both);
      final s3 = SettingsService();
      await s3.load();
      expect(s3.fireControlMode, FireControlMode.both);

      await s3.resetDefaults();
      expect(s3.fireControlMode, FireControlMode.button);
    });
  });

  group('Settings & UI Smoke Test', () {
    test('SettingsService persists TPP/FPP camera perspective, TPP distance, uniform, and headwear', () async {
      SharedPreferences.setMockInitialValues({});
      final s1 = SettingsService();
      await s1.load();
      expect(s1.cameraMode, CameraViewMode.tpp);
      expect(s1.tppDistance, closeTo(88.0, 0.01));
      expect(s1.outfitId, 'desert_multicam');
      expect(s1.headwearId, 'red_shemagh');

      await s1.setCameraMode(CameraViewMode.fpp);
      await s1.setTppDistance(118.0);
      await s1.setOutfitId('black_ops');
      await s1.setHeadwearId('tactical_cap');

      final s2 = SettingsService();
      await s2.load();
      expect(s2.cameraMode, CameraViewMode.fpp);
      expect(s2.tppDistance, closeTo(118.0, 0.01));
      expect(s2.outfitId, 'black_ops');
      expect(s2.headwearId, 'tactical_cap');
      final cfg = s2.to3dConfigJson();
      expect(cfg['cameraMode'], 'fpp');
      expect(cfg['tppDistance'], 118.0);
      expect(cfg['localOutfit'], 'black_ops');
      expect(cfg['localHeadwear'], 'tactical_cap');
    });

    testWidgets('HomeScreen renders Arabic RTL interface with Solo 3D, Host, Join, and Customize Soldier buttons', (tester) async {
      SharedPreferences.setMockInitialValues({'dlf_language': 'ar', 'dlf_player_name': 'أحمد'});
      final settings = SettingsService();
      await settings.load();

      await tester.pumpWidget(DeltaLocalForceApp(settings: settings));
      await tester.pumpAndSettle();

      expect(find.text('DELTA NAWAF'), findsOneWidget);
      expect(find.text('اللعب ضد الكمبيوتر (3D فردي)'), findsOneWidget);
      expect(find.text('إنشاء غرفة (مضيف)'), findsOneWidget);
      expect(find.text('انضمام لغرفة'), findsOneWidget);
      expect(find.text('تخصيص المقاتل (شماغ / كاب / لباس)'), findsOneWidget);
      expect(find.text('أحمد'), findsOneWidget);
    });
  });
}
