import 'package:flutter/widgets.dart';

/// Bilingual localization (Arabic RTL default, English LTR toggle).
class AppStrings {
  final bool isArabic;

  const AppStrings(this.isArabic);

  static AppStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    return AppStrings((locale?.languageCode ?? 'ar') == 'ar');
  }

  String t(String ar, String en) => isArabic ? ar : en;

  // App & Home
  String get appTitle => 'Delta NAWAF';
  String get subtitle => t(
    'لعبة 3D تكتيكية مفتوحة • بدون إنترنت • بدون قيود وقت',
    'Open-World 3D Tactical FPS • Offline • Unlimited Play',
  );
  String get playerName => t('اسم اللاعب', 'Player Name');
  String get playerNameHint => t('أدخل اسمك...', 'Enter your name...');
  String get enterNameError => t('يرجى إدخال اسمك أولاً', 'Please enter your name first');
  String get hostRoom => t('إنشاء غرفة (مضيف)', 'Create Room (Host)');
  String get joinRoom => t('انضمام لغرفة', 'Join Room');
  String get soloVsAiBtn => t('اللعب ضد الكمبيوتر (3D فردي)', 'Play vs Computer (Solo 3D)');
  String get soloSetupTitle => t('اللعب ضد الكمبيوتر (3D)', 'Solo vs Computer (3D)');
  String get botCountLabel => t('عدد خصوم الكمبيوتر (AI)', 'Computer Opponents (AI)');
  String get startSoloBtn => t('ابدأ المعركة 3D الآن', 'Start 3D Battle Now');
  String get addBotBtn => t('إضافة لاعب كمبيوتر (AI)', 'Add AI Bot');
  String get shareAppBtn => t('إرسال نسخة التطبيق (بلوتوث / مشاركة)', 'Share App APK (Bluetooth / Quick Share)');
  String get shareAppFailed => t('تعذّر فتح قائمة مشاركة التطبيق', 'Unable to open APK share sheet');
  String get offlineBadge => t('3D واقعي • 6 أسلحة • خنادق ومنصات • بدون وقت نهاية', '3D Open World • 6 Weapons • Unlimited Play');
  String get languageLabel => isArabic ? 'EN' : 'عربي';

  // Match Modes
  String get matchModeLabel => t('نمط اللعب (بدون وقت نهاية)', 'Match Mode (No Time Limit)');
  String get modeEndlessTitle => t('لعب مفتوح مستمر ∞', 'Endless Open Play ∞');
  String get modeEndlessDesc => t(
    'العب أطول فترة ممكنة مع عودة تلقائية وجوائز وتجميع نقاط، وأنهِ الجولة متى شئت.',
    'Play as long as you want with auto-respawn, rewards & scoring, and end anytime.',
  );
  String get modeLastStandingTitle => t('البقاء للأخير', 'Last Man Standing');
  String get modeLastStandingDesc => t(
    'حياة واحدة لكل لاعب — آخر لاعب حي يفوز بدون وقت نهاية.',
    'Single life per round — last player standing wins with no time limit.',
  );

  // Host Setup
  String get hostSetupTitle => t('إعداد الغرفة', 'Room Setup');
  String get roomName => t('اسم الغرفة', 'Room Name');
  String get defaultRoomName => t('غرفة دلتا', 'Delta Room');
  String get selectMap => t('اختر بيئة اللعب 3D', 'Select 3D Environment');
  String get maxPlayers => t('الحد الأقصى للاعبين', 'Max Players');
  String get openMatchBadge => t(
    'لعبتك مفتوحة بالكامل بدون وقت نهاية — تحكم كامل بالإيقاف والإنهاء متى شئت',
    'Completely open with no time limit — pause or finish whenever you want',
  );
  String get createRoomBtn => t('إنشاء الغرفة', 'Create Room');
  String get creatingRoom => t('جاري تشغيل الغرفة...', 'Starting room...');

  // Join Room
  String get joinRoomTitle => t('الانضمام لغرفة', 'Join Room');
  String get scanQrBtn => t('مسح رمز QR بالكاميرا', 'Scan Room QR with Camera');
  String get scanQrHint => t('وجّه الكاميرا نحو رمز QR في جهاز المضيف', 'Point camera at Host QR code');
  String get roomCodeOrIp => t('رمز الغرفة أو عنوان IP', 'Room Code or Host IP');
  String get roomCodeHint => t('مثال: 4821 أو 192.168.43.1', 'e.g. 4821 or 192.168.43.1');
  String get joinBtn => t('انضمام', 'Join');
  String get rescanBtn => t('تحديث البحث', 'Rescan');
  String get nearbyRoomsWifi => t('غرف الشبكة المحلية (Wi-Fi / Hotspot)', 'Local Rooms (Wi-Fi / Hotspot)');
  String get noNearbyRooms => t(
    'جاري البحث التلقائي في الشبكة (UDP + فحص مباشر)...\nتأكد من اتصالك بنفس شبكة المضيف أو نقطة الاتصال ثم اضغط "تحديث البحث".',
    'Auto-scanning local network (UDP + Direct Probe)...\nEnsure you joined the Host Wi-Fi or Hotspot, then tap Rescan.',
  );

  // Direct Bluetooth Classic RFCOMM (Android)
  String get btDirectTitle => t('بلوتوث مباشر للعب (أندرويد — بدون Wi-Fi)', 'Direct Bluetooth Play (Android — No Wi-Fi)');
  String get btDirectDesc => t(
    'اتصل مباشرة بجهاز المضيف عبر البلوتوث والعب بدون الحاجة لشبكة Wi-Fi أو Hotspot (بين أجهزة أندرويد).',
    'Connect directly to an Android Host over Bluetooth without Wi-Fi or Hotspot.',
  );
  String get btScanDevicesBtn => t('بحث عن أجهزة بلوتوث', 'Scan Bluetooth');
  String get btPairedLabel => t('مقترن', 'Paired');
  String get btConnectBtn => t('اتصال', 'Connect');
  String get btNoDevices => t(
    'اضغط "بحث عن أجهزة بلوتوث" وتأكد أن المضيف فعّل البلوتوث في شاشة اللوبي.',
    'Tap Scan Bluetooth and ensure the Host enabled Bluetooth in the Lobby.',
  );
  String get btTurnOnHint => t('يرجى تشغيل البلوتوث ومنح الأذونات أولاً', 'Please turn on Bluetooth and grant permissions');

  // Companion BLE
  String get bleSectionTitle => t('اكتشاف BLE مساند (Android / iOS)', 'Companion BLE Discovery (Android / iOS)');
  String get bleScanBtn => t('بحث BLE', 'Scan BLE');
  String get bleStopBtn => t('إيقاف', 'Stop');
  String get bleNote => t(
    'للعب بين Android و iOS استخدم Wi-Fi أو نقطة اتصال (Hotspot) مع QR أو البحث التلقائي أعلاه.',
    'For cross-platform Android ↔ iOS play, use Wi-Fi or Mobile Hotspot with QR or Auto-Scan above.',
  );
  String get bleUnsupported => t('البلوتوث غير متاح أو مطفأ على هذا الجهاز', 'Bluetooth is unavailable or turned off');
  String get invalidQr => t('رمز QR غير صالح للعبة Delta Local Force', 'Invalid Delta Local Force QR code');
  String get codeNotFound => t(
    'لم يتم العثور على غرفة بهذا الرمز. اضغط "تحديث البحث" أو امسح QR أو أدخل IP المضيف مباشرة.',
    'Room code not found yet. Tap Rescan, scan QR, or enter Host IP directly.',
  );

  // Lobby
  String get lobbyTitle => t('لوبي الغرفة', 'Room Lobby');
  String get roomCodeLabel => t('رمز الغرفة', 'Room Code');
  String get wifiReady => t('الشبكة المحلية جاهزة', 'Local Network Ready');
  String get btServerReady => t('البلوتوث المباشر جاهز', 'Bluetooth Direct ON');
  String get btEnableBtn => t('تفعيل البلوتوث المباشر', 'Enable Direct BT');
  String get btMakeVisibleBtn => t('إظهار الجهاز بالبلوتوث', 'Make Visible');
  String get refreshIpBtn => t('تحديث العنوان', 'Refresh IP');
  String get playersList => t('اللاعبون', 'Players');
  String get hostTag => t('مضيف', 'HOST');
  String get readyTag => t('جاهز', 'READY');
  String get notReadyTag => t('ينتظر', 'WAITING');
  String get disconnectedTag => t('غير متصل', 'OFFLINE');
  String get markReady => t('أنا جاهز', 'Ready Up');
  String get cancelReady => t('إلغاء الاستعداد', 'Not Ready');
  String get startGame => t('بدء اللعبة', 'Start Match');
  String get needTwoPlayers => t('يلزم لاعبان على الأقل للبدء', 'At least 2 players required');
  String get notAllReadyTitle => t('بعض اللاعبين غير جاهزين', 'Not Everyone Is Ready');
  String get notAllReadyBody => t(
    'بعض اللاعبين لم يضغطوا "جاهز" بعد. هل تريد بدء الجولة الآن على أي حال؟',
    'Some players have not marked Ready yet. Start the round anyway?',
  );
  String get confirmStart => t('نعم، ابدأ الآن', 'Yes, Start Now');
  String get cancel => t('إلغاء', 'Cancel');
  String get leaveRoom => t('مغادرة الغرفة', 'Leave Room');
  String get closeRoom => t('إغلاق الغرفة', 'Close Room');
  String get qrModeJoin => t('QR الانضمام', 'Join QR');
  String get qrModeApp => t('QR تحميل التطبيق', 'Download App QR');
  String get qrAppHint => t(
    'لصديقك الذي لا يملك التطبيق: يتصل بنفس الشبكة/Hotspot ويمسح هذا الـ QR بكاميرا جواله لتحميل اللعبة بدون إنترنت!',
    'Friend doesn\'t have the app? Connect to the same Hotspot/Wi-Fi and scan this QR to download the APK offline!',
  );
  String get waitingForHost => t('بانتظار المضيف لبدء اللعبة...', 'Waiting for host to start...');
  String get hotspotHint => t(
    'يمكن للأصدقاء الاتصال عبر Wi-Fi / Hotspot أو عبر البلوتوث المباشر (أندرويد).',
    'Friends can join via Wi-Fi / Hotspot or Direct Bluetooth (Android).',
  );

  // Errors
  String errorFromCode(String code) {
    switch (code) {
      case 'cannot_connect':
        return t(
          'لا يمكن الاتصال بالمضيف — تأكد من نفس الشبكة/Hotspot أو جرّب الاتصال المباشر بالبلوتوث',
          'Cannot connect to host — check same Wi-Fi/Hotspot or try Direct Bluetooth',
        );
      case 'room_full':
        return t('الغرفة ممتلئة', 'Room is full');
      case 'round_started':
      case 'round_ended':
        return t('الجولة بدأت بالفعل', 'Round has already started');
      case 'host_disconnected':
        return t('انقطع الاتصال بالمضيف', 'Lost connection to host');
      case 'invalid_room_code':
        return t('رمز الغرفة غير صحيح', 'Invalid room code');
      default:
        return t('لا يمكن الاتصال بالمضيف', 'Cannot connect to host');
    }
  }

  // Weapons (6 weapons)
  String get weaponAssault => t('هجومية M4', 'M4 Rifle');
  String get weaponSniper => t('قناص M24', 'M24 Sniper');
  String get weaponSmg => t('رشاش MP5', 'MP5 SMG');
  String get weaponShotgun => t('شوزن M870', 'M870 Shot');
  String get weaponPistol => t('مسدس M9', 'M9 Pistol');
  String get weaponKnife => t('سكين', 'Knife');

  // Stances & Gameplay
  String get stanceStand => t('وقوف', 'Stand');
  String get stanceCrouch => t('انحناء', 'Crouch');
  String get stanceProne => t('انبطاح', 'Prone');
  String get hiddenBadge => t('مختبئ', 'HIDDEN');
  String get scopeBtn => t('منظار', 'Scope');
  String get aimSightBtn => t('تصويب 2x', '2x Sight');
  String get fireBtn => t('إطلاق', 'FIRE');
  String get aliveLabel => t('أحياء', 'Alive');
  String get killsLabel => t('إصابات', 'Kills');
  String get scoreLabel => t('نقاط', 'Score');
  String get openModeLabel => t('مفتوح ∞', 'OPEN ∞');
  String get getReady => t('استعد للمعركة!', 'GET READY!');
  String get fightGo => t('انطلق!', 'FIGHT!');
  String get eliminatedBanner => t('تم إقصاؤك — وضع المشاهدة', 'ELIMINATED — SPECTATING');
  String respawningBanner(int sec) => t('عودة تلقائية للمعركة خلال $sec ث...', 'Respawning in ${sec}s...');
  String eliminatedEvent(String killer, String victim) =>
      t('$killer أقصى $victim (+150)', '$killer eliminated $victim (+150)');
  String disconnectedEvent(String name) => t('انقطع اتصال $name', '$name disconnected');
  String pickupEvent(String actor, String? kind) {
    final label = switch (kind) {
      'gold' => t('صندوق نقاط +100', 'Gold Crate +100'),
      'medkit' => t('إسعاف +45 HP', 'Medkit +45 HP'),
      'armor' => t('درع +50', 'Armor +50'),
      'boost' => t('تعزيز قتالي +50', 'Combat Boost +50'),
      _ => t('جائزة', 'Reward'),
    };
    return '$actor: $label';
  }

  // Tactical Map, Battle Plan & Pause Controls
  String get mapAndPlanTitle => t('خريطة المعركة وخطة اللعب', 'Tactical Map & Battle Plan');
  String get tapToSetWaypoint => t(
    'اضغط على أي مكان في الخريطة لوضع هدف 3D في السماء',
    'Tap anywhere on the map to set a 3D Sky Waypoint Beacon',
  );
  String get clearWaypoint => t('مسح الهدف', 'Clear Waypoint');
  String get battlePlanLabel => t('خطة اللعب النشطة', 'Active Battle Plan');
  List<String> get battlePlans => isArabic
      ? ['هجوم مباشر', 'قناصة من النوافذ العليا', 'خروج خارج السور للقنص', 'جمع الجوائز والنقاط']
      : ['Direct Assault', '2nd-Floor Window Sniping', 'Beyond-Wall Flanking', 'Collect Rewards'];

  String get pausedTitle => t('تم إيقاف اللعبة مؤقتًا', 'Game Paused');
  String get resumeBtn => t('متابعة اللعب', 'Resume Play');
  String get openMapBtn => t('الخريطة وخطة اللعب', 'Tactical Map & Plan');
  String get finishAndScoreBtn => t('إنهاء الجولة وعرض النتيجة', 'End Match & Scoreboard');
  String get saveNameBtn => t('حفظ', 'Save');
  String get nameSavedMsg => t('تم حفظ اسم اللاعب بنجاح', 'Player name saved');
  String get editPlayerNameBtn => t('تعديل اسم اللاعب', 'Edit Player Name');
  String get aimSensitivityLabel => t('حساسية التصويب العادي', 'Aim Sensitivity');
  String get scopeSensitivityLabel => t('حساسية منظار القناصة', 'Sniper Scope Sensitivity');
  String get settingsTitle => t('الإعدادات الشاملة والرسومات', 'Settings & Graphics');
  String get settingsGraphicsSection => t('الرسومات والثبات البصري', 'Graphics & Visual Stability');
  String get settingsAimSection => t('التصويب والواقعية القتالية', 'Ballistics & Aim Precision');
  String get settingsAudioHudSection => t('الصوت ومعلومات الميدان', 'Audio & Field Telemetry');
  String get graphicsQualityLabel => t('جودة الرسومات', 'Graphics Quality');
  String get qualityLow => t('منخفضة', 'Low');
  String get qualityMedium => t('متوسطة', 'Medium');
  String get qualityHigh => t('عالية', 'High');
  String get qualityUltra => t('فائقة', 'Ultra');
  String get shadowsLabel => t('ظلال ديناميكية واقعية', 'Dynamic Sun Shadows');
  String get fovLabel => t('مجال الرؤية (التركيز)', 'Field of View (Focus)');
  String get cameraBobLabel => t('اهتزاز المشي (أغلقه لأقصى ثبات)', 'Walk Camera Bob (Off = Cinema Steady)');
  String get trueBallisticsLabel => t('تصويب واقعي احترافي (بدون مساعدة تلقائية)', 'True Realism Ballistics (Zero Auto-Aim)');
  String get trueBallisticsDesc => t(
    'الطلقة تصيب نقطة تقاطع المنظار بدقة تشريحية حقيقية (رأس / صدر / أطراف) مع سقوط واقعي في المسافات البعيدة.',
    'Zero magnetic snap: hits exact crosshair point with anatomical head/chest/limb zones and realistic long-range bullet drop.',
  );
  String get telemetryLabel => t('عرض الإطارات والمسافة عن المركز (FPS / m)', 'Show FPS & Distance from HQ');
  String get soundEnabledLabel => t('أصوات الأسلحة واللاسلكي العسكري', 'Weapon Audio & Military Radio');
  String get resetSettingsBtn => t('استعادة الإعدادات الواقعية الافتراضية', 'Reset Realistic Defaults');
  String get holdBreathBtn => t('تثبيت النفس', 'Steady');
  String get settingsCameraSection => t('وضع الرؤية والكاميرا', 'Camera View & Perspective');
  String get cameraModeLabel => t('منظور اللعب', 'Camera Perspective');
  String get cameraTppLabel => t('خلف اللاعب (TPP)', 'Behind Player (TPP)');
  String get cameraFppLabel => t('منظور أول (FPP)', 'First-Person (FPP)');
  String get tppDistanceLabel => t('بُعد الكاميرا خلف اللاعب', 'Third-Person Camera Distance');
  String get settingsAppearanceSection => t('تخصيص المقاتل واللباس', 'Operator Appearance & Gear');
  String get outfitColorLabel => t('لون ولباس المقاتل', 'Uniform & Camo Color');
  String get headwearLabel => t('غطاء الرأس (شماغ / كاب / خوذة)', 'Headwear (Shemagh / Cap / Helmet)');
  String get customizeBtn => t('تخصيص المقاتل (شماغ / كاب / لباس)', 'Customize Soldier (Shemagh / Cap / Outfit)');
  String get camToggleShortTpp => t('خلفي', 'TPP');
  String get camToggleShortFpp => t('أول', 'FPP');
  String get fireControlModeLabel => t('طريقة إطلاق النار', 'Firing Control Method');
  String get fireModeButtonLabel => t('زر الإطلاق', 'Fire Button');
  String get fireModeScreenLabel => t('الضغط على الشاشة', 'Tap Screen');
  String get fireModeBothLabel => t('كلاهما', 'Both');
  String get fireModeDesc => t(
    'اختر بين إطلاق النار عبر زر الإطلاق المخصص، أو بالضغط/اللمس المطوّل مباشرة على الشاشة، أو تفعيل الاثنين معاً.',
    'Choose between dedicated Fire button, tapping/holding anywhere on the open screen, or both together.',
  );

  // Result
  String get roundOver => t('انتهت الجولة!', 'Match Summary');
  String get winnerLabel => t('الأعلى نقاطًا / الفائز', 'TOP SCORER / WINNER');
  String get drawLabel => t('تعادل!', 'DRAW!');
  String get reasonLastStanding => t('آخر لاعب على قيد الحياة', 'Last player standing');
  String get reasonManualFinish => t('انتهت الجولة بإرادتك — ترتيب النقاط النهائي', 'Match finished by player — final score ranking');
  String get reasonAllDisconnected => t('انسحب جميع الخصوم', 'All opponents disconnected');
  String get rematchBtn => t('جولة جديدة', 'Play Again');
  String get backToLobbyBtn => t('العودة للوبي', 'Back to Lobby');
  String get waitingHostRematch => t('بانتظار المضيف لجولة جديدة...', 'Waiting for host for rematch...');
  String get statusAlive => t('حي', 'Alive');
  String get statusEliminated => t('مُقصى', 'Eliminated');
  String get statusOffline => t('غير متصل', 'Offline');

  // Maps
  String mapName(String mapId) {
    switch (mapId) {
      case 'desert_outpost':
        return t('ميدان نواف فراج العنزي (الصحراء المفتوحة)', 'Nawaf Farraj Al-Enazi Desert World');
      case 'snow_fortress':
        return t('القلعة الثلجية الجبلية (بيئة ثلجية)', 'Alpine Snow Fortress (Winter)');
      case 'urban_forest':
        return t('المدينة الحضرية والغابة (حرب شوارع وغابات)', 'Urban Tactical District & Forest');
      case 'old_depot':
        return t('الميناء الصناعي المفتوح', 'Industrial Port Open World');
      default:
        return mapId;
    }
  }

  String mapDesc(String mapId) {
    switch (mapId) {
      case 'desert_outpost':
        return t(
          'عالم صحراوي مفتوح هائل (20,000×20,000) بمبنى قيادة من 3 طوابق «ميدان نواف فراج العنزي»، أبراج قنص بسلالم صعود، و6 مراصد صحراوية بعيدة.',
          'Massive 20,000x20,000 open desert with 3-story HQ & sniper towers, climbable stairs, and 6 remote desert outposts.',
        );
      case 'snow_fortress':
        return t(
          'قاعدة جبلية ثلجية متجمدة بتساقط ثلوج، مبنى قيادة محصّن بـ 3 طوابق وغرف داخلية، ملاجئ حراسة، خنادق وحواجز خرسانية وأشجار صنوبر مكسوة بالثلج.',
          'Frozen alpine base with snowfall, 3-story command bunker with interior rooms, guard bunkers, concrete barriers, trenches & snow-capped pines.',
        );
      case 'urban_forest':
        return t(
          'حي حضري تكتيكي محاط بغابة كثيفة، شوارع إسفلتية، مبانٍ وغرف ومحلات قابلة للدخول، شرفات قنص علوية، سواتر شوارع، وأشجار بلوط وشجيرات للتخفي.',
          'Tactical woodland town with asphalt streets, enterable houses & storefront rooms, upper sniper balconies, roadblocks, hedges & dense oak forest.',
        );
      case 'old_depot':
        return t(
          'ميناء مفتوح هائل (20,000×20,000) بمبنى قيادة من 3 طوابق، سلالم صعود، حاويات شحن، وغابات صنوبر ساحلية.',
          'Massive 20,000x20,000 open harbor with 3-story command hangar, climbable stairs, cargo containers & coastal pine hills.',
        );
      default:
        return '';
    }
  }
}
