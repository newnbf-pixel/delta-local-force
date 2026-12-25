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
    'قتال تكتيكي محلي بدون إنترنت (2-8 لاعبين)',
    'Offline Local Tactical Deathmatch (2–8 Players)',
  );
  String get playerName => t('اسم اللاعب', 'Player Name');
  String get playerNameHint => t('أدخل اسمك...', 'Enter your name...');
  String get enterNameError => t('يرجى إدخال اسمك أولاً', 'Please enter your name first');
  String get hostRoom => t('إنشاء غرفة (مضيف)', 'Create Room (Host)');
  String get joinRoom => t('انضمام لغرفة', 'Join Room');
  String get offlineBadge => t('شبكة محلية فقط • بدون إنترنت', 'Local Network Only • No Internet');
  String get languageLabel => isArabic ? 'EN' : 'عربي';

  // Host Setup
  String get hostSetupTitle => t('إعداد الغرفة', 'Room Setup');
  String get roomName => t('اسم الغرفة', 'Room Name');
  String get defaultRoomName => t('غرفة دلتا', 'Delta Room');
  String get selectMap => t('اختر الخريطة', 'Select Map');
  String get maxPlayers => t('الحد الأقصى للاعبين', 'Max Players');
  String get roundDuration => t('مدة الجولة', 'Round Duration');
  String minutesLabel(int m) => t('$m دقائق', '$m min');
  String get createRoomBtn => t('إنشاء الغرفة', 'Create Room');
  String get creatingRoom => t('جاري تشغيل الغرفة...', 'Starting room...');

  // Join Room
  String get joinRoomTitle => t('الانضمام لغرفة', 'Join Room');
  String get scanQrBtn => t('مسح رمز QR بالكاميرا', 'Scan Room QR with Camera');
  String get scanQrHint => t('وجّه الكاميرا نحو رمز QR في جهاز المضيف', 'Point camera at Host QR code');
  String get roomCodeOrIp => t('رمز الغرفة أو عنوان IP', 'Room Code or Host IP');
  String get roomCodeHint => t('مثال: 4821 أو 192.168.43.1:45454', 'e.g. 4821 or 192.168.43.1:45454');
  String get joinBtn => t('انضمام الآن', 'Join Now');
  String get connecting => t('جاري الاتصال بالمضيف...', 'Connecting to host...');
  String get nearbyRoomsWifi => t('غرف قريبة (Wi-Fi / Hotspot)', 'Nearby Rooms (Wi-Fi / Hotspot)');
  String get noNearbyRooms => t(
    'جاري البحث عن غرف على نفس الشبكة المحلية...\nتأكد من الاتصال بنفس شبكة Wi-Fi أو نقطة الاتصال.',
    'Scanning local network for rooms...\nEnsure you are on the same Wi-Fi or Hotspot.',
  );
  String get bleSectionTitle => t('بلوتوث BLE (مساند للاكتشاف واللوبي)', 'Bluetooth BLE (Companion Discovery)');
  String get bleScanBtn => t('بحث عبر البلوتوث', 'Scan BLE');
  String get bleStopBtn => t('إيقاف البحث', 'Stop Scan');
  String get bleNote => t(
    'البلوتوث يعمل كخيار مساند للاكتشاف وتبادل بيانات الغرفة فقط. اللعب اللحظي يتم عبر Wi-Fi / Hotspot لثبات أعلى بين Android و iOS.',
    'BLE works as a companion discovery/lobby option. Real-time combat uses local Wi-Fi / Hotspot for reliable Android & iOS sync.',
  );
  String get bleUnsupported => t('البلوتوث غير متاح أو مطفأ على هذا الجهاز', 'Bluetooth is unavailable or turned off');
  String get invalidQr => t('رمز QR غير صالح للعبة Delta Local Force', 'Invalid Delta Local Force QR code');
  String get codeNotFound => t(
    'لم يتم العثور على غرفة بهذا الرمز. امسح QR أو أدخل عنوان IP:المنفذ مباشرة.',
    'Room code not found nearby. Scan QR or enter IP:Port directly.',
  );

  // Lobby
  String get lobbyTitle => t('لوبي الغرفة', 'Room Lobby');
  String get roomCodeLabel => t('رمز الغرفة', 'Room Code');
  String get networkStatus => t('حالة الشبكة', 'Network Status');
  String get wifiReady => t('الشبكة المحلية جاهزة', 'Local Network Ready');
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
  String get showQr => t('إظهار QR', 'Show QR');
  String get hideQr => t('إخفاء QR', 'Hide QR');
  String get waitingForHost => t('بانتظار المضيف لبدء اللعبة...', 'Waiting for host to start...');
  String get hotspotHint => t(
    'نصيحة: يمكن للمضيف تشغيل نقطة اتصال (Hotspot) ليتصل بها الأصدقاء بدون إنترنت.',
    'Tip: Host can enable Mobile Hotspot so friends connect offline.',
  );

  // Errors
  String errorFromCode(String code) {
    switch (code) {
      case 'cannot_connect':
        return t('لا يمكن الاتصال بالمضيف', 'Cannot connect to host');
      case 'room_full':
        return t('الغرفة ممتلئة', 'Room is full');
      case 'round_started':
      case 'round_ended':
        return t('انتهت الجولة أو بدأت بالفعل', 'Round has started or ended');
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
  String get switchWeapon => t('السلاح', 'Weapon');
  String get aliveLabel => t('أحياء', 'Alive');
  String get killsLabel => t('إصابات', 'Kills');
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
  String get reasonTimeHighestKills => t('انتهى الوقت — أعلى عدد إصابات', 'Time expired — highest eliminations');
  String get reasonTimeHighestHp => t('انتهى الوقت — أعلى صحة متبقية', 'Time expired — highest remaining HP');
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
