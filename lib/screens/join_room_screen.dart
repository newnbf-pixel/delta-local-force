import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../models/game_models.dart';
import '../network/ble_discovery.dart';
import '../network/native_bridge.dart';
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
  StreamSubscription<Map<String, dynamic>>? _btDiscoverySub;

  List<DiscoveredRoom> _lanRooms = [];
  List<DiscoveredRoom> _bleRooms = [];
  final Map<String, BtDeviceInfo> _btDevices = {};

  bool _bleScanning = false;
  bool _btDiscovering = false;
  bool _rescanningLan = false;
  bool _joining = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _udpSub = _udpScanner.roomsStream.listen((rooms) {
      if (mounted) setState(() => _lanRooms = rooms);
    });
    _bleSub = _bleDiscovery.roomsStream.listen((rooms) {
      if (mounted) setState(() => _bleRooms = rooms);
    });
    _udpScanner.start();

    if (NativeBridge.isAndroid) {
      _loadPairedBluetooth();
      _btDiscoverySub = NativeBridge.btEvents.listen((event) {
        if (event['event'] == 'device_found' && mounted) {
          final addr = event['address'] as String? ?? '';
          if (addr.isEmpty) return;
          setState(() {
            _btDevices[addr] = BtDeviceInfo(
              name: event['name'] as String? ?? addr,
              address: addr,
              bonded: event['bonded'] as bool? ?? false,
            );
          });
        }
      });
    }
  }

  Future<void> _loadPairedBluetooth() async {
    final paired = await NativeBridge.btGetPairedDevices();
    if (!mounted) return;
    setState(() {
      for (final d in paired) {
        _btDevices[d.address] = d;
      }
    });
  }

  @override
  void dispose() {
    _udpSub?.cancel();
    _bleSub?.cancel();
    _btDiscoverySub?.cancel();
    if (NativeBridge.isAndroid) {
      NativeBridge.btStopDiscovery();
    }
    _udpScanner.dispose();
    _bleDiscovery.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _connectToWifi({
    required List<String> hostIps,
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
      hostIps: hostIps,
      port: port,
      playerName: widget.settings.playerName,
      roomCode: roomCode,
      outfitId: widget.settings.outfitId,
      headwearId: widget.settings.headwearId,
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

  Future<void> _connectToBluetooth(BtDeviceInfo device) async {
    if (_joining) return;
    final s = AppStrings.of(context);
    setState(() {
      _joining = true;
      _errorMsg = null;
    });
    await NativeBridge.btStopDiscovery();

    final res = await widget.session.joinBluetoothRoom(
      address: device.address,
      playerName: widget.settings.playerName,
      outfitId: widget.settings.outfitId,
      headwearId: widget.settings.headwearId,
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

  Future<void> _startDirectBluetoothScan(AppStrings s) async {
    final granted = await NativeBridge.requestBluetoothPermissions();
    final enabled = await NativeBridge.btIsEnabled();
    if (!granted || !enabled) {
      if (mounted) setState(() => _errorMsg = s.btTurnOnHint);
      return;
    }
    await _loadPairedBluetooth();
    setState(() {
      _btDiscovering = true;
      _errorMsg = null;
    });
    await NativeBridge.btStartDiscovery();
    Future.delayed(const Duration(seconds: 12), () {
      if (mounted && _btDiscovering) {
        NativeBridge.btStopDiscovery();
        setState(() => _btDiscovering = false);
      }
    });
  }

  Future<void> _rescanLan() async {
    setState(() {
      _rescanningLan = true;
      _errorMsg = null;
    });
    await _udpScanner.rescanNow();
    if (mounted) setState(() => _rescanningLan = false);
  }

  Future<void> _joinByCodeOrIp(AppStrings s) async {
    final raw = _codeController.text.trim();
    if (raw.isEmpty) return;

    // 1. Full QR URI
    final qr = RoomInvitePayload.tryParseQr(raw);
    if (qr != null) {
      await _connectToWifi(
        hostIps: qr.candidateIps,
        port: qr.port,
        roomCode: qr.roomCode,
      );
      return;
    }

    // 2. Direct IP or IP:Port
    final direct = NetworkUtils.tryParseHostPort(raw, defaultPort: NetMsg.defaultWsPort);
    if (direct != null) {
      await _connectToWifi(hostIps: [direct.$1], port: direct.$2);
      return;
    }

    // 3. Match short 4-digit room code in already-discovered LAN/BLE rooms
    final allDiscovered = [..._lanRooms, ..._bleRooms];
    for (final room in allDiscovered) {
      if (room.roomCode.toLowerCase() == raw.toLowerCase()) {
        await _connectToWifi(
          hostIps: room.candidateIps,
          port: room.port,
          roomCode: room.roomCode,
        );
        return;
      }
    }

    // 4. Smart fallback: try connecting to Hotspot gateways with this room code!
    final gateways = await NetworkUtils.getGatewayCandidates();
    if (gateways.isNotEmpty) {
      await _connectToWifi(
        hostIps: gateways,
        port: NetMsg.defaultWsPort,
        roomCode: raw,
      );
      return;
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
    await _connectToWifi(
      hostIps: invite.candidateIps,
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
    Future.delayed(const Duration(seconds: 8), () {
      if (mounted && _bleScanning) setState(() => _bleScanning = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final btList = _btDevices.values.toList()
      ..sort((a, b) => (b.bonded ? 1 : 0).compareTo(a.bonded ? 1 : 0));

    return Scaffold(
      appBar: AppBar(title: Text(s.joinRoomTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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

                  // 1. Scan QR
                  ElevatedButton.icon(
                    onPressed: _joining ? null : () => _openQrScanner(s),
                    icon: const Icon(Icons.qr_code_scanner, size: 26),
                    label: Text(s.scanQrBtn),
                  ),

                  const SizedBox(height: 16),

                  // 2. Room Code or Direct IP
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
                            minimumSize: const Size(94, 52),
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

                  const SizedBox(height: 20),

                  // 3. Auto-discovered LAN / Hotspot Rooms (UDP + Direct HTTP /info Scanner)
                  Row(
                    children: [
                      const Icon(Icons.wifi, color: DeltaTheme.sandAccent, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.nearbyRoomsWifi,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _rescanningLan ? null : _rescanLan,
                        icon: _rescanningLan
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh, size: 18),
                        label: Text(s.rescanBtn),
                      ),
                    ],
                  ),
                  if (_lanRooms.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          s.noNearbyRooms,
                          style: const TextStyle(
                            color: DeltaTheme.textSecondary,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final room in _lanRooms) _buildRoomTile(room, s),

                  // 4. Direct Android Bluetooth Classic RFCOMM Multiplayer (NO Wi-Fi NEEDED!)
                  if (NativeBridge.isAndroid) ...[
                    const SizedBox(height: 18),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.bluetooth_connected,
                                  color: Colors.lightBlueAccent,
                                  size: 22,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    s.btDirectTitle,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.btDirectDesc,
                              style: const TextStyle(
                                fontSize: 12,
                                color: DeltaTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: _joining ? null : () => _startDirectBluetoothScan(s),
                              icon: _btDiscovering
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.bluetooth_searching, color: Colors.lightBlueAccent),
                              label: Text(s.btScanDevicesBtn),
                            ),
                            const SizedBox(height: 10),
                            if (btList.isEmpty)
                              Text(
                                s.btNoDevices,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: DeltaTheme.textSecondary,
                                ),
                              )
                            else
                              for (final dev in btList)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: CircleAvatar(
                                    backgroundColor: Colors.lightBlueAccent.withValues(alpha: 0.2),
                                    child: const Icon(Icons.phone_android, color: Colors.lightBlueAccent),
                                  ),
                                  title: Text(
                                    dev.name,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  subtitle: Text(
                                    '${dev.address}${dev.bonded ? " • ${s.btPairedLabel}" : ""}',
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(fontSize: 11, color: DeltaTheme.textSecondary),
                                  ),
                                  trailing: ElevatedButton(
                                    onPressed: _joining ? null : () => _connectToBluetooth(dev),
                                    style: ElevatedButton.styleFrom(
                                      minimumSize: const Size(76, 36),
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                    ),
                                    child: Text(s.btConnectBtn, style: const TextStyle(fontSize: 12.5)),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // 5. Companion BLE Discovery (Cross-Platform note)
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.bluetooth, color: DeltaTheme.textSecondary, size: 19),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.bleSectionTitle,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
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
                            ),
                          ),
                          if (_bleRooms.isNotEmpty) ...[
                            const SizedBox(height: 8),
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
              ? () => _connectToWifi(
                    hostIps: room.candidateIps,
                    port: room.port,
                    roomCode: room.roomCode,
                  )
              : null,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(74, 38),
            padding: const EdgeInsets.symmetric(horizontal: 10),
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
