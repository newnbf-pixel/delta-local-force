import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../models/map_data.dart';
import '../network/session_controller.dart';
import 'game_screen.dart';

/// Quick Solo vs Computer (AI) setup screen — play 3D immediately without adding any players!
class SoloSetupScreen extends StatefulWidget {
  final SettingsService settings;
  final SessionController session;

  const SoloSetupScreen({
    super.key,
    required this.settings,
    required this.session,
  });

  @override
  State<SoloSetupScreen> createState() => _SoloSetupScreenState();
}

class _SoloSetupScreenState extends State<SoloSetupScreen> {
  String _selectedMapId = GameMap.desertOutpost.id;
  int _botCount = 3;
  bool _starting = false;

  Future<void> _startSolo(AppStrings s) async {
    setState(() => _starting = true);
    await widget.session.startSoloVsComputer(
      playerName: widget.settings.playerName,
      mapId: _selectedMapId,
      botCount: _botCount,
      isArabic: widget.settings.isArabic,
    );
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => GameScreen(
          settings: widget.settings,
          session: widget.session,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(s.soloSetupTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(s.selectMap, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  for (final map in GameMap.allMaps) ...[
                    InkWell(
                      onTap: () => setState(() => _selectedMapId = map.id),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _selectedMapId == map.id
                              ? DeltaTheme.surfaceElevated
                              : DeltaTheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _selectedMapId == map.id
                                ? DeltaTheme.sandAccent
                                : DeltaTheme.border,
                            width: _selectedMapId == map.id ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                color: Color(map.groundColorHex),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Icon(
                                map.id == 'desert_outpost'
                                    ? Icons.landscape
                                    : Icons.warehouse,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.mapName(map.id),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    s.mapDesc(map.id),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: DeltaTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_selectedMapId == map.id)
                              const Icon(Icons.check_circle, color: DeltaTheme.sandAccent),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  const SizedBox(height: 12),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(s.botCountLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        '$_botCount',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: DeltaTheme.sandAccent,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _botCount.toDouble(),
                    min: 1,
                    max: 7,
                    divisions: 6,
                    activeColor: DeltaTheme.sandAccent,
                    label: '$_botCount',
                    onChanged: (v) => setState(() => _botCount = v.round()),
                  ),

                  const SizedBox(height: 10),

                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DeltaTheme.olivePrimary.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: DeltaTheme.olivePrimary.withValues(alpha: 0.6)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.all_inclusive, color: DeltaTheme.sandAccent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            s.openMatchBadge,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  ElevatedButton.icon(
                    onPressed: _starting ? null : () => _startSolo(s),
                    icon: _starting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          )
                        : const Icon(Icons.sports_esports, size: 26),
                    label: Text(s.startSoloBtn),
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
