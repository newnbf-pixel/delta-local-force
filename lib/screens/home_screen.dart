import 'package:flutter/material.dart';

import '../core/localization.dart';
import '../core/settings_service.dart';
import '../core/theme.dart';
import '../network/native_bridge.dart';
import '../network/session_controller.dart';
import 'host_setup_screen.dart';
import 'join_room_screen.dart';
import 'settings_screen.dart';
import 'solo_setup_screen.dart';

class HomeScreen extends StatefulWidget {
  final SettingsService settings;
  final SessionController session;

  const HomeScreen({
    super.key,
    required this.settings,
    required this.session,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _nameController;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.settings.playerName);
    widget.settings.addListener(_onSettingsChanged);
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    if (_nameController.text != widget.settings.playerName) {
      _nameController.text = widget.settings.playerName;
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    _nameController.dispose();
    super.dispose();
  }

  bool _validateAndSaveName(AppStrings s, {bool showSavedToast = false}) {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = s.enterNameError);
      return false;
    }
    setState(() => _nameError = null);
    widget.settings.setPlayerName(name);
    if (showSavedToast && mounted) {
      FocusScope.of(context).unfocus();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${s.nameSavedMsg}: $name'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    return true;
  }

  void _openHost(AppStrings s) {
    if (!_validateAndSaveName(s)) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HostSetupScreen(
          settings: widget.settings,
          session: widget.session,
        ),
      ),
    );
  }

  void _openJoin(AppStrings s) {
    if (!_validateAndSaveName(s)) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => JoinRoomScreen(
          settings: widget.settings,
          session: widget.session,
        ),
      ),
    );
  }

  void _openSolo(AppStrings s) {
    if (!_validateAndSaveName(s)) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SoloSetupScreen(
          settings: widget.settings,
          session: widget.session,
        ),
      ),
    );
  }

  Future<void> _shareApk(AppStrings s) async {
    final ok = await NativeBridge.shareAppApk();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.shareAppFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.appTitle, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: s.settingsTitle,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(settings: widget.settings),
                ),
              );
            },
            icon: const Icon(Icons.tune, color: DeltaTheme.sandAccent),
          ),
          TextButton.icon(
            onPressed: widget.settings.toggleLanguage,
            icon: const Icon(Icons.language, size: 18, color: DeltaTheme.sandAccent),
            label: Text(
              s.languageLabel,
              style: const TextStyle(
                color: DeltaTheme.sandAccent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 18),
                    decoration: BoxDecoration(
                      color: DeltaTheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: DeltaTheme.border, width: 1.5),
                    ),
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'assets/app_icon.png',
                            width: 96,
                            height: 96,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'DELTA NAWAF',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.6,
                            color: DeltaTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: DeltaTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: DeltaTheme.olivePrimary.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: DeltaTheme.olivePrimary.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.wifi_tethering,
                                size: 16,
                                color: DeltaTheme.sandAccent,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  s.offlineBadge,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: DeltaTheme.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        s.playerName,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: DeltaTheme.textPrimary,
                        ),
                      ),
                      Text(
                        s.editPlayerNameBtn,
                        style: const TextStyle(
                          fontSize: 12,
                          color: DeltaTheme.sandAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _nameController,
                          maxLength: 18,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _validateAndSaveName(s, showSavedToast: true),
                          onChanged: (v) {
                            if (_nameError != null && v.trim().isNotEmpty) {
                              setState(() => _nameError = null);
                            }
                          },
                          decoration: InputDecoration(
                            hintText: s.playerNameHint,
                            prefixIcon: const Icon(Icons.edit, color: DeltaTheme.sandAccent),
                            errorText: _nameError,
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 54,
                        child: ElevatedButton.icon(
                          onPressed: () => _validateAndSaveName(s, showSavedToast: true),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(86, 54),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            backgroundColor: DeltaTheme.surfaceElevated,
                            foregroundColor: DeltaTheme.sandAccent,
                            side: const BorderSide(color: DeltaTheme.sandAccent, width: 1.2),
                          ),
                          icon: const Icon(Icons.check, size: 18),
                          label: Text(s.saveNameBtn, style: const TextStyle(fontSize: 13)),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  ElevatedButton.icon(
                    onPressed: () => _openSolo(s),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DeltaTheme.olivePrimary,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.smart_toy, size: 24),
                    label: Text(s.soloVsAiBtn),
                  ),

                  const SizedBox(height: 12),

                  ElevatedButton.icon(
                    onPressed: () => _openHost(s),
                    icon: const Icon(Icons.add_circle_outline, size: 24),
                    label: Text(s.hostRoom),
                  ),

                  const SizedBox(height: 12),

                  OutlinedButton.icon(
                    onPressed: () => _openJoin(s),
                    icon: const Icon(Icons.qr_code_scanner, size: 24, color: DeltaTheme.sandAccent),
                    label: Text(s.joinRoom),
                  ),

                  const SizedBox(height: 12),

                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SettingsScreen(settings: widget.settings),
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: DeltaTheme.olivePrimary, width: 1.4),
                    ),
                    icon: const Icon(Icons.checkroom, size: 22, color: DeltaTheme.sandAccent),
                    label: Text(s.customizeBtn),
                  ),

                  if (NativeBridge.isAndroid) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => _shareApk(s),
                      icon: const Icon(Icons.share, color: Colors.lightBlueAccent, size: 20),
                      label: Text(
                        s.shareAppBtn,
                        style: const TextStyle(
                          color: Colors.lightBlueAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
