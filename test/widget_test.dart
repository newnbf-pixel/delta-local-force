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
  group('Map Geometry & Multi-IP QR', () {
    test('solid wall blocks line of sight and bullets, bush acts as hiding spot', () {
      const map = GameMap.desertOutpost;
      expect(map.hasLineOfSight(520, 250, 520, 360), isFalse);
      expect(map.firstBulletObstacleHit(520, 250, 520, 360), isNotNull);
      expect(map.hasLineOfSight(600, 250, 600, 350), isTrue);
      expect(map.isInsideHidingSpot(300, 260), isTrue);
      expect(map.isInsideHidingSpot(90, 90), isFalse);
    });

    test('multi-IP QR invite payload round-trips all candidate IPs cleanly', () {
      const invite = RoomInvitePayload(
        hostIp: '192.168.43.1',
        allIps: ['192.168.43.1', '192.168.1.55'],
        port: 45454,
        roomCode: '4821',
        roomName: 'غرفة دلتا',
      );
      final qr = invite.toQrString();
      final parsed = RoomInvitePayload.tryParseQr(qr);
      expect(parsed, isNotNull);
      expect(parsed!.hostIp, '192.168.43.1');
      expect(parsed.candidateIps, containsAll(['192.168.43.1', '192.168.1.55']));
      expect(parsed.port, 45454);
      expect(parsed.roomCode, '4821');
      expect(parsed.roomName, 'غرفة دلتا');
    });
  });

  group('Open-Ended Authoritative Simulation Engine (No Time Limit)', () {
    test('match stays open indefinitely while 2+ players are alive, ends only on last standing', () {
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
      );

      final sim = GameSimulationEngine(map: openMap);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'Alpha', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'p2', name: 'Bravo', isHost: false, ready: true, connected: true, colorIndex: 1),
      ]);

      expect(sim.phase, GamePhase.countdown);

      // Advance past 3.0s countdown
      for (var i = 0; i < 65; i++) {
        sim.step(0.05);
      }
      expect(sim.phase, GamePhase.playing);

      // Simulate 15 full minutes (900 seconds) with no combat — MUST remain playing!
      for (var i = 0; i < 900; i++) {
        sim.step(1.0);
      }
      expect(sim.phase, GamePhase.playing);

      // Now P1 fires Sniper (65 dmg -> 2 hits eliminate P2)
      sim.applyInput(
        'p1',
        const PlayerInput(aimAngle: 0, firing: true, weapon: WeaponType.sniper),
      );

      WorldSnapshot? lastSnap;
      for (var i = 0; i < 60; i++) {
        lastSnap = sim.step(0.05);
        if (lastSnap.phase == GamePhase.finished) break;
      }

      expect(sim.phase, GamePhase.finished);
      expect(sim.result?.winnerId, 'p1');
      expect(sim.result?.reason, 'last_standing');
    });

    test('disconnecting opponent ends round and awards win to survivor', () {
      final sim = GameSimulationEngine(map: GameMap.desertOutpost);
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
  });

  group('Local Multi-IP WebSocket & /info Discovery Integration', () {
    test('multi-IP parallel race connects even with invalid candidate IP, /info responds, maxPlayers enforced', () async {
      final server = HostGameServer(
        config: const RoomConfig(
          roomName: 'Test Room',
          roomCode: '7777',
          mapId: 'desert_outpost',
          maxPlayers: 2,
        ),
        hostPlayerName: 'HostUser',
      );
      await server.start(preferredPort: 0);

      // Verify /info JSON endpoint used by LAN/Hotspot scanner (bypass Flutter test HttpOverrides)
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        final httpClient = HttpClient();
        final req = await httpClient.getUrl(Uri.parse('http://127.0.0.1:${server.port}/info'));
        final resp = await req.close();
        expect(resp.statusCode, 200);
        final body = jsonDecode(await resp.transform(utf8.decoder).join()) as Map<String, dynamic>;
        expect(body['game'], 'Delta Local Force');
        expect(body['code'], '7777');
        httpClient.close(force: true);
      } finally {
        HttpOverrides.global = prevOverrides;
      }

      // Multi-IP parallel race: put an unreachable IP first and valid 127.0.0.1 second!
      final client1SnapCompleter = Completer<WorldSnapshot>();
      final client1 = GameClient(
        onSnapshot: (snap) {
          if (!client1SnapCompleter.isCompleted) {
            client1SnapCompleter.complete(snap);
          }
        },
      );

      final join1 = await client1.connectMultiIp(
        hostIps: ['192.0.2.99', '127.0.0.1'],
        port: server.port,
        playerName: 'Guest1',
        roomCode: '7777',
      );
      expect(join1.ok, isTrue);
      expect(server.players.length, 2);

      // Third player rejected when room is full
      final client2 = GameClient();
      final join2 = await client2.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerName: 'Guest2',
        roomCode: '7777',
      );
      expect(join2.ok, isFalse);
      expect(join2.errorCode, 'room_full');

      // Ready & Start
      client1.sendReady(true);
      await Future.delayed(const Duration(milliseconds: 80));
      expect(server.players.every((p) => p.ready), isTrue);

      expect(server.startMatch(), isTrue);
      final receivedSnap = await client1SnapCompleter.future.timeout(const Duration(seconds: 3));
      expect(receivedSnap.players.length, 2);
      expect(receivedSnap.phase, GamePhase.countdown);

      await client1.disconnect();
      await client2.disconnect();
      await server.stop();
    });
    test('AI bots move and patrol automatically in Solo vs Computer mode', () {
      final sim = GameSimulationEngine(map: GameMap.desertOutpost);
      sim.startMatch(const [
        LobbyPlayer(id: 'p1', name: 'Player', isHost: true, ready: true, connected: true, colorIndex: 0),
        LobbyPlayer(id: 'bot_1', name: 'صقر AI', isHost: false, ready: true, connected: true, colorIndex: 1, transport: 'ai'),
        LobbyPlayer(id: 'bot_2', name: 'عقاب AI', isHost: false, ready: true, connected: true, colorIndex: 2, transport: 'ai'),
      ]);

      final initial = sim.step(0);
      final bot1Start = initial.players.firstWhere((p) => p.id == 'bot_1');

      // Advance past countdown + 2 seconds of active play
      WorldSnapshot? latest;
      for (var i = 0; i < 105; i++) {
        latest = sim.step(0.05);
      }

      final bot1After = latest!.players.firstWhere((p) => p.id == 'bot_1');
      final movedDist = math.sqrt(
        math.pow(bot1After.x - bot1Start.x, 2) + math.pow(bot1After.y - bot1Start.y, 2),
      );
      expect(movedDist, greaterThan(20));
    });
  });

  group('UI Smoke Test', () {
    testWidgets('HomeScreen renders Arabic RTL interface with Solo 3D, Host, and Join buttons', (tester) async {
      SharedPreferences.setMockInitialValues({'dlf_language': 'ar', 'dlf_player_name': 'أحمد'});
      final settings = SettingsService();
      await settings.load();

      await tester.pumpWidget(DeltaLocalForceApp(settings: settings));
      await tester.pumpAndSettle();

      expect(find.text('DELTA LOCAL FORCE'), findsOneWidget);
      expect(find.text('اللعب ضد الكمبيوتر (3D فردي)'), findsOneWidget);
      expect(find.text('إنشاء غرفة (مضيف)'), findsOneWidget);
      expect(find.text('انضمام لغرفة'), findsOneWidget);
      expect(find.text('أحمد'), findsOneWidget);
    });
  });
}
