import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../game/delta_flame_game.dart';
import '../models/game_models.dart';
import '../network/session_controller.dart';
import 'game_screen.dart';

class ResultScreen extends StatefulWidget {
  final SettingsService settings;
  final SessionController session;

  const ResultScreen({
    super.key,
    required this.settings,
    required this.session,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionUpdated);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionUpdated);
    super.dispose();
  }

  void _onSessionUpdated() {
    if (!mounted || _navigated) return;
    final session = widget.session;

    if (session.disconnectErrorCode != null) {
      _navigated = true;
      final s = AppStrings.of(context);
      final msg = s.errorFromCode(session.disconnectErrorCode!);
      session.leaveSession();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }

    if (session.phase == GamePhase.countdown || session.phase == GamePhase.playing) {
      _navigated = true;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => GameScreen(
            settings: widget.settings,
            session: widget.session,
          ),
        ),
      );
      return;
    }

    if (session.phase == GamePhase.lobby) {
      _navigated = true;
      Navigator.of(context).pop();
      return;
    }

    setState(() {});
  }

  String _reasonText(AppStrings s, String reason) => switch (reason) {
        'last_standing' => s.reasonLastStanding,
        'manual_finish' => s.reasonManualFinish,
        'all_disconnected' => s.reasonAllDisconnected,
        _ => s.drawLabel,
      };

  Future<void> _leave() async {
    await widget.session.leaveSession();
    if (mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = widget.session;
    final result = session.matchResult;
    final standings = result?.standings ?? const <PlayerSnapshot>[];
    final canRematch = session.connectedPlayerCount >= 2;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.roundOver),
          automaticallyImplyLeading: false,
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: DeltaTheme.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: DeltaTheme.sandAccent, width: 2),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.emoji_events,
                            size: 54,
                            color: DeltaTheme.sandAccent,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            result?.winnerName != null ? s.winnerLabel : s.drawLabel,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                              color: DeltaTheme.sandAccent,
                            ),
                          ),
                          if (result?.winnerName != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              result!.winnerName!,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Text(
                            _reasonText(s, result?.reason ?? 'last_standing'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: DeltaTheme.textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    for (var i = 0; i < standings.length; i++)
                      _StandingRow(rank: i + 1, player: standings[i], s: s),

                    const SizedBox(height: 20),

                    if (session.isHost) ...[
                      ElevatedButton.icon(
                        onPressed: canRematch ? session.startRematch : null,
                        icon: const Icon(Icons.replay, size: 24),
                        label: Text(canRematch ? s.rematchBtn : s.needTwoPlayers),
                      ),
                      if (session.roomConfig?.roomCode != 'SOLO') ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: session.returnToLobby,
                          icon: const Icon(Icons.groups),
                          label: Text(s.backToLobbyBtn),
                        ),
                      ],
                    ] else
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
                              s.waitingHostRematch,
                              style: const TextStyle(color: DeltaTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),

                    const SizedBox(height: 10),

                    TextButton.icon(
                      onPressed: _leave,
                      icon: const Icon(Icons.exit_to_app, color: DeltaTheme.danger),
                      label: Text(
                        s.leaveRoom,
                        style: const TextStyle(color: DeltaTheme.danger),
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

class _StandingRow extends StatelessWidget {
  final int rank;
  final PlayerSnapshot player;
  final AppStrings s;

  const _StandingRow({
    required this.rank,
    required this.player,
    required this.s,
  });

  @override
  Widget build(BuildContext context) {
    final statusText = !player.connected
        ? s.statusOffline
        : (player.alive ? s.statusAlive : s.statusEliminated);
    final statusColor = !player.connected
        ? DeltaTheme.textSecondary
        : (player.alive ? DeltaTheme.success : DeltaTheme.danger);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: DeltaFlameGame
              .squadColors[player.colorIndex % DeltaFlameGame.squadColors.length],
          child: Text(
            '#$rank',
            style: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
        ),
        title: Text(player.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(statusText, style: TextStyle(color: statusColor, fontSize: 12)),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.stars, color: Color(0xFFFFD54F), size: 16),
                const SizedBox(width: 4),
                Text(
                  '${player.score} ${s.scoreLabel}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFFFD54F),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            Text(
              '${player.kills} ${s.killsLabel}',
              style: const TextStyle(fontSize: 11.5, color: DeltaTheme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
