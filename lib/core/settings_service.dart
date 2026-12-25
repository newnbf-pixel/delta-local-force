import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stores lightweight local-only user preferences (name, language, last room).
class SettingsService extends ChangeNotifier {
  static const _keyPlayerName = 'dlf_player_name';
  static const _keyLanguage = 'dlf_language';
  static const _keyRoomName = 'dlf_room_name';

  String _playerName = '';
  String _languageCode = 'ar';
  String _lastRoomName = '';

  String get playerName => _playerName;
  String get languageCode => _languageCode;
  bool get isArabic => _languageCode == 'ar';
  String get lastRoomName => _lastRoomName;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _playerName = prefs.getString(_keyPlayerName) ?? '';
    _languageCode = prefs.getString(_keyLanguage) ?? 'ar';
    _lastRoomName = prefs.getString(_keyRoomName) ?? '';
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
