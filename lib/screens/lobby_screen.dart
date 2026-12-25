import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../game/delta_flame_game.dart';
import '../models/game_models.dart';
import '../network/session_controller.dart';
import 'game_screen.dart';

class LobbyScreen extends StatefulWidget {
  final SettingsService settings;
  final SessionController session;

  const LobbyScreen({
    super.key,
    required this.settings,
    required this.session,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  bool _showQr = true;
  bool _inGameRoute = false;
  bool _handledDisconnect = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    final session = widget.session;

    if (session.disconnectErrorCode != null && !_handledDisconnect) {
      _handledDisconnect = true;
      final s = AppStrings.of(context);
      final msg = s.errorFromCode(session.disconnectErrorCode!);
      session.leaveSession();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }

    if ((session.phase == GamePhase.countdown || session.phase == GamePhase.playing) &&
        !_inGameRoute) {
      _inGameRoute = true;
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) => GameScreen(
                settings: widget.settings,
                session: widget.session,
              ),
            ),
          )
          .then((_) {
            _inGameRoute = false;
            if (mounted) setState(() {});
          });
      return;
    }

    setState(() {});
  }

  Future<void> _leave() async {
    await widget.session.leaveSession();
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _onHostStartPressed(AppStrings s) async {
    final session = widget.session;
    if (session.connectedPlayerCount < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.needTwoPlayers)),
      );
      return;
    }

    if (session.areAllPlayersReady) {
      session.startMatch();
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DeltaTheme.surface,
        title: Text(s.notAllReadyTitle),
        content: Text(s.notAllReadyBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(minimumSize: const Size(110, 44)),
            child: Text(s.confirmStart),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      session.startMatch();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = widget.session;
    final config = session.roomConfig;
    final players = session.lobbyPlayers;
    final me = session.localLobbyPlayer;
    final invite = session.hostInvite;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(config?.roomName ?? s.lobbyTitle),
          leading: IconButton(
            icon: const Icon(Icons.exit_to_app),
            tooltip: session.isHost ? s.closeRoom : s.leaveRoom,
            onPressed: _leave,
          ),
          actions: [
            if (session.isHost && invite != null)
              TextButton.icon(
                onPressed: () => setState(() => _showQr = !_showQr),
                icon: Icon(
                  _showQr ? Icons.qr_code_2 : Icons.qr_code,
                  color: DeltaTheme.sandAccent,
                ),
                label: Text(
                  _showQr ? s.hideQr : s.showQr,
                  style: const TextStyle(color: DeltaTheme.sandAccent),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Room Info & Network Status Card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.roomCodeLabel,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: DeltaTheme.textSecondary,
                                      ),
                                    ),
                                    Text(
                                      config?.roomCode ?? '----',
                                      style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 3,
                                        color: DeltaTheme.sandAccent,
                                      ),
                                    ),
                                  ],
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.circle,
                                          size: 10,
                                          color: DeltaTheme.success,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          s.wifiReady,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: DeltaTheme.success,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    if (session.isHost)
                                      Text(
                                        '${session.hostIp}:${session.hostPort}',
                                        textDirection: TextDirection.ltr,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: DeltaTheme.textSecondary,
                                          fontFamily: 'monospace',
                                        ),
                                      )
                                    else
                                      Text(
                                        'Ping: ${session.pingMs} ms',
                                        textDirection: TextDirection.ltr,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: DeltaTheme.textSecondary,
                                        ),
                                      ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${s.mapName(config?.mapId ?? "desert_outpost")} • ${session.connectedPlayerCount}/${config?.maxPlayers ?? 8}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: DeltaTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),

                            // Large Clear QR Code for Host
                            if (session.isHost && invite != null && _showQr) ...[
                              const Divider(height: 22, color: DeltaTheme.border),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: QrImageView(
                                  data: invite.toQrString(),
                                  version: QrVersions.auto,
                                  size: 210,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                s.hotspotHint,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: DeltaTheme.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Ordered Players List
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${s.playersList} (${session.connectedPlayerCount}/${config?.maxPlayers ?? 8})',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    for (final player in players)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: DeltaFlameGame
                                .squadColors[player.colorIndex % DeltaFlameGame.squadColors.length],
                            child: Text(
                              player.name.isNotEmpty
                                  ? player.name.substring(0, 1).toUpperCase()
                                  : '?',
                              style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  player.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (player.isHost) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DeltaTheme.sandAccent.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: DeltaTheme.sandAccent),
                                  ),
                                  child: Text(
                                    s.hostTag,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: DeltaTheme.sandAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          trailing: _StatusChip(
                            connected: player.connected,
                            ready: player.ready,
                            s: s,
                          ),
                        ),
                      ),

                    const SizedBox(height: 16),

                    // Ready Button (for every player)
                    if (me != null)
                      OutlinedButton.icon(
                        onPressed: session.toggleReady,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: me.ready
                              ? DeltaTheme.success.withValues(alpha: 0.22)
                              : null,
                          side: BorderSide(
                            color: me.ready ? DeltaTheme.success : DeltaTheme.border,
                            width: 1.8,
                          ),
                        ),
                        icon: Icon(
                          me.ready ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: me.ready ? DeltaTheme.success : DeltaTheme.textSecondary,
                        ),
                        label: Text(me.ready ? s.cancelReady : s.markReady),
                      ),

                    const SizedBox(height: 12),

                    // Start Button (Host only) or Waiting text (Client)
                    if (session.isHost)
                      ElevatedButton.icon(
                        onPressed: session.connectedPlayerCount >= 2
                            ? () => _onHostStartPressed(s)
                            : null,
                        icon: const Icon(Icons.play_arrow, size: 26),
                        label: Text(
                          session.connectedPlayerCount >= 2
                              ? s.startGame
                              : s.needTwoPlayers,
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: DeltaTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: DeltaTheme.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              s.waitingForHost,
                              style: const TextStyle(color: DeltaTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final bool connected;
  final bool ready;
  final AppStrings s;

  const _StatusChip({
    required this.connected,
    required this.ready,
    required this.s,
  });

  @override
  Widget build(BuildContext context) {
    final color = !connected
        ? DeltaTheme.danger
        : (ready ? DeltaTheme.success : DeltaTheme.textSecondary);
    final label = !connected
        ? s.disconnectedTag
        : (ready ? s.readyTag : s.notReadyTag);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
