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
  group('Massive 8000x6000 Open World, Unobstructed 3-Story Stairs, Windowed HQ & Trees', () {
    test('HQ has 3 climbable floors, shooting windows, signboard, palm trees, and vast open desert beyond compound walls', () {
      const map = GameMap.desertOutpost;
      expect(map.width, 8000);
      expect(map.height, 6000);

      // Signboard «ميدان نواف فراج العنزي» mounted on 3-Story HQ
      final signboards = map.obstacles.where((o) => o.type == ObstacleType.signboard).toList();
      expect(signboards.isNotEmpty, isTrue);
      expect(signboards.first.label, 'ميدان نواف فراج العنزي');

      // Realistic Date Palm & Acacia trees exist
      final trees = map.obstacles.where((o) => o.type == ObstacleType.tree).toList();
      expect(trees.length, greaterThanOrEqualTo(30));

      // Players can walk freely OUT through Compound Gates thousands of units into outer desert!
      final (gateX, gateY) = map.resolvePlayerPosition(4000, 3885, 17.5, playerZ: map.terrainHeight(4000, 3885));
      expect(gateX, closeTo(4000, 1.0));
      expect(gateY, closeTo(3885, 1.0));
      final (farWestX, farWestY) = map.resolvePlayerPosition(600, 3000, 17.5, playerZ: map.terrainHeight(600, 3000));
      expect(farWestX, closeTo(600, 1.0));
      expect(farWestY, closeTo(3000, 1.0));

      // Grand 3-Story Central HQ at (3920, 3000): Floor 1 (0), Floor 2 (+58), Floor 3 (+116)
      final baseCenter = map.terrainHeight(3920, 3000);
      expect(map.isInsideBuilding(3920, 3000), isTrue);
      expect(map.surfaceHeight(3920, 3000, currentZ: baseCenter), closeTo(baseCenter, 0.01));
      expect(map.surfaceHeight(3920, 3000, currentZ: baseCenter + 58), closeTo(baseCenter + 58, 0.01));
      expect(map.surfaceHeight(3920, 3000, currentZ: baseCenter + 116), closeTo(baseCenter + 116, 0.01));

      // Shooting DOWN from near the 3rd-floor South open window bay (x=3840, y=3155, eye z=base+116+32=148) to outdoor courtyard!
      final southOutBase = map.terrainHeight(3840, 3420);
      expect(
        map.hasLineOfSight(3840, 3155, 3840, 3420, z1: baseCenter + 148, z2: southOutBase + 24),
        isTrue,
      );

      // North trench at (3660..4340, 2445..2519) lowers surfaceHeight by -16
      final baseTrench = map.terrainHeight(4000, 2480);
      expect(map.surfaceHeight(4000, 2480), closeTo(baseTrench - 16, 0.01));

      // Oasis bush at (3200..3304, 2740..2826) is a hiding spot
      expect(map.isInsideHidingSpot(3250, 2780), isTrue);
    });

    test('REAL WALKING TEST: player smoothly climbs HQ stairs Ground -> Floor 2 (+58) -> Floor 3 (+116) with zero snagging', () {
      const map = GameMap.desertOutpost;
      // Custom spawn right at the foot of the West HQ staircase (x=3550, y=3000)
      final testMap = GameMap(
        id: map.id,
        width: map.width,
        height: map.height,
        groundColorHex: map.groundColorHex,
        gridColorHex: map.gridColorHex,
        obstacles: map.obstacles,
        spawns: const [
          SpawnPoint(3550, 3000, 0.0), // Directly facing West HQ stairs (+X)
          SpawnPoint(1450, 3000, 0.0), // Distant dummy player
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

      // 1) Walk straight East up West HQ stairs (x: 3550 -> 3820) onto FLOOR 2 (+58)
      sim.applyInput('p1', const PlayerInput(moveX: 1.0, moveY: 0.0, aimAngle: 0.0));
      WorldSnapshot? snap;
      for (var i = 0; i < 45; i++) {
        snap = sim.step(0.05);
        final p1 = snap.players.firstWhere((p) => p.id == 'p1');
        if (p1.x >= 3810) break;
      }
      final p1Floor2 = snap!.players.firstWhere((p) => p.id == 'p1');
      final baseF2 = map.terrainHeight(p1Floor2.x, p1Floor2.y);
      expect(p1Floor2.x, greaterThan(3780), reason: 'Must glide completely past top of West stairs without snagging!');
      expect(p1Floor2.z, closeTo(baseF2 + 58.0, 2.0), reason: 'Must reach Floor 2 (+58)!');

      // 2) Walk across Floor 2 to the East Terrace (x: ~4240, y: 2895)
      for (var i = 0; i < 120; i++) {
        final cur = snap!.players.firstWhere((p) => p.id == 'p1');
        final dx = 4240.0 - cur.x;
        final dy = 2895.0 - cur.y;
        if (dx.abs() < 8 && dy.abs() < 8) break;
        final len = math.sqrt(dx * dx + dy * dy);
        sim.applyInput('p1', PlayerInput(moveX: dx / len, moveY: dy / len, aimAngle: 0.0));
        snap = sim.step(0.05);
      }
      final p1Terrace = snap!.players.firstWhere((p) => p.id == 'p1');
      expect(p1Terrace.x, greaterThan(4210));
      expect(p1Terrace.z, greaterThan(map.terrainHeight(p1Terrace.x, p1Terrace.y) + 54.0));

      // 3) Walk straight West up Floor 2 -> Floor 3 stairs (x: 4240 -> 4020) onto FLOOR 3 (+116)!
      sim.applyInput('p1', const PlayerInput(moveX: -1.0, moveY: 0.0, aimAngle: math.pi));
      for (var i = 0; i < 45; i++) {
        snap = sim.step(0.05);
        final p1 = snap.players.firstWhere((p) => p.id == 'p1');
        if (p1.x <= 4020) break;
      }
      final p1Floor3 = snap!.players.firstWhere((p) => p.id == 'p1');
      final baseF3 = map.terrainHeight(p1Floor3.x, p1Floor3.y);
      expect(p1Floor3.x, lessThan(4060), reason: 'Must glide completely onto Floor 3 deck without snagging!');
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

  group('Simulation: Endless Mode, Precision Hitscan, Realistic AI, Rename & Pause', () {
    test('endless mode never expires, hitscan scores instant hits, renamePlayer works, and finishes manually', () {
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

      // Live player rename works cleanly
      sim.renamePlayer('p1', 'نواف');

      // Advance past countdown
      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }
      expect(sim.phase, GamePhase.playing);

      // P1 automatically collected nearby gold reward (+100 points!) and displays updated name
      final snapAfterPickup = sim.step(0.05);
      final p1AfterPickup = snapAfterPickup.players.firstWhere((p) => p.id == 'p1');
      expect(p1AfterPickup.name, 'نواف');
      expect(p1AfterPickup.score, 100);

      // Test Pause freezes simulation elapsed time
      sim.setPaused(true);
      final beforePause = sim.step(0.05).elapsedTimeSec;
      final duringPause = sim.step(10.0).elapsedTimeSec;
      expect(duringPause, beforePause);
      sim.setPaused(false);

      // P1 uses Sniper instant precision hitscan to eliminate P2 -> earns +150 kill points (total 250)
      sim.applyInput(
        'p1',
        const PlayerInput(aimAngle: 0, firing: true, weapon: WeaponType.sniper, stance: PlayerStance.standing),
      );
      WorldSnapshot? snap;
      for (var i = 0; i < 80; i++) {
        snap = sim.step(0.05);
        if (snap.players.firstWhere((p) => p.id == 'p1').kills >= 1) break;
      }
      final p1AfterKill = snap!.players.firstWhere((p) => p.id == 'p1');
      expect(p1AfterKill.kills, greaterThanOrEqualTo(1));
      expect(p1AfterKill.score, greaterThanOrEqualTo(250));
      expect(sim.phase, GamePhase.playing); // Endless mode stays open!

      // Player manually ends the session whenever they want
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

    test('AI bots patrol standing boldly without auto-crouching/hiding', () {
      final sim = GameSimulationEngine(map: GameMap.desertOutpost, mode: MatchMode.endless);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'Player', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'bot_1', name: 'صقر AI', isHost: false, ready: true, connected: true, colorIndex: 1, transport: 'ai'),
      ]);

      final startBot = sim.step(0).players.firstWhere((p) => p.id == 'bot_1');
      WorldSnapshot? latest;
      for (var i = 0; i < 110; i++) {
        latest = sim.step(0.05);
      }
      final afterBot = latest!.players.firstWhere((p) => p.id == 'bot_1');
      final dist = math.sqrt(math.pow(afterBot.x - startBot.x, 2) + math.pow(afterBot.y - startBot.y, 2));
      expect(dist, greaterThan(20));
      expect(afterBot.stance, PlayerStance.standing);
    });
  });

  group('Local Multi-IP WebSocket & /info Discovery Integration', () {
    test('multi-IP race connects, /info responds, maxPlayers enforced, match starts', () async {
      final server = HostGameServer(
        config: const RoomConfig(
          roomName: 'Test Room',
          roomCode: '7777',
          mapId: 'desert_outpost',
          maxPlayers: 2,
          mode: MatchMode.endless,
        ),
        hostPlayerName: 'HostUser',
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

      client1.sendReady(true);
      await Future.delayed(const Duration(milliseconds: 80));
      expect(server.startMatch(), isTrue);

      final snap = await client1Snap.future.timeout(const Duration(seconds: 3));
      expect(snap.players.length, 2);
      expect(snap.pickups.isNotEmpty, isTrue);

      await client1.disconnect();
      await client2.disconnect();
      await server.stop();
    });
  });

  group('UI Smoke Test', () {
    testWidgets('HomeScreen renders Arabic RTL interface with Solo 3D, Host, and Join buttons', (tester) async {
      SharedPreferences.setMockInitialValues({'dlf_language': 'ar', 'dlf_player_name': 'أحمد'});
      final settings = SettingsService();
      await settings.load();

      await tester.pumpWidget(DeltaLocalForceApp(settings: settings));
      await tester.pumpAndSettle();

      expect(find.text('DELTA NAWAF'), findsOneWidget);
      expect(find.text('اللعب ضد الكمبيوتر (3D فردي)'), findsOneWidget);
      expect(find.text('إنشاء غرفة (مضيف)'), findsOneWidget);
      expect(find.text('انضمام لغرفة'), findsOneWidget);
      expect(find.text('أحمد'), findsOneWidget);
    });
  });
}
