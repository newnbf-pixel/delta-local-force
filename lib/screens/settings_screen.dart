import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';

class SettingsScreen extends StatefulWidget {
  final SettingsService settings;

  const SettingsScreen({super.key, required this.settings});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Widget _sectionCard(String title, IconData icon, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DeltaTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DeltaTheme.border, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: DeltaTheme.sandAccent, size: 20),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: DeltaTheme.sandAccent,
                ),
              ),
            ],
          ),
          const Divider(height: 22, color: DeltaTheme.border),
          ...children,
        ],
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              valueText,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
                color: DeltaTheme.sandAccent,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: DeltaTheme.sandAccent,
          onChanged: onChanged,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final cfg = widget.settings;
    final isAr = cfg.isArabic;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.settingsTitle, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Character Appearance & Gear (Uniform Color + Red Shemagh / Cap / Helmet!)
                  _sectionCard(
                    s.settingsAppearanceSection,
                    Icons.person_pin_circle,
                    [
                      Text(
                        s.outfitColorLabel,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final outfit in kOutfitPresets)
                            ChoiceChip(
                              selected: cfg.outfitId == outfit.id,
                              selectedColor: DeltaTheme.olivePrimary,
                              backgroundColor: DeltaTheme.surfaceElevated,
                              side: BorderSide(
                                color: cfg.outfitId == outfit.id
                                    ? DeltaTheme.sandAccent
                                    : DeltaTheme.border,
                                width: cfg.outfitId == outfit.id ? 1.8 : 1.0,
                              ),
                              avatar: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  color: Color(outfit.primaryHex),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Color(outfit.accentHex), width: 2.5),
                                ),
                              ),
                              label: Text(
                                isAr ? outfit.nameAr : outfit.nameEn,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                              onSelected: (_) => cfg.setOutfitId(outfit.id),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        s.headwearLabel,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final hw in kHeadwearPresets)
                            ChoiceChip(
                              selected: cfg.headwearId == hw.id,
                              selectedColor: DeltaTheme.olivePrimary,
                              backgroundColor: DeltaTheme.surfaceElevated,
                              side: BorderSide(
                                color: cfg.headwearId == hw.id
                                    ? DeltaTheme.sandAccent
                                    : DeltaTheme.border,
                                width: cfg.headwearId == hw.id ? 1.8 : 1.0,
                              ),
                              avatar: CircleAvatar(
                                radius: 9,
                                backgroundColor: Color(hw.badgeHex),
                                child: hw.id == 'red_shemagh'
                                    ? const Icon(Icons.grid_4x4, size: 11, color: Colors.white)
                                    : null,
                              ),
                              label: Text(
                                isAr ? hw.nameAr : hw.nameEn,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                              onSelected: (_) => cfg.setHeadwearId(hw.id),
                            ),
                        ],
                      ),
                    ],
                  ),

                  // 2. Camera View Mode (TPP Behind Player vs FPP + Adjustable Distance!)
                  _sectionCard(
                    s.settingsCameraSection,
                    Icons.videocam,
                    [
                      Text(
                        s.cameraModeLabel,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<CameraViewMode>(
                        segments: [
                          ButtonSegment(
                            value: CameraViewMode.tpp,
                            icon: const Icon(Icons.accessibility_new, size: 17),
                            label: Text(s.cameraTppLabel, style: const TextStyle(fontSize: 12.5)),
                          ),
                          ButtonSegment(
                            value: CameraViewMode.fpp,
                            icon: const Icon(Icons.visibility, size: 17),
                            label: Text(s.cameraFppLabel, style: const TextStyle(fontSize: 12.5)),
                          ),
                        ],
                        selected: {cfg.cameraMode},
                        onSelectionChanged: (set) => cfg.setCameraMode(set.first),
                      ),
                      if (cfg.isThirdPerson) ...[
                        const SizedBox(height: 14),
                        _sliderRow(
                          label: s.tppDistanceLabel,
                          valueText: '${cfg.tppDistance.round()}',
                          value: cfg.tppDistance,
                          min: 55,
                          max: 135,
                          divisions: 16,
                          onChanged: cfg.setTppDistance,
                        ),
                      ],
                    ],
                  ),

                  // 3. Graphics & Visual Stability
                  _sectionCard(
                    s.settingsGraphicsSection,
                    Icons.high_quality,
                    [
                      Text(
                        s.graphicsQualityLabel,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<GraphicsQuality>(
                        segments: [
                          ButtonSegment(value: GraphicsQuality.low, label: Text(s.qualityLow, style: const TextStyle(fontSize: 12))),
                          ButtonSegment(value: GraphicsQuality.medium, label: Text(s.qualityMedium, style: const TextStyle(fontSize: 12))),
                          ButtonSegment(value: GraphicsQuality.high, label: Text(s.qualityHigh, style: const TextStyle(fontSize: 12))),
                          ButtonSegment(value: GraphicsQuality.ultra, label: Text(s.qualityUltra, style: const TextStyle(fontSize: 12))),
                        ],
                        selected: {cfg.graphicsQuality},
                        onSelectionChanged: (set) => cfg.setGraphicsQuality(set.first),
                      ),
                      const SizedBox(height: 14),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.shadowsLabel, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        value: cfg.shadowsEnabled,
                        activeThumbColor: DeltaTheme.sandAccent,
                        onChanged: cfg.setShadowsEnabled,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.cameraBobLabel, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        value: cfg.cameraBob,
                        activeThumbColor: DeltaTheme.sandAccent,
                        onChanged: cfg.setCameraBob,
                      ),
                      const SizedBox(height: 6),
                      _sliderRow(
                        label: s.fovLabel,
                        valueText: '${cfg.fov.round()}°',
                        value: cfg.fov,
                        min: 58,
                        max: 86,
                        divisions: 14,
                        onChanged: cfg.setFov,
                      ),
                    ],
                  ),

                  // 4. Ballistics & Aim Precision
                  _sectionCard(
                    s.settingsAimSection,
                    Icons.gps_fixed,
                    [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.trueBallisticsLabel, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            s.trueBallisticsDesc,
                            style: const TextStyle(fontSize: 11.5, color: DeltaTheme.textSecondary),
                          ),
                        ),
                        value: cfg.trueBallistics,
                        activeThumbColor: DeltaTheme.sandAccent,
                        onChanged: cfg.setTrueBallistics,
                      ),
                      const SizedBox(height: 10),
                      _sliderRow(
                        label: s.aimSensitivityLabel,
                        valueText: '${cfg.aimSensitivity.toStringAsFixed(2)}x',
                        value: cfg.aimSensitivity,
                        min: 0.3,
                        max: 2.0,
                        divisions: 34,
                        onChanged: cfg.setAimSensitivity,
                      ),
                      _sliderRow(
                        label: s.scopeSensitivityLabel,
                        valueText: '${cfg.scopeSensitivity.toStringAsFixed(2)}x',
                        value: cfg.scopeSensitivity,
                        min: 0.2,
                        max: 1.5,
                        divisions: 26,
                        onChanged: cfg.setScopeSensitivity,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        s.fireControlModeLabel,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.fireModeDesc,
                        style: const TextStyle(fontSize: 11.5, color: DeltaTheme.textSecondary),
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<FireControlMode>(
                        segments: [
                          ButtonSegment(
                            value: FireControlMode.button,
                            icon: const Icon(Icons.radio_button_checked, size: 15),
                            label: Text(s.fireModeButtonLabel, style: const TextStyle(fontSize: 11.5)),
                          ),
                          ButtonSegment(
                            value: FireControlMode.screenTap,
                            icon: const Icon(Icons.touch_app, size: 15),
                            label: Text(s.fireModeScreenLabel, style: const TextStyle(fontSize: 11.5)),
                          ),
                          ButtonSegment(
                            value: FireControlMode.both,
                            icon: const Icon(Icons.all_inclusive, size: 15),
                            label: Text(s.fireModeBothLabel, style: const TextStyle(fontSize: 11.5)),
                          ),
                        ],
                        selected: {cfg.fireControlMode},
                        onSelectionChanged: (set) => cfg.setFireControlMode(set.first),
                      ),
                    ],
                  ),

                  // 5. Audio & Field Telemetry
                  _sectionCard(
                    s.settingsAudioHudSection,
                    Icons.tune,
                    [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.soundEnabledLabel, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        value: cfg.soundEnabled,
                        activeThumbColor: DeltaTheme.sandAccent,
                        onChanged: cfg.setSoundEnabled,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.telemetryLabel, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        value: cfg.showTelemetry,
                        activeThumbColor: DeltaTheme.sandAccent,
                        onChanged: cfg.setShowTelemetry,
                      ),
                    ],
                  ),
                  OutlinedButton.icon(
                    onPressed: cfg.resetDefaults,
                    icon: const Icon(Icons.restore, color: DeltaTheme.sandAccent),
                    label: Text(s.resetSettingsBtn),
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
