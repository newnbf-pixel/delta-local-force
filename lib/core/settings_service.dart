import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stores lightweight local-only user preferences (name, language, last room).
class SettingsService extends ChangeNotifier {
  static const _keyPlayerName = 'dlf_player_name';
  static const _keyLanguage = 'dlf_language';
  static const _keyRoomName = 'dlf_room_name';
  static const _keyAimSens = 'dlf_aim_sens';

  String _playerName = '';
  String _languageCode = 'ar';
  String _lastRoomName = '';
  double _aimSensitivity = 1.0;

  String get playerName => _playerName;
  String get languageCode => _languageCode;
  bool get isArabic => _languageCode == 'ar';
  String get lastRoomName => _lastRoomName;
  double get aimSensitivity => _aimSensitivity;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _playerName = prefs.getString(_keyPlayerName) ?? '';
    _languageCode = prefs.getString(_keyLanguage) ?? 'ar';
    _lastRoomName = prefs.getString(_keyRoomName) ?? '';
    _aimSensitivity = (prefs.getDouble(_keyAimSens) ?? 1.0).clamp(0.4, 2.0);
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
    final clamped = value.clamp(0.4, 2.0);
    if ((clamped - _aimSensitivity).abs() < 0.01) return;
    _aimSensitivity = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyAimSens, clamped);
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
