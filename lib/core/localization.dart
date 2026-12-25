import 'package:flutter/widgets.dart';

/// Simple bilingual localization (Arabic RTL default, English LTR toggle).
class AppStrings {
  final bool isArabic;

  const AppStrings(this.isArabic);

  static AppStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    return AppStrings((locale?.languageCode ?? 'ar') == 'ar');
  }

  String t(String ar, String en) => isArabic ? ar : en;

  // App & Home
  String get appTitle => 'Delta Local Force';
  String get subtitle => t(
    'قتال تكتيكي محلي بدون إنترنت وبدون وقت نهاية (2-8 لاعبين)',
    'Offline Open-Ended Local Deathmatch (2–8 Players)',
  );
  String get playerName => t('اسم اللاعب', 'Player Name');
  String get playerNameHint => t('أدخل اسمك...', 'Enter your name...');
  String get enterNameError => t('يرجى إدخال اسمك أولاً', 'Please enter your name first');
  String get hostRoom => t('إنشاء غرفة (مضيف)', 'Create Room (Host)');
  String get joinRoom => t('انضمام لغرفة', 'Join Room');
  String get soloVsAiBtn => t('اللعب ضد الكمبيوتر (3D فردي)', 'Play vs Computer (Solo 3D)');
  String get soloSetupTitle => t('اللعب ضد الكمبيوتر (3D)', 'Solo vs Computer (3D)');
  String get botCountLabel => t('عدد خصوم الكمبيوتر (AI)', 'Computer Opponents (AI)');
  String get startSoloBtn => t('ابدأ القتال 3D الآن', 'Start 3D Battle Now');
  String get addBotBtn => t('إضافة لاعب كمبيوتر (AI)', 'Add AI Bot');
  String get scopeBtn => t('منظار 4x', '4x Scope');
  String get dragToLookHint => t('اسحب على اليمين للتصويب 3D', 'Drag right side to look 3D');
  String get shareAppBtn => t('إرسال نسخة التطبيق (بلوتوث / مشاركة)', 'Share App APK (Bluetooth / Quick Share)');
  String get shareAppFailed => t('تعذّر فتح قائمة مشاركة التطبيق', 'Unable to open APK share sheet');
  String get offlineBadge => t('Wi-Fi • Hotspot • بلوتوث مباشر • بدون إنترنت', 'Wi-Fi • Hotspot • Direct BT • Offline');
  String get languageLabel => isArabic ? 'EN' : 'عربي';

  // Host Setup
  String get hostSetupTitle => t('إعداد الغرفة', 'Room Setup');
  String get roomName => t('اسم الغرفة', 'Room Name');
  String get defaultRoomName => t('غرفة دلتا', 'Delta Room');
  String get selectMap => t('اختر الخريطة', 'Select Map');
  String get maxPlayers => t('الحد الأقصى للاعبين', 'Max Players');
  String get openMatchBadge => t(
    'اللعب مفتوح بدون وقت نهاية — الفائز آخر لاعب حي',
    'Open match with no time limit — Last player standing wins',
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
  String get connecting => t('جاري الاتصال بالمضيف...', 'Connecting to host...');
  String get nearbyRoomsWifi => t('غرف الشبكة المحلية (Wi-Fi / Hotspot)', 'Local Rooms (Wi-Fi / Hotspot)');
  String get noNearbyRooms => t(
    'جاري البحث التلقائي في الشبكة (UDP + فحص مباشر)...\nإذا كان المضيف يستخدم نقطة اتصال (Hotspot)، تأكد من اتصالك بها ثم اضغط "تحديث البحث" أو امسح QR.',
    'Auto-scanning local network (UDP + Direct Probe)...\nEnsure you joined the Host Wi-Fi or Hotspot, then tap Rescan or scan QR.',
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

  // Companion BLE (Cross-platform)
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
    'Friend doesn\'t have the app? Connect to the same Hotspot/Wi-Fi and scan this QR with any phone camera to download the APK offline!',
  );
  String get waitingForHost => t('بانتظار المضيف لبدء اللعبة...', 'Waiting for host to start...');
  String get hotspotHint => t(
    'يمكن للأصدقاء الاتصال عبر Wi-Fi / Hotspot أو عبر البلوتوث المباشر (أندرويد). إذا شغّلت نقطة الاتصال الآن اضغط "تحديث العنوان".',
    'Friends can join via Wi-Fi / Hotspot or Direct Bluetooth (Android). If you just enabled Hotspot, tap Refresh IP.',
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

  // Gameplay & Weapons
  String get weaponSniper => t('قناص', 'Sniper');
  String get weaponPistol => t('مسدس', 'Pistol');
  String get weaponKnife => t('سكين', 'Knife');
  String get hideBtn => t('اختباء', 'Hide');
  String get hiddenBadge => t('مختبئ', 'HIDDEN');
  String get crouchingBadge => t('منخفض', 'CROUCH');
  String get fireBtn => t('إطلاق', 'FIRE');
  String get aliveLabel => t('أحياء', 'Alive');
  String get killsLabel => t('إصابات', 'Kills');
  String get openModeLabel => t('مفتوح ∞', 'OPEN ∞');
  String get getReady => t('استعد للقتال!', 'GET READY!');
  String get fightGo => t('انطلق!', 'FIGHT!');
  String get eliminatedBanner => t('تم إقصاؤك — وضع المشاهدة', 'ELIMINATED — SPECTATING');
  String eliminatedEvent(String killer, String victim) =>
      t('$killer أقصى $victim', '$killer eliminated $victim');
  String disconnectedEvent(String name) =>
      t('انقطع اتصال $name', '$name disconnected');

  // Result
  String get roundOver => t('انتهت الجولة!', 'Round Over!');
  String get winnerLabel => t('الفائز', 'WINNER');
  String get drawLabel => t('تعادل!', 'DRAW!');
  String get reasonLastStanding => t('آخر لاعب على قيد الحياة', 'Last player standing');
  String get reasonAllDisconnected => t('انسحب جميع الخصوم', 'All opponents disconnected');
  String get rematchBtn => t('إعادة اللعب', 'Rematch');
  String get backToLobbyBtn => t('العودة للوبي', 'Back to Lobby');
  String get waitingHostRematch => t('بانتظار المضيف لإعادة اللعب...', 'Waiting for host for rematch...');
  String get statusAlive => t('حي', 'Alive');
  String get statusEliminated => t('مُقصى', 'Eliminated');
  String get statusOffline => t('غير متصل', 'Offline');

  // Maps
  String mapName(String mapId) {
    switch (mapId) {
      case 'desert_outpost':
        return t('المعسكر الصحراوي', 'Desert Outpost');
      case 'old_depot':
        return t('المستودع القديم', 'Old Depot');
      default:
        return mapId;
    }
  }

  String mapDesc(String mapId) {
    switch (mapId) {
      case 'desert_outpost':
        return t(
          'ساحة مفتوحة مع جدران حجرية، صناديق، وشجيرات اختباء متوازنة.',
          'Open tactical compound with stone walls, crates, and stealth bushes.',
        );
      case 'old_depot':
        return t(
          'ممرات ضيقة بين المستودعات مع زوايا قناصة ونقاط كمين سريعة.',
          'Tight depot lanes with sniper sightlines and ambush hiding spots.',
        );
      default:
        return '';
    }
  }
}
