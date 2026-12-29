import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Graphics preset levels controlling pixel ratio, shadows, texture detail & foliage density.
enum GraphicsQuality { low, medium, high, ultra }

/// Stores persistent local-only user preferences across graphics, realism ballistics, controls & audio.
class SettingsService extends ChangeNotifier {
  static const _keyPlayerName = 'dlf_player_name';
  static const _keyLanguage = 'dlf_language';
  static const _keyRoomName = 'dlf_room_name';
  static const _keyAimSens = 'dlf_aim_sens';
  static const _keyScopeSens = 'dlf_scope_sens';
  static const _keyGraphics = 'dlf_graphics_quality';
  static const _keyShadows = 'dlf_shadows';
  static const _keyFov = 'dlf_fov';
  static const _keyCameraBob = 'dlf_camera_bob';
  static const _keyTrueBallistics = 'dlf_true_ballistics';
  static const _keyShowTelemetry = 'dlf_show_telemetry';
  static const _keySoundEnabled = 'dlf_sound_enabled';

  String _playerName = '';
  String _languageCode = 'ar';
  String _lastRoomName = '';
  double _aimSensitivity = 0.85;
  double _scopeSensitivity = 0.65;
  GraphicsQuality _graphicsQuality = GraphicsQuality.high;
  bool _shadowsEnabled = true;
  double _fov = 68.0; // Natural sharp sniper FOV (60..85)
  bool _cameraBob = false; // Rock-steady stabilized camera by default (zero screen shake!)
  bool _trueBallistics = true; // True precision ballistics (NO fake magnetic auto-aim!)
  bool _showTelemetry = true; // Live FPS + Distance from HQ in meters
  bool _soundEnabled = true;

  String get playerName => _playerName;
  String get languageCode => _languageCode;
  bool get isArabic => _languageCode == 'ar';
  String get lastRoomName => _lastRoomName;
  double get aimSensitivity => _aimSensitivity;
  double get scopeSensitivity => _scopeSensitivity;
  GraphicsQuality get graphicsQuality => _graphicsQuality;
  bool get shadowsEnabled => _shadowsEnabled;
  double get fov => _fov;
  bool get cameraBob => _cameraBob;
  bool get trueBallistics => _trueBallistics;
  bool get showTelemetry => _showTelemetry;
  bool get soundEnabled => _soundEnabled;

  Map<String, dynamic> to3dConfigJson() => {
        'quality': _graphicsQuality.name,
        'shadows': _shadowsEnabled,
        'fov': _fov,
        'cameraBob': _cameraBob,
        'showTelemetry': _showTelemetry,
        'sound': _soundEnabled,
        'trueBallistics': _trueBallistics,
      };

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _playerName = prefs.getString(_keyPlayerName) ?? '';
    _languageCode = prefs.getString(_keyLanguage) ?? 'ar';
    _lastRoomName = prefs.getString(_keyRoomName) ?? '';
    _aimSensitivity = (prefs.getDouble(_keyAimSens) ?? 0.85).clamp(0.3, 2.0);
    _scopeSensitivity = (prefs.getDouble(_keyScopeSens) ?? 0.65).clamp(0.2, 1.5);
    final qIdx = (prefs.getInt(_keyGraphics) ?? GraphicsQuality.high.index)
        .clamp(0, GraphicsQuality.values.length - 1);
    _graphicsQuality = GraphicsQuality.values[qIdx];
    _shadowsEnabled = prefs.getBool(_keyShadows) ?? true;
    _fov = (prefs.getDouble(_keyFov) ?? 68.0).clamp(58.0, 86.0);
    _cameraBob = prefs.getBool(_keyCameraBob) ?? false;
    _trueBallistics = prefs.getBool(_keyTrueBallistics) ?? true;
    _showTelemetry = prefs.getBool(_keyShowTelemetry) ?? true;
    _soundEnabled = prefs.getBool(_keySoundEnabled) ?? true;
    notifyListeners();
  }

  Future<void> setPlayerName(String name) async {
    final cleaned = name.trim();
    if (cleaned == _playerName) return;
    _playerName = cleaned;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPlayerName, cleaned);
  }

  Future<void> setAimSensitivity(double value) async {
    final clamped = value.clamp(0.3, 2.0);
    if ((clamped - _aimSensitivity).abs() < 0.01) return;
    _aimSensitivity = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyAimSens, clamped);
  }

  Future<void> setScopeSensitivity(double value) async {
    final clamped = value.clamp(0.2, 1.5);
    if ((clamped - _scopeSensitivity).abs() < 0.01) return;
    _scopeSensitivity = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyScopeSens, clamped);
  }

  Future<void> setGraphicsQuality(GraphicsQuality quality) async {
    if (_graphicsQuality == quality) return;
    _graphicsQuality = quality;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyGraphics, quality.index);
  }

  Future<void> setShadowsEnabled(bool enabled) async {
    if (_shadowsEnabled == enabled) return;
    _shadowsEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShadows, enabled);
  }

  Future<void> setFov(double value) async {
    final clamped = value.clamp(58.0, 86.0);
    if ((clamped - _fov).abs() < 0.5) return;
    _fov = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyFov, clamped);
  }

  Future<void> setCameraBob(bool enabled) async {
    if (_cameraBob == enabled) return;
    _cameraBob = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCameraBob, enabled);
  }

  Future<void> setTrueBallistics(bool enabled) async {
    if (_trueBallistics == enabled) return;
    _trueBallistics = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyTrueBallistics, enabled);
  }

  Future<void> setShowTelemetry(bool enabled) async {
    if (_showTelemetry == enabled) return;
    _showTelemetry = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowTelemetry, enabled);
  }

  Future<void> setSoundEnabled(bool enabled) async {
    if (_soundEnabled == enabled) return;
    _soundEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySoundEnabled, enabled);
  }

  Future<void> resetDefaults() async {
    _aimSensitivity = 0.85;
    _scopeSensitivity = 0.65;
    _graphicsQuality = GraphicsQuality.high;
    _shadowsEnabled = true;
    _fov = 68.0;
    _cameraBob = false;
    _trueBallistics = true;
    _showTelemetry = true;
    _soundEnabled = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyAimSens, _aimSensitivity);
    await prefs.setDouble(_keyScopeSens, _scopeSensitivity);
    await prefs.setInt(_keyGraphics, _graphicsQuality.index);
    await prefs.setBool(_keyShadows, _shadowsEnabled);
    await prefs.setDouble(_keyFov, _fov);
    await prefs.setBool(_keyCameraBob, _cameraBob);
    await prefs.setBool(_keyTrueBallistics, _trueBallistics);
    await prefs.setBool(_keyShowTelemetry, _showTelemetry);
    await prefs.setBool(_keySoundEnabled, _soundEnabled);
  }

  Future<void> toggleLanguage() async {
    _languageCode = _languageCode == 'ar' ? 'en' : 'ar';
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLanguage, _languageCode);
  }

  Future<void> setLastRoomName(String roomName) async {
    final cleaned = roomName.trim();
    if (cleaned == _lastRoomName) return;
    _lastRoomName = cleaned;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyRoomName, cleaned);
  }
}
