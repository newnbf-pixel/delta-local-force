import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../models/game_models.dart';
import '../network/ble_discovery.dart';
import '../network/network_utils.dart';
import '../network/protocol.dart';
import '../network/session_controller.dart';
import '../network/udp_discovery.dart';
import 'lobby_screen.dart';

class JoinRoomScreen extends StatefulWidget {
  final SettingsService settings;
  final SessionController session;

  const JoinRoomScreen({
    super.key,
    required this.settings,
    required this.session,
  });

  @override
  State<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends State<JoinRoomScreen> {
  final TextEditingController _codeController = TextEditingController();
  final UdpRoomScanner _udpScanner = UdpRoomScanner();
  final BleDiscoveryService _bleDiscovery = BleDiscoveryService();

  StreamSubscription<List<DiscoveredRoom>>? _udpSub;
  StreamSubscription<List<DiscoveredRoom>>? _bleSub;

  List<DiscoveredRoom> _udpRooms = [];
  List<DiscoveredRoom> _bleRooms = [];
  bool _bleScanning = false;
  bool _joining = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _udpSub = _udpScanner.roomsStream.listen((rooms) {
      if (mounted) setState(() => _udpRooms = rooms);
    });
    _bleSub = _bleDiscovery.roomsStream.listen((rooms) {
      if (mounted) setState(() => _bleRooms = rooms);
    });
    _udpScanner.start();
  }

  @override
  void dispose() {
    _udpSub?.cancel();
    _bleSub?.cancel();
    _udpScanner.dispose();
    _bleDiscovery.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _connectTo({
    required String hostIp,
    required int port,
    String roomCode = '',
  }) async {
    if (_joining) return;
    final s = AppStrings.of(context);
    setState(() {
      _joining = true;
      _errorMsg = null;
    });

    final res = await widget.session.joinRoom(
      hostIp: hostIp,
      port: port,
      playerName: widget.settings.playerName,
      roomCode: roomCode,
    );

    if (!mounted) return;
    setState(() => _joining = false);

    if (!res.ok) {
      setState(() => _errorMsg = s.errorFromCode(res.errorCode ?? 'cannot_connect'));
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => LobbyScreen(
          settings: widget.settings,
          session: widget.session,
        ),
      ),
    );
  }

  Future<void> _joinByCodeOrIp(AppStrings s) async {
    final raw = _codeController.text.trim();
    if (raw.isEmpty) return;

    // 1. Check if user pasted a full QR URI.
    final qr = RoomInvitePayload.tryParseQr(raw);
    if (qr != null) {
      await _connectTo(hostIp: qr.hostIp, port: qr.port, roomCode: qr.roomCode);
      return;
    }

    // 2. Check if user typed an IP or IP:Port directly.
    final direct = NetworkUtils.tryParseHostPort(raw, defaultPort: NetMsg.defaultWsPort);
    if (direct != null) {
      await _connectTo(hostIp: direct.$1, port: direct.$2);
      return;
    }

    // 3. Match short 4-digit room code against discovered UDP or BLE rooms.
    final allDiscovered = [..._udpRooms, ..._bleRooms];
    for (final room in allDiscovered) {
      if (room.roomCode.toLowerCase() == raw.toLowerCase()) {
        await _connectTo(
          hostIp: room.hostIp,
          port: room.port,
          roomCode: room.roomCode,
        );
        return;
      }
    }

    setState(() => _errorMsg = s.codeNotFound);
  }

  Future<void> _openQrScanner(AppStrings s) async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _QrScannerPage(hint: s.scanQrHint)),
    );
    if (scanned == null || !mounted) return;

    final invite = RoomInvitePayload.tryParseQr(scanned);
    if (invite == null) {
      setState(() => _errorMsg = s.invalidQr);
      return;
    }
    await _connectTo(
      hostIp: invite.hostIp,
      port: invite.port,
      roomCode: invite.roomCode,
    );
  }

  Future<void> _toggleBleScan(AppStrings s) async {
    if (_bleScanning) {
      await _bleDiscovery.stopScan();
      if (mounted) setState(() => _bleScanning = false);
      return;
    }

    setState(() {
      _bleScanning = true;
      _errorMsg = null;
    });

    final started = await _bleDiscovery.startScan();
    if (!mounted) return;
    if (!started) {
      setState(() {
        _bleScanning = false;
        _errorMsg = s.bleUnsupported;
      });
      return;
    }

    // Automatically turn off indicator after scan timeout.
    Future.delayed(const Duration(seconds: 8), () {
      if (mounted && _bleScanning) {
        setState(() => _bleScanning = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(s.joinRoomTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Error Banner
                  if (_errorMsg != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: DeltaTheme.danger.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: DeltaTheme.danger),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline, color: DeltaTheme.danger),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMsg!,
                              style: const TextStyle(
                                color: DeltaTheme.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Big QR Scan Button
                  ElevatedButton.icon(
                    onPressed: _joining ? null : () => _openQrScanner(s),
                    icon: const Icon(Icons.qr_code_scanner, size: 26),
                    label: Text(s.scanQrBtn),
                  ),

                  const SizedBox(height: 18),

                  // Room Code or Direct IP:Port input
                  Text(s.roomCodeOrIp, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeController,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(
                            hintText: s.roomCodeHint,
                            prefixIcon: const Icon(Icons.tag, color: DeltaTheme.sandAccent),
                          ),
                          onSubmitted: (_) => _joinByCodeOrIp(s),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _joining ? null : () => _joinByCodeOrIp(s),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(100, 52),
                          ),
                          child: _joining
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2.2),
                                )
                              : Text(s.joinBtn),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 22),

                  // Auto-discovered Wi-Fi / Hotspot rooms (UDP Broadcast)
                  Row(
                    children: [
                      const Icon(Icons.wifi, color: DeltaTheme.sandAccent, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        s.nearbyRoomsWifi,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_udpRooms.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          s.noNearbyRooms,
                          style: const TextStyle(
                            color: DeltaTheme.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final room in _udpRooms) _buildRoomTile(room, s),

                  const SizedBox(height: 20),

                  // Companion BLE Discovery Section
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.bluetooth, color: Colors.lightBlueAccent, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.bleSectionTitle,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () => _toggleBleScan(s),
                                child: Text(_bleScanning ? s.bleStopBtn : s.bleScanBtn),
                              ),
                            ],
                          ),
                          Text(
                            s.bleNote,
                            style: const TextStyle(
                              fontSize: 12,
                              color: DeltaTheme.textSecondary,
                              height: 1.35,
                            ),
                          ),
                          if (_bleRooms.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            for (final room in _bleRooms) _buildRoomTile(room, s),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRoomTile(DiscoveredRoom room, AppStrings s) {
    final isFull = room.playerCount >= room.maxPlayers;
    final isInLobby = room.phase == GamePhase.lobby;
    final canJoin = !isFull && isInLobby && !_joining;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: DeltaTheme.olivePrimary.withValues(alpha: 0.25),
          child: Icon(
            room.source == 'ble' ? Icons.bluetooth : Icons.wifi_tethering,
            color: DeltaTheme.sandAccent,
          ),
        ),
        title: Text(
          '${room.roomName}  (#${room.roomCode})',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${s.mapName(room.mapId)} • ${room.playerCount}/${room.maxPlayers} • ${room.hostIp}',
          style: const TextStyle(fontSize: 12, color: DeltaTheme.textSecondary),
        ),
        trailing: ElevatedButton(
          onPressed: canJoin
              ? () => _connectTo(
                    hostIp: room.hostIp,
                    port: room.port,
                    roomCode: room.roomCode,
                  )
              : null,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(78, 38),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Text(s.joinBtn, style: const TextStyle(fontSize: 13)),
        ),
      ),
    );
  }
}

class _QrScannerPage extends StatefulWidget {
  final String hint;

  const _QrScannerPage({required this.hint});

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.hint)),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.isNotEmpty) {
                  _handled = true;
                  Navigator.of(context).pop(raw);
                  return;
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: DeltaTheme.sandAccent, width: 3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
