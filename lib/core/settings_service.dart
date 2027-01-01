import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Graphics preset levels controlling pixel ratio, shadows, texture detail & foliage density.
enum GraphicsQuality { low, medium, high, ultra }

/// Camera perspective modes: First-Person (FPP) or Over-The-Shoulder Third-Person (TPP).
enum CameraViewMode { fpp, tpp }

/// Fire control modes: dedicated Fire button, tapping/holding anywhere on screen, or both.
enum FireControlMode { button, screenTap, both }

class OutfitPreset {
  final String id;
  final String nameAr;
  final String nameEn;
  final int primaryHex;
  final int accentHex;

  const OutfitPreset({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.primaryHex,
    required this.accentHex,
  });
}

class HeadwearPreset {
  final String id;
  final String nameAr;
  final String nameEn;
  final int badgeHex;

  const HeadwearPreset({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.badgeHex,
  });
}

const List<OutfitPreset> kOutfitPresets = [
  OutfitPreset(
    id: 'desert_multicam',
    nameAr: 'تمويه صحراوي',
    nameEn: 'Desert MultiCam',
    primaryHex: 0xFFA5916B,
    accentHex: 0xFF5A523B,
  ),
  OutfitPreset(
    id: 'black_ops',
    nameAr: 'أسود قوات خاصة',
    nameEn: 'Black Spec-Ops',
    primaryHex: 0xFF23272B,
    accentHex: 0xFF454B52,
  ),
  OutfitPreset(
    id: 'olive_ranger',
    nameAr: 'زيتي عسكري',
    nameEn: 'Olive Ranger',
    primaryHex: 0xFF4A5B3C,
    accentHex: 0xFF2B3524,
  ),
  OutfitPreset(
    id: 'sand_tan',
    nameAr: 'رملي تكتيكي',
    nameEn: 'Coyote Sand',
    primaryHex: 0xFFC2A374,
    accentHex: 0xFF7D6543,
  ),
  OutfitPreset(
    id: 'urban_grey',
    nameAr: 'رمادي حضري',
    nameEn: 'Urban Wolf Grey',
    primaryHex: 0xFF5E6870,
    accentHex: 0xFF33393F,
  ),
  OutfitPreset(
    id: 'navy_maritime',
    nameAr: 'كحلي بحري',
    nameEn: 'Tactical Navy',
    primaryHex: 0xFF25374D,
    accentHex: 0xFF15202E,
  ),
];

const List<HeadwearPreset> kHeadwearPresets = [
  HeadwearPreset(
    id: 'red_shemagh',
    nameAr: 'شماغ أحمر (عصبة)',
    nameEn: 'Red Shemagh Wrap',
    badgeHex: 0xFFC62828,
  ),
  HeadwearPreset(
    id: 'white_shemagh',
    nameAr: 'شماغ أبيض / غترة',
    nameEn: 'White Shemagh',
    badgeHex: 0xFFECEFF1,
  ),
  HeadwearPreset(
    id: 'tactical_cap',
    nameAr: 'كاب تكتيكي',
    nameEn: 'Tactical Cap',
    badgeHex: 0xFF5D5343,
  ),
  HeadwearPreset(
    id: 'fast_helmet',
    nameAr: 'خوذة قتالية + NVG',
    nameEn: 'FAST Helmet + NVG',
    badgeHex: 0xFF3E4A36,
  ),
  HeadwearPreset(
    id: 'boonie_hat',
    nameAr: 'قبعة قناص صحراوية',
    nameEn: 'Sniper Boonie Hat',
    badgeHex: 0xFF8C7A58,
  ),
  HeadwearPreset(
    id: 'red_headband',
    nameAr: 'عصبة رأس حمراء',
    nameEn: 'Red Combat Band',
    badgeHex: 0xFFD32F2F,
  ),
];

/// Stores persistent local-only user preferences across graphics, camera perspective, character customization, ballistics & audio.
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
  static const _keyCameraMode = 'dlf_camera_mode';
  static const _keyTppDistance = 'dlf_tpp_distance';
  static const _keyOutfit = 'dlf_outfit_id';
  static const _keyHeadwear = 'dlf_headwear_id';
  static const _keyFireControlMode = 'dlf_fire_control_mode';

  String _playerName = '';
  String _languageCode = 'ar';
  String _lastRoomName = '';
  double _aimSensitivity = 0.85;
  double _scopeSensitivity = 0.65;
  GraphicsQuality _graphicsQuality = GraphicsQuality.high;
  bool _shadowsEnabled = true;
  double _fov = 68.0;
  bool _cameraBob = false;
  bool _trueBallistics = true;
  bool _showTelemetry = true;
  bool _soundEnabled = true;
  CameraViewMode _cameraMode = CameraViewMode.tpp; // Supports instant toggle between TPP (behind player) & FPP!
  double _tppDistance = 88.0; // Adjustable 55 (close shoulder) .. 135 (wide behind player)
  String _outfitId = 'desert_multicam';
  String _headwearId = 'red_shemagh';
  FireControlMode _fireControlMode = FireControlMode.button;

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
  CameraViewMode get cameraMode => _cameraMode;
  bool get isThirdPerson => _cameraMode == CameraViewMode.tpp;
  double get tppDistance => _tppDistance;
  String get outfitId => _outfitId;
  String get headwearId => _headwearId;
  FireControlMode get fireControlMode => _fireControlMode;

  Map<String, dynamic> to3dConfigJson() => {
        'quality': _graphicsQuality.name,
        'shadows': _shadowsEnabled,
        'fov': _fov,
        'cameraBob': _cameraBob,
        'showTelemetry': _showTelemetry,
        'sound': _soundEnabled,
        'trueBallistics': _trueBallistics,
        'cameraMode': _cameraMode.name,
        'tppDistance': _tppDistance,
        'localOutfit': _outfitId,
        'localHeadwear': _headwearId,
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
    final camStr = prefs.getString(_keyCameraMode);
    _cameraMode = camStr == 'fpp' ? CameraViewMode.fpp : CameraViewMode.tpp;
    _tppDistance = (prefs.getDouble(_keyTppDistance) ?? 88.0).clamp(55.0, 135.0);
    final savedOutfit = prefs.getString(_keyOutfit);
    if (savedOutfit != null && kOutfitPresets.any((o) => o.id == savedOutfit)) {
      _outfitId = savedOutfit;
    }
    final savedHeadwear = prefs.getString(_keyHeadwear);
    if (savedHeadwear != null && kHeadwearPresets.any((h) => h.id == savedHeadwear)) {
      _headwearId = savedHeadwear;
    }
    final savedFireMode = prefs.getString(_keyFireControlMode);
    if (savedFireMode == FireControlMode.screenTap.name) {
      _fireControlMode = FireControlMode.screenTap;
    } else if (savedFireMode == FireControlMode.both.name) {
      _fireControlMode = FireControlMode.both;
    } else {
      _fireControlMode = FireControlMode.button;
    }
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

  Future<void> setCameraMode(CameraViewMode mode) async {
    if (_cameraMode == mode) return;
    _cameraMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCameraMode, mode.name);
  }

  Future<void> toggleCameraMode() async {
    await setCameraMode(
      _cameraMode == CameraViewMode.tpp ? CameraViewMode.fpp : CameraViewMode.tpp,
    );
  }

  Future<void> setTppDistance(double distance) async {
    final clamped = distance.clamp(55.0, 135.0);
    if ((clamped - _tppDistance).abs() < 1.0) return;
    _tppDistance = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyTppDistance, clamped);
  }

  Future<void> setOutfitId(String id) async {
    if (_outfitId == id || !kOutfitPresets.any((o) => o.id == id)) return;
    _outfitId = id;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyOutfit, id);
  }

  Future<void> setHeadwearId(String id) async {
    if (_headwearId == id || !kHeadwearPresets.any((h) => h.id == id)) return;
    _headwearId = id;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyHeadwear, id);
  }

  Future<void> setFireControlMode(FireControlMode mode) async {
    if (_fireControlMode == mode) return;
    _fireControlMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyFireControlMode, mode.name);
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
    _cameraMode = CameraViewMode.tpp;
    _tppDistance = 88.0;
    _outfitId = 'desert_multicam';
    _headwearId = 'red_shemagh';
    _fireControlMode = FireControlMode.button;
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
    await prefs.setString(_keyCameraMode, _cameraMode.name);
    await prefs.setDouble(_keyTppDistance, _tppDistance);
    await prefs.setString(_keyOutfit, _outfitId);
    await prefs.setString(_keyHeadwear, _headwearId);
    await prefs.setString(_keyFireControlMode, _fireControlMode.name);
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
