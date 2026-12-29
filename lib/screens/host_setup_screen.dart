import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../models/map_data.dart';
import '../network/native_bridge.dart';
import '../network/session_controller.dart';
import 'lobby_screen.dart';

class HostSetupScreen extends StatefulWidget {
  final SettingsService settings;
  final SessionController session;

  const HostSetupScreen({
    super.key,
    required this.settings,
    required this.session,
  });

  @override
  State<HostSetupScreen> createState() => _HostSetupScreenState();
}

class _HostSetupScreenState extends State<HostSetupScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _roomNameController;
  String _selectedMapId = GameMap.desertOutpost.id;
  int _maxPlayers = 6;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.settings.playerName);
    _roomNameController = TextEditingController(
      text: widget.settings.lastRoomName.isNotEmpty
          ? widget.settings.lastRoomName
          : (widget.settings.isArabic ? 'غرفة دلتا' : 'Delta Room'),
    );
    // Proactively request Bluetooth runtime permissions on Android so BT server starts right away.
    NativeBridge.requestBluetoothPermissions();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _roomNameController.dispose();
    super.dispose();
  }

  Future<void> _createRoom(AppStrings s) async {
    final playerName = _nameController.text.trim();
    if (playerName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.enterNameError)),
      );
      return;
    }

    final roomName = _roomNameController.text.trim().isEmpty
        ? s.defaultRoomName
        : _roomNameController.text.trim();

    setState(() => _creating = true);
    await widget.settings.setPlayerName(playerName);
    await widget.settings.setLastRoomName(roomName);

    try {
      await widget.session.createRoom(
        playerName: playerName,
        roomName: roomName,
        mapId: _selectedMapId,
        maxPlayers: _maxPlayers,
        outfitId: widget.settings.outfitId,
        headwearId: widget.settings.headwearId,
      );

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => LobbyScreen(
            settings: widget.settings,
            session: widget.session,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _creating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.errorFromCode('cannot_connect'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(s.hostSetupTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(s.playerName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameController,
                    maxLength: 16,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.person, color: DeltaTheme.sandAccent),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 14),

                  Text(s.roomName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _roomNameController,
                    maxLength: 24,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.meeting_room, color: DeltaTheme.sandAccent),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 18),

                  Text(s.selectMap, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  for (final map in GameMap.allMaps) ...[
                    _MapChoiceCard(
                      map: map,
                      title: s.mapName(map.id),
                      description: s.mapDesc(map.id),
                      selected: _selectedMapId == map.id,
                      onTap: () => setState(() => _selectedMapId = map.id),
                    ),
                    const SizedBox(height: 10),
                  ],

                  const SizedBox(height: 8),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(s.maxPlayers, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        '$_maxPlayers',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: DeltaTheme.sandAccent,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _maxPlayers.toDouble(),
                    min: 2,
                    max: 8,
                    divisions: 6,
                    activeColor: DeltaTheme.sandAccent,
                    label: '$_maxPlayers',
                    onChanged: (v) => setState(() => _maxPlayers = v.round()),
                  ),

                  const SizedBox(height: 8),

                  // Open-ended match notice (no time limit!)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DeltaTheme.olivePrimary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: DeltaTheme.olivePrimary.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.all_inclusive, color: DeltaTheme.sandAccent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            s.openMatchBadge,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  ElevatedButton.icon(
                    onPressed: _creating ? null : () => _createRoom(s),
                    icon: _creating
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          )
                        : const Icon(Icons.radar),
                    label: Text(_creating ? s.creatingRoom : s.createRoomBtn),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapChoiceCard extends StatelessWidget {
  final GameMap map;
  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  const _MapChoiceCard({
    required this.map,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? DeltaTheme.surfaceElevated : DeltaTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? DeltaTheme.sandAccent : DeltaTheme.border,
            width: selected ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CustomPaint(
                size: const Size(84, 56),
                painter: _MiniMapPreviewPainter(map),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: const TextStyle(
                      fontSize: 12,
                      color: DeltaTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle, color: DeltaTheme.sandAccent),
          ],
        ),
      ),
    );
  }
}

class _MiniMapPreviewPainter extends CustomPainter {
  final GameMap map;

  _MiniMapPreviewPainter(this.map);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Color(map.groundColorHex),
    );
    final sx = size.width / map.width;
    final sy = size.height / map.height;

    for (final obs in map.obstacles) {
      final color = switch (obs.type) {
        ObstacleType.house => const Color(0xFFD6B985),
        ObstacleType.wall => const Color(0xFF9AA39C),
        ObstacleType.crate => const Color(0xFFA07246),
        ObstacleType.rock => const Color(0xFF7D7B74),
        ObstacleType.bush => const Color(0xFF3E8C38),
        ObstacleType.trench => const Color(0xFF6D4C41),
        ObstacleType.platform => const Color(0xFF4FC3F7),
        ObstacleType.ramp => const Color(0xFF29B6F6),
        ObstacleType.signboard => const Color(0xFFFFD54F),
        ObstacleType.tree => const Color(0xFF2E7D32),
        ObstacleType.roof => const Color(0x55B0A084),
      };
      canvas.drawRect(
        Rect.fromLTWH(obs.x * sx, obs.y * sy, obs.width * sx, obs.height * sy),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniMapPreviewPainter oldDelegate) =>
      oldDelegate.map.id != map.id;
}
