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
  group('Expanded 4400x3400 Open World, Beyond-Wall Gates, Windowed Buildings & Trees', () {
    test('HQ has shooting windows, indoor stealth, signboard, palm trees, and open compound gates to roam outside', () {
      const map = GameMap.desertOutpost;
      expect(map.width, 4400);
      expect(map.height, 3400);

      // Signboard «ميدان نواف فراج العنزي» mounted on HQ
      final signboards = map.obstacles.where((o) => o.type == ObstacleType.signboard).toList();
      expect(signboards.isNotEmpty, isTrue);
      expect(signboards.first.label, 'ميدان نواف فراج العنزي');

      // Realistic Date Palm & Acacia trees exist
      final trees = map.obstacles.where((o) => o.type == ObstacleType.tree).toList();
      expect(trees.length, greaterThanOrEqualTo(20));

      // Players can walk freely OUT through the South Compound Gate (x=2200, y=2580 -> outer desert y=3000!)
      final (gateX, gateY) = map.resolvePlayerPosition(2200, 2585, 17.5, playerZ: map.terrainHeight(2200, 2585));
      expect(gateX, closeTo(2200, 1.0));
      expect(gateY, closeTo(2585, 1.0));
      final (outX, outY) = map.resolvePlayerPosition(550, 1700, 17.5, playerZ: map.terrainHeight(550, 1700));
      expect(outX, closeTo(550, 1.0));
      expect(outY, closeTo(1700, 1.0));

      // Multi-story central HQ at (2200, 1700): ground floor enterable + 2nd-floor sniper window LOS downward!
      final baseCenter = map.terrainHeight(2200, 1700);
      expect(map.isInsideBuilding(2200, 1700), isTrue);
      expect(map.surfaceHeight(2200, 1700, currentZ: baseCenter), closeTo(baseCenter, 0.01));
      expect(map.surfaceHeight(2200, 1700, currentZ: baseCenter + 56), closeTo(baseCenter + 56, 0.01));

      // Shooting DOWN through the 2nd-floor South open window bay (x=2110, eye z=base+56+32=88) to outdoor courtyard (x=2110, y=2020, z=base+24)!
      final southOutBase = map.terrainHeight(2110, 2020);
      expect(
        map.hasLineOfSight(2110, 1790, 2110, 2020, z1: baseCenter + 88, z2: southOutBase + 24),
        isTrue,
      );

      // Stepping off top of West staircase ramp (x=2018) onto 2nd floor is unobstructed
      final topRampZ = map.surfaceHeight(2018, 1700, currentZ: baseCenter + 52);
      expect(topRampZ, greaterThan(baseCenter + 52));
      final (rx, _) = map.resolvePlayerPosition(2030, 1700, 15, playerZ: topRampZ);
      expect(rx, closeTo(2030, 0.1));

      // North trench at (1860..2540, 1225..1299) lowers surfaceHeight by -16
      final baseTrench = map.terrainHeight(2200, 1260);
      expect(map.surfaceHeight(2200, 1260), closeTo(baseTrench - 16, 0.01));

      // Oasis bush at (1420..1520, 1430..1514) is a hiding spot
      expect(map.isInsideHidingSpot(1460, 1470), isTrue);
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
