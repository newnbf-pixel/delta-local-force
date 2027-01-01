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
import '../game/tactical_map_dialog.dart';
import '../game/touch_controls.dart';
import '../models/game_models.dart';
import '../models/weapon.dart';
import '../network/session_controller.dart';
import 'result_screen.dart';
import 'settings_screen.dart';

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

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  WebViewController? _webController;
  bool _engineReady = false;
  bool _exiting = false;
  bool _dialogOpen = false;
  Timer? _inputPump;

  // Serialized JS bridge queue: prevents overlapping runJavaScript calls from freezing Android WebView!
  bool _jsInFlight = false;
  String? _queuedLookJs;
  String? _queuedStateJs;

  // Multi-touch isolated Look & Screen-Tap/Hold Fire pointer tracking
  int? _lookPointerId;
  Offset? _lastLookPos;
  DateTime? _lookDownTime;
  double _lookTotalMoved = 0;
  int? _screenFirePointerId;
  bool _screenFireHeld = false;
  bool _screenTapFiring = false;
  Timer? _tapFireTimer;
  Timer? _holdFireTimer;

  // Local 3D FPS camera & input state
  Offset _moveStick = Offset.zero;
  double _moveMag = 0;
  double _yaw = 0;
  double _pitch = 0;
  bool _yawInitialized = false;
  bool _fireButtonDown = false;
  WeaponType _weapon = WeaponType.assault;
  PlayerStance _stance = PlayerStance.standing;
  bool _scoped = false;
  bool _steadyBreath = false;
  int _sniperZoom = 8; // 4x / 8x / 14x / 20x variable sniper magnification!
  bool _muted = false;
  bool _navigatedOut = false;

  // Tactical Map & Battle Plan state
  Offset? _waypoint;
  String _activePlan = '';

  bool get _supportsWebView => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _muted = !widget.settings.soundEnabled;
    widget.session.setTrueBallistics(widget.settings.trueBallistics);
    widget.settings.addListener(_onSettingsChanged);
    widget.session.addListener(_onSessionUpdated);
    if (_supportsWebView) {
      _init3dEngine();
    }

    _inputPump = Timer.periodic(
      const Duration(milliseconds: 33),
      (_) {
        if (!_exiting && !_dialogOpen) {
          _pushInput();
        }
      },
    );
  }

  void _onSettingsChanged() {
    if (_exiting || !mounted) return;
    widget.session.setTrueBallistics(widget.settings.trueBallistics);
    widget.session.updateLocalAppearance(
      outfitId: widget.settings.outfitId,
      headwearId: widget.settings.headwearId,
    );
    _muted = !widget.settings.soundEnabled;
    final cfgJson = jsonEncode(widget.settings.to3dConfigJson());
    _runJsDirect('window.DeltaEngine3D && window.DeltaEngine3D.applySettings($cfgJson);');
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_exiting) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _set3dPaused(true);
      if (widget.session.isHost && widget.session.roomConfig?.roomCode == 'SOLO') {
        widget.session.setPaused(true);
      }
    } else if (state == AppLifecycleState.resumed && !_dialogOpen) {
      _set3dPaused(false);
      if (widget.session.isHost && widget.session.roomConfig?.roomCode == 'SOLO') {
        widget.session.setPaused(false);
      }
    }
  }

  void _init3dEngine() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(DeltaTheme.bgDark)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (_exiting || !mounted) return;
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

  void _runJsDirect(String js) {
    if (!_engineReady || _exiting || _webController == null) return;
    _webController!.runJavaScript(js).catchError((_) {});
  }

  /// Pumps queued look/state updates one at a time so Android WebView IPC never backs up!
  void _drainJsQueue() {
    if (_jsInFlight || !_engineReady || _exiting || _webController == null) return;

    final look = _queuedLookJs;
    final state = _queuedStateJs;
    if (look == null && state == null) return;

    _queuedLookJs = null;
    _queuedStateJs = null;
    _jsInFlight = true;

    final combined = '${look ?? ""}${state ?? ""}';
    _webController!.runJavaScript(combined).catchError((_) {}).whenComplete(() {
      _jsInFlight = false;
      if (!_exiting && (_queuedLookJs != null || _queuedStateJs != null)) {
        _drainJsQueue();
      }
    });
  }

  void _initialize3dMap() {
    final payload = jsonEncode({
      'localPlayerId': widget.session.localPlayerId,
      'localPlayerName': widget.session.localLobbyPlayer?.name ?? widget.settings.playerName,
      'map': widget.session.currentMap.toJson(),
      'settings': widget.settings.to3dConfigJson(),
    });
    _runJsDirect('window.DeltaEngine3D && window.DeltaEngine3D.initMap($payload);');
  }

  void _sync3dLook() {
    if (!_engineReady || _exiting) return;
    _queuedLookJs =
        'window.DeltaEngine3D && window.DeltaEngine3D.updateLook('
        '${_yaw.toStringAsFixed(4)}, ${_pitch.toStringAsFixed(4)}, "${_weapon.id}", $_scoped, $_sniperZoom);';
    _drainJsQueue();
  }

  void _setSteadyBreath(bool active) {
    if (_steadyBreath == active) return;
    setState(() => _steadyBreath = active);
    _runJsDirect('window.DeltaEngine3D && window.DeltaEngine3D.setSteadyBreath($active);');
  }

  void _sync3dWaypoint(Offset? wp) {
    if (wp == null) {
      _runJsDirect('window.DeltaEngine3D && window.DeltaEngine3D.setWaypoint(null, null);');
    } else {
      _runJsDirect(
        'window.DeltaEngine3D && window.DeltaEngine3D.setWaypoint(${wp.dx.toStringAsFixed(1)}, ${wp.dy.toStringAsFixed(1)});',
      );
    }
  }

  void _set3dPaused(bool paused) {
    _runJsDirect('window.DeltaEngine3D && window.DeltaEngine3D.setPaused($paused);');
  }

  void _unlockAudio() {
    _runJsDirect('window.DeltaEngine3D && window.DeltaEngine3D.unlockAudio();');
  }

  void _shutdown3dEngine() {
    final wc = _webController;
    _engineReady = false;
    _queuedLookJs = null;
    _queuedStateJs = null;
    if (wc != null) {
      wc.runJavaScript('window.DeltaEngine3D && window.DeltaEngine3D.shutdown();').catchError((_) {});
      wc.loadHtmlString('<html><body style="background:#0e1310"></body></html>').catchError((_) {});
    }
  }

  void _pushSnapshotTo3d() {
    if (!_engineReady || _exiting || _dialogOpen) return;
    final snap = widget.session.latestSnapshot;
    if (snap == null) return;

    // Pass authoritative snap.players directly so engine3d.js performs single-stage silky 60fps damping (ZERO double-lerp jitter!)
    final players = snap.players;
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
      'pickups': snap.pickups.map((pk) => pk.toJson()).toList(),
      'events': snap.events.map((e) => e.toJson()).toList(),
    });
    _queuedStateJs = 'window.DeltaEngine3D && window.DeltaEngine3D.updateState($jsonPayload);';
    _drainJsQueue();
  }

  void _clearTouchFireState() {
    _holdFireTimer?.cancel();
    _holdFireTimer = null;
    _tapFireTimer?.cancel();
    _tapFireTimer = null;
    _lookPointerId = null;
    _lastLookPos = null;
    _lookDownTime = null;
    _lookTotalMoved = 0;
    _screenFirePointerId = null;
    _screenFireHeld = false;
    _screenTapFiring = false;
    _fireButtonDown = false;
  }

  void _triggerScreenTapFire() {
    _tapFireTimer?.cancel();
    _screenTapFiring = true;
    _pushInput(force: true);
    _tapFireTimer = Timer(const Duration(milliseconds: 115), () {
      _screenTapFiring = false;
      if (!_exiting) _pushInput(force: true);
    });
  }

  @override
  void dispose() {
    _exiting = true;
    WidgetsBinding.instance.removeObserver(this);
    _inputPump?.cancel();
    _clearTouchFireState();
    widget.settings.removeListener(_onSettingsChanged);
    widget.session.removeListener(_onSessionUpdated);
    _shutdown3dEngine();
    super.dispose();
  }

  Future<void> _exitToHome() async {
    if (_exiting) return;
    _exiting = true;
    _navigatedOut = true;
    _inputPump?.cancel();
    _clearTouchFireState();
    widget.settings.removeListener(_onSettingsChanged);
    widget.session.removeListener(_onSessionUpdated);
    _shutdown3dEngine();

    try {
      await widget.session
          .leaveSession(notify: false)
          .timeout(const Duration(milliseconds: 900));
    } catch (_) {}

    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  void _pushInput({bool force = false}) {
    if (_exiting) return;
    final forward = -_moveStick.dy;
    final strafe = _moveStick.dx;
    final cosY = math.cos(_yaw);
    final sinY = math.sin(_yaw);
    final worldMoveX = forward * cosY - strafe * sinY;
    final worldMoveY = forward * sinY + strafe * cosY;

    final isFiring = _fireButtonDown || _screenFireHeld || _screenTapFiring;
    final sprinting = _stance == PlayerStance.standing && forward > 0.72 && _moveMag > 0.8;

    widget.session.sendInput(
      PlayerInput(
        moveX: worldMoveX.clamp(-1.0, 1.0),
        moveY: worldMoveY.clamp(-1.0, 1.0),
        aimAngle: _yaw,
        aimPitch: _pitch,
        firing: isFiring,
        scoped: _scoped,
        weapon: _weapon,
        stance: _stance,
        sprinting: sprinting,
      ),
      forceImmediate: force,
    );
  }

  void _onSessionUpdated() {
    if (!mounted || _navigatedOut || _exiting) return;
    final session = widget.session;

    if (session.disconnectErrorCode != null) {
      final s = AppStrings.of(context);
      final msg = s.errorFromCode(session.disconnectErrorCode!);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      _exitToHome();
      return;
    }

    if (session.phase == GamePhase.finished) {
      _navigatedOut = true;
      _exiting = true;
      _inputPump?.cancel();
      _clearTouchFireState();
      widget.settings.removeListener(_onSettingsChanged);
      widget.session.removeListener(_onSessionUpdated);
      _shutdown3dEngine();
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
      _exiting = true;
      _inputPump?.cancel();
      _clearTouchFireState();
      widget.settings.removeListener(_onSettingsChanged);
      widget.session.removeListener(_onSessionUpdated);
      _shutdown3dEngine();
      Navigator.of(context).pop();
      return;
    }

    _pushSnapshotTo3d();
    if (!_dialogOpen) {
      setState(() {});
    }
  }

  void _applyLookDelta(Offset delta) {
    final double baseSens;
    final double userMult;
    if (_scoped && _weapon == WeaponType.sniper) {
      baseSens = _sniperZoom >= 20
          ? 0.00028
          : (_sniperZoom >= 14 ? 0.00044 : (_sniperZoom >= 8 ? 0.00082 : 0.00145));
      userMult = widget.settings.scopeSensitivity;
    } else if (_scoped) {
      baseSens = 0.0021;
      userMult = widget.settings.scopeSensitivity;
    } else {
      baseSens = 0.0040;
      userMult = widget.settings.aimSensitivity;
    }
    // Precision Non-Linear Micro-Aim Curve:
    // Tiny micro-drags (< 6px) get fine 0.56x-0.78x damping for pixel-level headshots,
    // while fast swipes ramp smoothly up to 1.12x for responsive 180-degree turns!
    final speed = delta.distance;
    final double curve;
    if (_scoped) {
      curve = speed < 5.0 ? (0.58 + (speed / 5.0) * 0.32) : 0.96;
    } else if (speed < 6.0) {
      curve = 0.56 + (speed / 6.0) * 0.24;
    } else {
      curve = 0.80 + ((speed - 6.0) / 34.0).clamp(0.0, 0.32);
    }
    final sens = baseSens * curve * userMult;
    _yaw += delta.dx * sens;
    _pitch = (_pitch - delta.dy * sens * 0.62).clamp(-1.08, 0.88);
    _sync3dLook();
  }

  void _toggleMute() {
    _unlockAudio();
    setState(() => _muted = !_muted);
    _runJsDirect('window.DeltaEngine3D && window.DeltaEngine3D.setMuted($_muted);');
  }

  Future<void> _openTacticalMap(AppStrings s) async {
    if (_exiting || _dialogOpen) return;
    _dialogOpen = true;
    _clearTouchFireState();
    _moveStick = Offset.zero;
    final snap = widget.session.latestSnapshot;
    final isSolo = widget.session.roomConfig?.roomCode == 'SOLO';
    if (isSolo) widget.session.setPaused(true);
    _set3dPaused(true);

    await showDialog<void>(
      context: context,
      builder: (_) => TacticalMapDialog(
        map: widget.session.currentMap,
        players: snap?.players ?? const [],
        pickups: snap?.pickups ?? const [],
        localPlayerId: widget.session.localPlayerId,
        localYaw: _yaw,
        currentWaypoint: _waypoint,
        activePlan: _activePlan.isEmpty ? s.battlePlans.first : _activePlan,
        onWaypointChanged: (wp) {
          setState(() => _waypoint = wp);
          _sync3dWaypoint(wp);
        },
        onPlanChanged: (plan) => setState(() => _activePlan = plan),
      ),
    );

    _dialogOpen = false;
    if (!_exiting && mounted) {
      _set3dPaused(false);
      if (isSolo) widget.session.setPaused(false);
      setState(() {});
    }
  }

  Future<void> _showRenameDialogInGame(AppStrings s) async {
    final current = widget.session.localLobbyPlayer?.name ?? widget.settings.playerName;
    final ctrl = TextEditingController(text: current);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DeltaTheme.surface,
        title: Text(s.editPlayerNameBtn),
        content: TextField(
          controller: ctrl,
          maxLength: 18,
          autofocus: true,
          decoration: InputDecoration(
            hintText: s.playerNameHint,
            prefixIcon: const Icon(Icons.edit, color: DeltaTheme.sandAccent),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            style: ElevatedButton.styleFrom(minimumSize: const Size(96, 44)),
            child: Text(s.saveNameBtn),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName != null && newName.isNotEmpty && mounted) {
      await widget.settings.setPlayerName(newName);
      widget.session.renameLocalPlayer(newName);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${s.nameSavedMsg}: $newName')),
        );
      }
    }
  }

  Future<void> _openPauseMenu(AppStrings s) async {
    if (_exiting || _dialogOpen) return;
    _dialogOpen = true;
    _clearTouchFireState();
    _moveStick = Offset.zero;
    final isHost = widget.session.isHost;
    if (isHost) widget.session.setPaused(true);
    _set3dPaused(true);

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final sens = widget.settings.aimSensitivity;
          return AlertDialog(
            backgroundColor: DeltaTheme.surface,
            title: Row(
              children: [
                const Icon(Icons.pause_circle, color: DeltaTheme.sandAccent),
                const SizedBox(width: 8),
                Expanded(child: Text(s.pausedTitle)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Aim Sensitivity Precision Slider
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        s.aimSensitivityLabel,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${sens.toStringAsFixed(1)}x',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: DeltaTheme.sandAccent,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: sens,
                    min: 0.4,
                    max: 2.0,
                    divisions: 16,
                    activeColor: DeltaTheme.sandAccent,
                    onChanged: (v) {
                      widget.settings.setAimSensitivity(v);
                      setDialogState(() {});
                    },
                  ),
                  const SizedBox(height: 6),
                  ElevatedButton.icon(
                    onPressed: () => Navigator.of(ctx).pop('resume'),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(s.resumeBtn),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(ctx).pop('settings'),
                    icon: const Icon(Icons.tune, color: DeltaTheme.sandAccent),
                    label: Text(s.settingsTitle),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(ctx).pop('rename'),
                    icon: const Icon(Icons.edit, color: DeltaTheme.sandAccent),
                    label: Text(s.editPlayerNameBtn),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(ctx).pop('map'),
                    icon: const Icon(Icons.map, color: DeltaTheme.sandAccent),
                    label: Text(s.openMapBtn),
                  ),
                  if (isHost) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(ctx).pop('finish'),
                      icon: const Icon(Icons.emoji_events, color: DeltaTheme.sandAccent),
                      label: Text(s.finishAndScoreBtn),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: () => Navigator.of(ctx).pop('leave'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DeltaTheme.danger,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.exit_to_app),
                    label: Text(s.leaveRoom),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    _dialogOpen = false;
    if (!mounted || _exiting) return;

    if (action == 'leave') {
      await _exitToHome();
      return;
    }
    if (action == 'finish' && isHost) {
      widget.session.finishMatchNow();
      return;
    }
    if (action == 'map') {
      _openTacticalMap(s);
      return;
    }
    if (action == 'settings') {
      _dialogOpen = true;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => SettingsScreen(settings: widget.settings)),
      );
      _dialogOpen = false;
      if (!mounted || _exiting) return;
    }
    if (action == 'rename') {
      _dialogOpen = true;
      await _showRenameDialogInGame(s);
      _dialogOpen = false;
      if (!mounted || _exiting) return;
    }

    _set3dPaused(false);
    if (isHost && widget.session.phase == GamePhase.playing) {
      widget.session.setPaused(false);
    }
    setState(() {});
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
    final armor = (me?.armor ?? 0).round();
    final kills = me?.kills ?? 0;
    final score = me?.score ?? 0;
    final respawnSec = (me?.respawnSec ?? 0).ceil();
    final isEndless = session.roomConfig?.mode == MatchMode.endless;
    final feed = session.recentFeed;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_exiting) _openPauseMenu(s);
      },
      child: Scaffold(
        backgroundColor: DeltaTheme.bgDark,
        body: Stack(
          children: [
            // Fullscreen Hardware-Accelerated 3D WebGL Engine
            Positioned.fill(
              child: _webController != null
                  ? IgnorePointer(child: WebViewWidget(controller: _webController!))
                  : const ColoredBox(color: DeltaTheme.bgDark),
            ),

            // Isolated Multi-Touch Look + Optional Screen-Tap/Hold Fire Layer
            if (isAlive)
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (ev) {
                    _unlockAudio();
                    final sz = MediaQuery.of(context).size;
                    final inLeftJoystick = ev.position.dx < 145 && ev.position.dy > sz.height - 175;
                    final inTopBar = ev.position.dy < 44;
                    if (inLeftJoystick || inTopBar) return;

                    final allowScreenFire =
                        widget.settings.fireControlMode != FireControlMode.button;

                    if (_lookPointerId == null) {
                      _lookPointerId = ev.pointer;
                      _lastLookPos = ev.position;
                      _lookDownTime = DateTime.now();
                      _lookTotalMoved = 0;

                      if (allowScreenFire) {
                        _holdFireTimer?.cancel();
                        final downPtr = ev.pointer;
                        _holdFireTimer = Timer(const Duration(milliseconds: 170), () {
                          if (!_exiting &&
                              _lookPointerId == downPtr &&
                              _lookTotalMoved < 11.0) {
                            _screenFireHeld = true;
                            _pushInput(force: true);
                          }
                        });
                      }
                    } else if (allowScreenFire && _screenFirePointerId == null) {
                      // 2nd finger on screen while aiming -> instant zero-latency firing!
                      _screenFirePointerId = ev.pointer;
                      _screenFireHeld = true;
                      _pushInput(force: true);
                    }
                  },
                  onPointerMove: (ev) {
                    if (ev.pointer == _lookPointerId && _lastLookPos != null) {
                      final delta = ev.position - _lastLookPos!;
                      _lookTotalMoved += delta.distance;
                      if (_lookTotalMoved >= 11.0 && !_screenFireHeld) {
                        _holdFireTimer?.cancel();
                      }
                      _applyLookDelta(delta);
                      _lastLookPos = ev.position;
                    }
                  },
                  onPointerUp: (ev) {
                    if (ev.pointer == _screenFirePointerId) {
                      _screenFirePointerId = null;
                      _screenFireHeld = false;
                      _pushInput(force: true);
                    }
                    if (ev.pointer == _lookPointerId) {
                      _holdFireTimer?.cancel();
                      final wasHolding = _screenFireHeld && _screenFirePointerId == null;
                      final allowScreenFire =
                          widget.settings.fireControlMode != FireControlMode.button;
                      final elapsedMs = _lookDownTime == null
                          ? 999
                          : DateTime.now().difference(_lookDownTime!).inMilliseconds;
                      final wasQuickTap =
                          allowScreenFire && !wasHolding && elapsedMs < 240 && _lookTotalMoved < 16.0;

                      _lookPointerId = null;
                      _lastLookPos = null;
                      _lookDownTime = null;
                      _lookTotalMoved = 0;

                      if (wasHolding) {
                        _screenFireHeld = false;
                        _pushInput(force: true);
                      } else if (wasQuickTap) {
                        _triggerScreenTapFire();
                      }
                    }
                  },
                  onPointerCancel: (ev) {
                    if (ev.pointer == _screenFirePointerId) {
                      _screenFirePointerId = null;
                      _screenFireHeld = false;
                      _pushInput(force: true);
                    }
                    if (ev.pointer == _lookPointerId) {
                      _holdFireTimer?.cancel();
                      _lookPointerId = null;
                      _lastLookPos = null;
                      _lookDownTime = null;
                      _lookTotalMoved = 0;
                      if (_screenFireHeld && _screenFirePointerId == null) {
                        _screenFireHeld = false;
                        _pushInput(force: true);
                      }
                    }
                  },
                ),
              ),

            // Ultra-Compact Non-Obstructive Top Tactical HUD
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        // Merged Slim Stats Pill: HP + Armor + Score + Kills + Alive
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.52),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                              width: 0.9,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.favorite, color: DeltaTheme.danger, size: 12),
                              const SizedBox(width: 3),
                              SizedBox(
                                width: 42,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    LinearProgressIndicator(
                                      value: (hp / 100.0).clamp(0.0, 1.0),
                                      minHeight: 4.5,
                                      borderRadius: BorderRadius.circular(2),
                                      backgroundColor: Colors.white12,
                                      color: hp > 50
                                          ? DeltaTheme.success
                                          : (hp > 25 ? DeltaTheme.sandAccent : DeltaTheme.danger),
                                    ),
                                    if (armor > 0) ...[
                                      const SizedBox(height: 1.5),
                                      LinearProgressIndicator(
                                        value: (armor / 100.0).clamp(0.0, 1.0),
                                        minHeight: 3.0,
                                        borderRadius: BorderRadius.circular(2),
                                        backgroundColor: Colors.white12,
                                        color: Colors.lightBlueAccent,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '$hp',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 10.5),
                              ),
                              Container(
                                width: 1,
                                height: 12,
                                margin: const EdgeInsets.symmetric(horizontal: 6),
                                color: Colors.white24,
                              ),
                              const Icon(Icons.stars, color: Color(0xFFFFD54F), size: 12),
                              const SizedBox(width: 2),
                              Text(
                                '$score',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 10.5,
                                  color: Color(0xFFFFD54F),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.military_tech, color: DeltaTheme.sandAccent, size: 12),
                              const SizedBox(width: 1),
                              Text(
                                '$kills',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 10.5),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.groups, color: DeltaTheme.success, size: 12),
                              const SizedBox(width: 1),
                              Text(
                                '$aliveCount',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 10.5),
                              ),
                            ],
                          ),
                        ),

                        const Spacer(),

                        // Compact Top-Right Mini Action Pills (TPP/FPP, Map, Mute, Pause)
                        GestureDetector(
                          onTap: () {
                            _unlockAudio();
                            widget.settings.toggleCameraMode();
                          },
                          child: Container(
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            decoration: BoxDecoration(
                              color: widget.settings.isThirdPerson
                                  ? DeltaTheme.olivePrimary.withValues(alpha: 0.78)
                                  : Colors.black.withValues(alpha: 0.52),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: DeltaTheme.sandAccent.withValues(alpha: 0.6),
                                width: 0.9,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  widget.settings.isThirdPerson
                                      ? Icons.accessibility_new
                                      : Icons.visibility,
                                  size: 13,
                                  color: DeltaTheme.sandAccent,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  widget.settings.isThirdPerson
                                      ? s.camToggleShortTpp
                                      : s.camToggleShortFpp,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        _MiniHudIconBtn(
                          icon: Icons.map,
                          color: Colors.black,
                          bgColor: DeltaTheme.sandAccent.withValues(alpha: 0.85),
                          onTap: () => _openTacticalMap(s),
                        ),
                        const SizedBox(width: 4),
                        _MiniHudIconBtn(
                          icon: _muted ? Icons.volume_off : Icons.volume_up,
                          color: _muted ? DeltaTheme.danger : Colors.white,
                          bgColor: Colors.black.withValues(alpha: 0.52),
                          onTap: _toggleMute,
                        ),
                        const SizedBox(width: 4),
                        _MiniHudIconBtn(
                          icon: Icons.pause,
                          color: Colors.white,
                          bgColor: Colors.black.withValues(alpha: 0.52),
                          onTap: () => _openPauseMenu(s),
                        ),
                      ],
                    ),

                    // Subtle Battle Plan / Compact Kill Feed aligned top-right (never overlaps top-left mini radar!)
                    if (_activePlan.isNotEmpty || feed.isNotEmpty)
                      Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_activePlan.isNotEmpty)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 3),
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: DeltaTheme.olivePrimary.withValues(alpha: 0.62),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${s.battlePlanLabel}: $_activePlan',
                                    style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              for (final entry in feed.take(2))
                                Container(
                                  margin: const EdgeInsets.only(bottom: 2),
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.46),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    entry.type == 'kill'
                                        ? s.eliminatedEvent(
                                            entry.actorName ?? '?', entry.targetName ?? '?')
                                        : (entry.type == 'pickup'
                                            ? s.pickupEvent(entry.actorName ?? '?', entry.targetName)
                                            : s.disconnectedEvent(entry.actorName ?? '?')),
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: entry.type == 'pickup'
                                          ? const Color(0xFFFFD54F)
                                          : (entry.type == 'kill'
                                              ? DeltaTheme.sandAccent
                                              : DeltaTheme.textSecondary),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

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
                        snap.countdownSec > 0.2 ? '${snap.countdownSec.ceil()}' : s.fightGo,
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

            if (!isAlive)
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 24),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(
                      color: (isEndless ? DeltaTheme.olivePrimary : DeltaTheme.danger)
                          .withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      isEndless && respawnSec > 0
                          ? s.respawningBanner(respawnSec)
                          : s.eliminatedBanner,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 13.5,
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
                    stance: _stance,
                    hidden: me?.hidden ?? false,
                    scoped: _scoped,
                    steadyBreath: _steadyBreath,
                    sniperZoom: _sniperZoom,
                    showFireButton: widget.settings.fireControlMode != FireControlMode.screenTap,
                    onMoveChanged: (delta, mag) {
                      _unlockAudio();
                      _moveStick = delta;
                      _moveMag = mag;
                    },
                    onFireButtonChanged: (pressed) {
                      _unlockAudio();
                      _fireButtonDown = pressed;
                      _pushInput(force: true);
                    },
                    onFireDragAim: (details) {
                      _unlockAudio();
                      _applyLookDelta(details.delta);
                    },
                    onSelectWeapon: (w) {
                      _unlockAudio();
                      setState(() {
                        _weapon = w;
                        if (!WeaponSpec.of(w).supportsScope) {
                          _scoped = false;
                          _steadyBreath = false;
                        }
                      });
                      _sync3dLook();
                      _pushInput(force: true);
                    },
                    onSelectStance: (st) {
                      _unlockAudio();
                      setState(() => _stance = st);
                      _pushInput(force: true);
                    },
                    onToggleScope: () {
                      _unlockAudio();
                      if (WeaponSpec.of(_weapon).supportsScope) {
                        setState(() {
                          _scoped = !_scoped;
                          if (!_scoped) _steadyBreath = false;
                        });
                        _sync3dLook();
                        _pushInput(force: true);
                      }
                    },
                    onToggleSteadyBreath: () {
                      _unlockAudio();
                      _setSteadyBreath(!_steadyBreath);
                    },
                    onSelectSniperZoom: (z) {
                      _unlockAudio();
                      setState(() => _sniperZoom = z);
                      _sync3dLook();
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

class _MiniHudIconBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bgColor;
  final VoidCallback onTap;

  const _MiniHudIconBtn({
    required this.icon,
    required this.color,
    required this.bgColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 0.8,
          ),
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: color, size: 15),
      ),
    );
  }
}
