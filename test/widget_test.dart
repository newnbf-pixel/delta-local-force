import 'dart:async';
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
  group('Map Geometry & LOS', () {
    test('solid wall blocks line of sight and bullets, bush acts as hiding spot', () {
      const map = GameMap.desertOutpost;
      // Central wall at x:470..580, y:290..316 blocks vertical ray from (520,250) to (520,360)
      expect(map.hasLineOfSight(520, 250, 520, 360), isFalse);
      expect(map.firstBulletObstacleHit(520, 250, 520, 360), isNotNull);

      // Clear corridor in middle gap x=600 between 250 and 350
      expect(map.hasLineOfSight(600, 250, 600, 350), isTrue);

      // Bush at (260, 225, 90x78) is a hiding spot
      expect(map.isInsideHidingSpot(300, 260), isTrue);
      expect(map.isInsideHidingSpot(90, 90), isFalse);
    });

    test('QR invite payload round-trips cleanly', () {
      const invite = RoomInvitePayload(
        hostIp: '192.168.43.1',
        port: 45454,
        roomCode: '4821',
        roomName: 'غرفة دلتا',
      );
      final qr = invite.toQrString();
      final parsed = RoomInvitePayload.tryParseQr(qr);
      expect(parsed, isNotNull);
      expect(parsed!.hostIp, '192.168.43.1');
      expect(parsed.port, 45454);
      expect(parsed.roomCode, '4821');
      expect(parsed.roomName, 'غرفة دلتا');
    });
  });

  group('Authoritative Simulation Engine', () {
    test('countdown transitions to playing, sniper eliminates opponent, last standing wins', () {
      // Custom open test map with two players facing each other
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

      final sim = GameSimulationEngine(map: openMap, roundDurationSec: 120);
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

      // P1 aims right (angle 0) with Sniper (65 dmg -> 2 hits kill 100 HP)
      sim.applyInput(
        'p1',
        const PlayerInput(aimAngle: 0, firing: true, weapon: WeaponType.sniper),
      );

      // Step enough time for 2 sniper shots (cooldown 1.55s) + bullet travel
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
      final sim = GameSimulationEngine(map: GameMap.desertOutpost, roundDurationSec: 120);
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

  group('Local WebSocket Host & Client Integration', () {
    test('client joins host, toggles ready, room enforces maxPlayers, and starts match', () async {
      final server = HostGameServer(
        config: const RoomConfig(
          roomName: 'Test Room',
          roomCode: '7777',
          mapId: 'desert_outpost',
          maxPlayers: 2,
          roundDurationSec: 60,
        ),
        hostPlayerName: 'HostUser',
      );
      await server.start(preferredPort: 0);

      final client1SnapCompleter = Completer<WorldSnapshot>();
      final client1 = GameClient(
        onSnapshot: (snap) {
          if (!client1SnapCompleter.isCompleted) {
            client1SnapCompleter.complete(snap);
          }
        },
      );

      final join1 = await client1.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerName: 'Guest1',
        roomCode: '7777',
      );
      expect(join1.ok, isTrue);
      expect(server.players.length, 2);

      // Third player should be rejected because maxPlayers == 2
      final client2 = GameClient();
      final join2 = await client2.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerName: 'Guest2',
        roomCode: '7777',
      );
      expect(join2.ok, isFalse);
      expect(join2.errorCode, 'room_full');

      // Client 1 toggles ready and Host starts match
      client1.sendReady(true);
      await Future.delayed(const Duration(milliseconds: 80));
      expect(server.players.every((p) => p.ready), isTrue);

      final started = server.startMatch();
      expect(started, isTrue);

      final receivedSnap = await client1SnapCompleter.future.timeout(const Duration(seconds: 3));
      expect(receivedSnap.players.length, 2);
      expect(receivedSnap.phase, GamePhase.countdown);

      await client1.disconnect();
      await client2.disconnect();
      await server.stop();
    });
  });

  group('UI Smoke Test', () {
    testWidgets('HomeScreen renders Arabic RTL interface with Host and Join buttons', (tester) async {
      SharedPreferences.setMockInitialValues({'dlf_language': 'ar', 'dlf_player_name': 'أحمد'});
      final settings = SettingsService();
      await settings.load();

      await tester.pumpWidget(DeltaLocalForceApp(settings: settings));
      await tester.pumpAndSettle();

      expect(find.text('DELTA LOCAL FORCE'), findsOneWidget);
      expect(find.text('إنشاء غرفة (مضيف)'), findsOneWidget);
      expect(find.text('انضمام لغرفة'), findsOneWidget);
      expect(find.text('أحمد'), findsOneWidget);
    });
  });
}
