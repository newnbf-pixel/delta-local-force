import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../game/delta_flame_game.dart';
import '../models/game_models.dart';
import '../network/native_bridge.dart';
import '../network/session_controller.dart';
import 'game_screen.dart';
import 'settings_screen.dart';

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
  bool _showAppDownloadQr = false;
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

  Future<void> _shareApk(AppStrings s) async {
    final ok = await NativeBridge.shareAppApk();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.shareAppFailed)),
      );
    }
  }

  Future<void> _editPlayerName(AppStrings s) async {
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

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final session = widget.session;
    final config = session.roomConfig;
    final players = session.lobbyPlayers;
    final me = session.localLobbyPlayer;
    final invite = session.hostInvite;

    final qrData = _showAppDownloadQr
        ? session.hostApkDownloadUrl
        : (invite?.toQrString() ?? '');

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
            IconButton(
              icon: const Icon(Icons.checkroom, color: DeltaTheme.sandAccent),
              tooltip: s.customizeBtn,
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SettingsScreen(settings: widget.settings),
                  ),
                );
                if (mounted) {
                  widget.session.updateLocalAppearance(
                    outfitId: widget.settings.outfitId,
                    headwearId: widget.settings.headwearId,
                  );
                }
              },
            ),
            IconButton(
              icon: const Icon(Icons.edit, color: DeltaTheme.sandAccent),
              tooltip: s.editPlayerNameBtn,
              onPressed: () => _editPlayerName(s),
            ),
            if (session.isHost)
              IconButton(
                icon: const Icon(Icons.refresh, color: DeltaTheme.sandAccent),
                tooltip: s.refreshIpBtn,
                onPressed: session.refreshHostNetwork,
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
                    // Room Info, Multi-IP Network & Bluetooth Status Card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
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
                                    Text(
                                      s.openModeLabel,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: DeltaTheme.olivePrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                Flexible(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.circle, size: 10, color: DeltaTheme.success),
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
                                      if (session.isHost && NativeBridge.isAndroid) ...[
                                        const SizedBox(height: 3),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.bluetooth,
                                              size: 13,
                                              color: session.isHostBluetoothActive
                                                  ? Colors.lightBlueAccent
                                                  : DeltaTheme.textSecondary,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              session.isHostBluetoothActive
                                                  ? s.btServerReady
                                                  : s.btEnableBtn,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: session.isHostBluetoothActive
                                                    ? Colors.lightBlueAccent
                                                    : DeltaTheme.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 4),
                                      if (session.isHost)
                                        Text(
                                          session.hostIps
                                              .map((ip) => '$ip:${session.hostPort}')
                                              .join('\n'),
                                          textAlign: TextAlign.end,
                                          textDirection: TextDirection.ltr,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: DeltaTheme.textSecondary,
                                            fontFamily: 'monospace',
                                          ),
                                        )
                                      else
                                        Text(
                                          session.isClientBluetooth
                                              ? 'Bluetooth Direct • ${session.pingMs} ms'
                                              : 'Wi-Fi • ${session.pingMs} ms',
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
                                ),
                              ],
                            ),

                            // Host QR Code + Mode Switcher (Join QR vs Offline APK Download QR)
                            if (session.isHost && invite != null) ...[
                              const Divider(height: 20, color: DeltaTheme.border),
                              if (session.canHostServeApk) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: ChoiceChip(
                                        label: Center(child: Text(s.qrModeJoin)),
                                        selected: !_showAppDownloadQr,
                                        selectedColor: DeltaTheme.sandAccent,
                                        labelStyle: TextStyle(
                                          color: !_showAppDownloadQr ? Colors.black : DeltaTheme.textPrimary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                        ),
                                        onSelected: (_) => setState(() => _showAppDownloadQr = false),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: ChoiceChip(
                                        label: Center(child: Text(s.qrModeApp)),
                                        selected: _showAppDownloadQr,
                                        selectedColor: Colors.lightBlueAccent,
                                        labelStyle: TextStyle(
                                          color: _showAppDownloadQr ? Colors.black : DeltaTheme.textPrimary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                        ),
                                        onSelected: (_) => setState(() => _showAppDownloadQr = true),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                              ],

                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: QrImageView(
                                  data: qrData,
                                  version: QrVersions.auto,
                                  size: 205,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (_showAppDownloadQr) ...[
                                Text(
                                  session.hostApkDownloadUrl,
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(
                                    color: Colors.lightBlueAccent,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 4),
                              ],
                              Text(
                                _showAppDownloadQr ? s.qrAppHint : s.hotspotHint,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: DeltaTheme.textSecondary,
                                ),
                              ),

                              // Android Host Connectivity & Share Controls
                              if (NativeBridge.isAndroid) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    if (!session.isHostBluetoothActive)
                                      ActionChip(
                                        avatar: const Icon(Icons.bluetooth, size: 16, color: Colors.lightBlueAccent),
                                        label: Text(s.btEnableBtn, style: const TextStyle(fontSize: 12)),
                                        onPressed: () async {
                                          final ok = await session.enableHostBluetooth();
                                          if (!ok && context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(content: Text(s.btTurnOnHint)),
                                            );
                                          }
                                        },
                                      )
                                    else
                                      ActionChip(
                                        avatar: const Icon(Icons.bluetooth_searching, size: 16, color: Colors.lightBlueAccent),
                                        label: Text(s.btMakeVisibleBtn, style: const TextStyle(fontSize: 12)),
                                        onPressed: NativeBridge.btMakeDiscoverable,
                                      ),
                                    ActionChip(
                                      avatar: const Icon(Icons.share, size: 16, color: DeltaTheme.sandAccent),
                                      label: Text(s.shareAppBtn, style: const TextStyle(fontSize: 12)),
                                      onPressed: () => _shareApk(s),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Ordered Players List + Host Add AI Bot Button
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${s.playersList} (${session.connectedPlayerCount}/${config?.maxPlayers ?? 8})',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        if (session.isHost &&
                            session.connectedPlayerCount < (config?.maxPlayers ?? 8))
                          TextButton.icon(
                            onPressed: () => session.addBotToLobby(
                              isArabic: widget.settings.isArabic,
                            ),
                            icon: const Icon(Icons.smart_toy, size: 18, color: DeltaTheme.sandAccent),
                            label: Text(
                              s.addBotBtn,
                              style: const TextStyle(
                                color: DeltaTheme.sandAccent,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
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
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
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
                              ] else ...[
                                const SizedBox(width: 6),
                                Icon(
                                  player.transport == 'ai'
                                      ? Icons.smart_toy
                                      : (player.transport == 'bt' ? Icons.bluetooth : Icons.wifi),
                                  size: 14,
                                  color: player.transport == 'ai'
                                      ? DeltaTheme.sandAccent
                                      : (player.transport == 'bt'
                                          ? Colors.lightBlueAccent
                                          : DeltaTheme.textSecondary),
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
