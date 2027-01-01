import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../models/game_models.dart';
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
  late final TextEditingController _nameController;
  String _selectedMapId = GameMap.desertOutpost.id;
  int _botCount = 4;
  MatchMode _mode = MatchMode.endless;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.settings.playerName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _startSolo(AppStrings s) async {
    final cleanedName = _nameController.text.trim();
    final effectiveName = cleanedName.isEmpty
        ? (widget.settings.playerName.isEmpty ? 'نواف' : widget.settings.playerName)
        : cleanedName;
    await widget.settings.setPlayerName(effectiveName);

    setState(() => _starting = true);
    await widget.session.startSoloVsComputer(
      playerName: effectiveName,
      mapId: _selectedMapId,
      botCount: _botCount,
      mode: _mode,
      isArabic: widget.settings.isArabic,
      outfitId: widget.settings.outfitId,
      headwearId: widget.settings.headwearId,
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
                  Text(s.playerName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameController,
                    maxLength: 18,
                    decoration: InputDecoration(
                      hintText: s.playerNameHint,
                      prefixIcon: const Icon(Icons.edit, color: DeltaTheme.sandAccent),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),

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
                                switch (map.id) {
                                  'desert_outpost' => Icons.landscape,
                                  'snow_fortress' => Icons.ac_unit,
                                  'urban_forest' => Icons.location_city,
                                  _ => Icons.warehouse,
                                },
                                color: map.id == 'snow_fortress' ? const Color(0xFF1A3A5C) : Colors.white,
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
                                      fontSize: 15.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    s.mapDesc(map.id),
                                    style: const TextStyle(
                                      fontSize: 12,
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

                  const SizedBox(height: 10),

                  // Match Mode selector (Endless Open Play default!)
                  Text(s.matchModeLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(child: Text(s.modeEndlessTitle)),
                          selected: _mode == MatchMode.endless,
                          selectedColor: DeltaTheme.sandAccent,
                          labelStyle: TextStyle(
                            color: _mode == MatchMode.endless ? Colors.black : DeltaTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                          onSelected: (_) => setState(() => _mode = MatchMode.endless),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: Center(child: Text(s.modeLastStandingTitle)),
                          selected: _mode == MatchMode.lastStanding,
                          selectedColor: DeltaTheme.sandAccent,
                          labelStyle: TextStyle(
                            color: _mode == MatchMode.lastStanding ? Colors.black : DeltaTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                          onSelected: (_) => setState(() => _mode = MatchMode.lastStanding),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _mode == MatchMode.endless ? s.modeEndlessDesc : s.modeLastStandingDesc,
                    style: const TextStyle(fontSize: 12, color: DeltaTheme.textSecondary),
                  ),

                  const SizedBox(height: 14),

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

                  const SizedBox(height: 18),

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
