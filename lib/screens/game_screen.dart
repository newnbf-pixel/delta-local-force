import 'dart:async';

import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../game/delta_flame_game.dart';
import '../game/touch_controls.dart';
import '../models/game_models.dart';
import '../models/weapon.dart';
import '../network/session_controller.dart';
import 'result_screen.dart';

class GameScreen extends StatefulWidget {
  final SettingsService settings;
  final SessionController session;

  const GameScreen({
    super.key,
    required this.settings,
    required this.session,
  });

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late final DeltaFlameGame _flameGame;
  Timer? _inputPump;

  Offset _move = Offset.zero;
  double _aimAngle = 0;
  bool _aimAutoFire = false;
  bool _fireButtonDown = false;
  WeaponType _weapon = WeaponType.pistol;
  bool _crouching = false;
  bool _navigatedOut = false;

  @override
  void initState() {
    super.initState();
    _flameGame = DeltaFlameGame(session: widget.session);
    widget.session.addListener(_onSessionUpdated);

    // Send continuous local input stream at 20 Hz.
    _inputPump = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => _pushInput(),
    );
  }

  @override
  void dispose() {
    _inputPump?.cancel();
    widget.session.removeListener(_onSessionUpdated);
    super.dispose();
  }

  void _pushInput({bool force = false}) {
    widget.session.sendInput(
      PlayerInput(
        moveX: _move.dx,
        moveY: _move.dy,
        aimAngle: _aimAngle,
        firing: _aimAutoFire || _fireButtonDown,
        weapon: _weapon,
        crouching: _crouching,
      ),
      forceImmediate: force,
    );
  }

  void _onSessionUpdated() {
    if (!mounted || _navigatedOut) return;
    final session = widget.session;

    if (session.disconnectErrorCode != null) {
      _navigatedOut = true;
      final s = AppStrings.of(context);
      final msg = s.errorFromCode(session.disconnectErrorCode!);
      session.leaveSession();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }

    if (session.phase == GamePhase.finished) {
      _navigatedOut = true;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ResultScreen(
            settings: widget.settings,
            session: widget.session,
          ),
        ),
      );
      return;
    }

    if (session.phase == GamePhase.lobby) {
      _navigatedOut = true;
      Navigator.of(context).pop();
      return;
    }

    setState(() {});
  }

  String _formatTime(double seconds) {
    final s = seconds.ceil().clamp(0, 3600);
    final mins = s ~/ 60;
    final rem = s % 60;
    return '${mins.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmLeave(AppStrings s) async {
    await widget.session.leaveSession();
    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = widget.session;
    final snap = session.latestSnapshot;
    final players = snap?.players ?? const <PlayerSnapshot>[];
    final localId = session.localPlayerId;

    PlayerSnapshot? me;
    int aliveCount = 0;
    for (final p in players) {
      if (p.alive && p.connected) aliveCount++;
      if (p.id == localId) me = p;
    }

    final isAlive = me?.alive ?? true;
    final hp = (me?.hp ?? 100).round();
    final kills = me?.kills ?? 0;
    final feed = session.recentFeed;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: DeltaTheme.bgDark,
        body: Stack(
          children: [
            // Fullscreen Flame 2D Arena
            Positioned.fill(
              child: GameWidget(game: _flameGame),
            ),

            // Top Compact HUD Bar
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // HP Bar Pill
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: DeltaTheme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.favorite, color: DeltaTheme.danger, size: 16),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 68,
                                child: LinearProgressIndicator(
                                  value: (hp / 100.0).clamp(0.0, 1.0),
                                  minHeight: 7,
                                  borderRadius: BorderRadius.circular(4),
                                  backgroundColor: Colors.white12,
                                  color: hp > 50
                                      ? DeltaTheme.success
                                      : (hp > 25 ? DeltaTheme.sandAccent : DeltaTheme.danger),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$hp',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),

                        // Timer & Alive Pill
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: DeltaTheme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.timer, color: DeltaTheme.sandAccent, size: 15),
                              const SizedBox(width: 4),
                              Text(
                                _formatTime(snap?.remainingTimeSec ?? 180),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Icon(Icons.groups, color: DeltaTheme.success, size: 15),
                              const SizedBox(width: 4),
                              Text(
                                '$aliveCount ${s.aliveLabel}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(width: 10),
                              const Icon(Icons.military_tech, color: DeltaTheme.sandAccent, size: 15),
                              const SizedBox(width: 2),
                              Text(
                                '$kills',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),

                        const Spacer(),

                        // Exit Button
                        IconButton(
                          onPressed: () => _confirmLeave(s),
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black.withValues(alpha: 0.6),
                          ),
                          icon: const Icon(Icons.exit_to_app, color: Colors.white70, size: 20),
                        ),
                      ],
                    ),

                    // Kill / Disconnect Feed
                    if (feed.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final entry in feed.take(3))
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            entry.type == 'kill'
                                ? s.eliminatedEvent(
                                    entry.actorName ?? '?',
                                    entry.targetName ?? '?',
                                  )
                                : s.disconnectedEvent(entry.actorName ?? '?'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: entry.type == 'kill'
                                  ? DeltaTheme.sandAccent
                                  : DeltaTheme.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),

            // 3-2-1 Countdown Overlay
            if (snap != null && snap.phase == GamePhase.countdown)
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 22),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: DeltaTheme.sandAccent, width: 2),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        s.getReady,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: DeltaTheme.sandAccent,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        snap.countdownSec > 0.2
                            ? '${snap.countdownSec.ceil()}'
                            : s.fightGo,
                        style: const TextStyle(
                          fontSize: 58,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Eliminated Spectator Banner OR Touch Controls
            if (!isAlive)
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 24),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    decoration: BoxDecoration(
                      color: DeltaTheme.danger.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      s.eliminatedBanner,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              )
            else
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  child: TacticalTouchControls(
                    activeWeapon: _weapon,
                    cooldownRemaining: me?.cooldownRemaining ?? 0,
                    crouching: _crouching,
                    hidden: me?.hidden ?? false,
                    onMoveChanged: (delta) => _move = delta,
                    onAimChanged: (angle, autoFire) {
                      _aimAngle = angle;
                      _aimAutoFire = autoFire;
                    },
                    onAimReleased: () {
                      _aimAutoFire = false;
                      _pushInput(force: true);
                    },
                    onFireButtonChanged: (pressed) {
                      _fireButtonDown = pressed;
                      _pushInput(force: true);
                    },
                    onSwitchWeapon: () {
                      setState(() => _weapon = _weapon.next);
                      _pushInput(force: true);
                    },
                    onToggleCrouch: () {
                      setState(() => _crouching = !_crouching);
                      _pushInput(force: true);
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
