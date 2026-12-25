import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/settings_service.dart';
import 'core/theme.dart';
import 'network/session_controller.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsService();
  await settings.load();
  runApp(DeltaLocalForceApp(settings: settings));
}

class DeltaLocalForceApp extends StatefulWidget {
  final SettingsService settings;

  const DeltaLocalForceApp({super.key, required this.settings});

  @override
  State<DeltaLocalForceApp> createState() => _DeltaLocalForceAppState();
}

class _DeltaLocalForceAppState extends State<DeltaLocalForceApp> {
  final SessionController _session = SessionController();

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_onSettingsChanged);
  }

  void _onSettingsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = Locale(widget.settings.languageCode);

    return MaterialApp(
      title: 'Delta Local Force',
      debugShowCheckedModeBanner: false,
      theme: DeltaTheme.buildTheme(),
      locale: locale,
      supportedLocales: const [
        Locale('ar'),
        Locale('en'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: HomeScreen(
        settings: widget.settings,
        session: _session,
      ),
    );
  }
}
