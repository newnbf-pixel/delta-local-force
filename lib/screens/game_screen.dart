import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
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
  WebViewController? _webController;
  bool _engineReady = false;
  Timer? _inputPump;

  // Local 3D FPS camera & input state
  Offset _moveStick = Offset.zero;
  double _yaw = 0;
  double _pitch = 0;
  bool _yawInitialized = false;
  bool _fireButtonDown = false;
  WeaponType _weapon = WeaponType.pistol;
  bool _crouching = false;
  bool _scoped = false;
  bool _muted = false;
  bool _navigatedOut = false;

  bool get _supportsWebView => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionUpdated);
    if (_supportsWebView) {
      _init3dEngine();
    }

    // Pump continuous camera-relative movement & aim input at 20 Hz
    _inputPump = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => _pushInput(),
    );
  }

  void _init3dEngine() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(DeltaTheme.bgDark)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _engineReady = true;
            _initialize3dMap();
            _sync3dLook();
            _pushSnapshotTo3d();
          },
        ),
      );
    controller.loadFlutterAsset('assets/game3d/index.html');
    _webController = controller;
  }

  void _initialize3dMap() {
    if (!_engineReady || _webController == null) return;
    final payload = jsonEncode({
      'localPlayerId': widget.session.localPlayerId,
      'localPlayerName': widget.session.localLobbyPlayer?.name ?? widget.settings.playerName,
      'map': widget.session.currentMap.toJson(),
    });
    _webController!.runJavaScript('window.DeltaEngine3D && window.DeltaEngine3D.initMap($payload);');
  }

  void _sync3dLook() {
    if (!_engineReady || _webController == null) return;
    _webController!.runJavaScript(
      'window.DeltaEngine3D && window.DeltaEngine3D.updateLook('
      '${_yaw.toStringAsFixed(4)}, ${_pitch.toStringAsFixed(4)}, "${_weapon.id}", $_scoped);',
    );
  }

  void _unlockAudio() {
    if (!_engineReady || _webController == null) return;
    _webController!.runJavaScript('window.DeltaEngine3D && window.DeltaEngine3D.unlockAudio();');
  }

  void _pushSnapshotTo3d() {
    if (!_engineReady || _webController == null) return;
    final snap = widget.session.latestSnapshot;
    if (snap == null) return;

    final players = widget.session.getInterpolatedPlayers();
    // Initialize camera yaw to our spawn facing angle on first snapshot
    if (!_yawInitialized) {
      final me = players.where((p) => p.id == widget.session.localPlayerId).firstOrNull;
      if (me != null) {
        _yaw = me.angle;
        _yawInitialized = true;
        _sync3dLook();
      }
    }

    final jsonPayload = jsonEncode({
      'phase': snap.phase.name,
      'countdownSec': snap.countdownSec,
      'players': players.map((p) => p.toJson()).toList(),
      'projectiles': snap.projectiles.map((p) => p.toJson()).toList(),
      'events': snap.events.map((e) => e.toJson()).toList(),
    });
    _webController!.runJavaScript('window.DeltaEngine3D && window.DeltaEngine3D.updateState($jsonPayload);');
  }

  @override
  void dispose() {
    _inputPump?.cancel();
    widget.session.removeListener(_onSessionUpdated);
    super.dispose();
  }

  void _pushInput({bool force = false}) {
    // Convert virtual left joystick (x = right, y = down) into 3D camera-relative world movement!
    // Forward = -_moveStick.dy along (cos(yaw), sin(yaw))
    // Strafe Right = +_moveStick.dx along (-sin(yaw), cos(yaw))
    final forward = -_moveStick.dy;
    final strafe = _moveStick.dx;
    final cosY = math.cos(_yaw);
    final sinY = math.sin(_yaw);
    final worldMoveX = forward * cosY - strafe * sinY;
    final worldMoveY = forward * sinY + strafe * cosY;

    widget.session.sendInput(
      PlayerInput(
        moveX: worldMoveX.clamp(-1.0, 1.0),
        moveY: worldMoveY.clamp(-1.0, 1.0),
        aimAngle: _yaw,
        firing: _fireButtonDown,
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

    _pushSnapshotTo3d();
    setState(() {});
  }

  void _handleLookDrag(DragUpdateDetails details) {
    _unlockAudio();
    final sens = _scoped ? 0.0024 : 0.0062;
    _yaw += details.delta.dx * sens;
    _pitch = (_pitch - details.delta.dy * sens * 0.72).clamp(-0.52, 0.52);
    _sync3dLook();
  }

  void _toggleMute() {
    _unlockAudio();
    setState(() => _muted = !_muted);
    _webController?.runJavaScript('window.DeltaEngine3D && window.DeltaEngine3D.setMuted($_muted);');
  }

  Future<void> _confirmLeave() async {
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
            // Fullscreen Hardware-Accelerated 3D WebGL Viewport
            Positioned.fill(
              child: _webController != null
                  ? IgnorePointer(child: WebViewWidget(controller: _webController!))
                  : const ColoredBox(color: DeltaTheme.bgDark),
            ),

            // Fullscreen FPS Touch-Drag Look Layer (underneath touch buttons!)
            if (isAlive)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (_) => _unlockAudio(),
                  onPanStart: (_) => _unlockAudio(),
                  onPanUpdate: _handleLookDrag,
                ),
              ),

            // Top Compact Tactical HUD
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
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
                                width: 64,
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
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),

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
                              const Icon(Icons.all_inclusive, color: DeltaTheme.sandAccent, size: 15),
                              const SizedBox(width: 8),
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

                        // Audio Mute / Unmute Button
                        IconButton(
                          onPressed: _toggleMute,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black.withValues(alpha: 0.6),
                          ),
                          icon: Icon(
                            _muted ? Icons.volume_off : Icons.volume_up,
                            color: _muted ? DeltaTheme.danger : DeltaTheme.sandAccent,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 6),

                        // Exit Button
                        IconButton(
                          onPressed: _confirmLeave,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black.withValues(alpha: 0.6),
                          ),
                          icon: const Icon(Icons.exit_to_app, color: Colors.white70, size: 20),
                        ),
                      ],
                    ),

                    if (feed.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final entry in feed.take(3))
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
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

            // Eliminated Spectator Banner OR FPS Touch Controls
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
                    scoped: _scoped,
                    onMoveChanged: (delta) {
                      _unlockAudio();
                      _moveStick = delta;
                    },
                    onFireButtonChanged: (pressed) {
                      _unlockAudio();
                      _fireButtonDown = pressed;
                      _pushInput(force: true);
                    },
                    onSwitchWeapon: () {
                      _unlockAudio();
                      setState(() {
                        _weapon = _weapon.next;
                        if (_weapon != WeaponType.sniper) _scoped = false;
                      });
                      _sync3dLook();
                      _pushInput(force: true);
                    },
                    onToggleCrouch: () {
                      _unlockAudio();
                      setState(() => _crouching = !_crouching);
                      _pushInput(force: true);
                    },
                    onToggleScope: () {
                      _unlockAudio();
                      if (_weapon == WeaponType.sniper) {
                        setState(() => _scoped = !_scoped);
                        _sync3dLook();
                      }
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
