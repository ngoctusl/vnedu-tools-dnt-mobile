import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../services/app_shared_data_store.dart';
import '../utils/ppct_lookup_controller.dart';
import '../widgets/giao_an_ai_generator_tab.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auto_activity_log_service.dart';
import '../services/background_permission_service.dart';
import '../services/extension_storage_service.dart';
import '../services/offline_cache_service.dart';

class GiaoAnFolderRule {
  final String id;
  final String monId;
  final String monName;
  final String khoiId;
  final List<String> lopIds; // rỗng = tất cả lớp thuộc khối
  final List<String> lopNames;
  final String folderUri;
  final String folderLabel;

  const GiaoAnFolderRule({
    required this.id,
    required this.monId,
    required this.monName,
    required this.khoiId,
    this.lopIds = const [],
    this.lopNames = const [],
    required this.folderUri,
    required this.folderLabel,
  });

  String get lopDisplay =>
      lopNames.isEmpty ? 'Tất cả lớp khối $khoiId' : 'Lớp ${lopNames.join(', ')}';

  Map<String, dynamic> toJson() => {
        'id': id,
        'monId': monId,
        'monName': monName,
        'khoiId': khoiId,
        'lopIds': lopIds,
        'lopNames': lopNames,
        'folderUri': folderUri,
        'folderLabel': folderLabel,
      };

  factory GiaoAnFolderRule.fromJson(Map<String, dynamic> json) {
    return GiaoAnFolderRule(
      id: (json['id'] ?? '').toString(),
      monId: (json['monId'] ?? '').toString(),
      monName: (json['monName'] ?? '').toString(),
      khoiId: (json['khoiId'] ?? '').toString(),
      lopIds: (json['lopIds'] is List)
          ? (json['lopIds'] as List).map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      lopNames: (json['lopNames'] is List)
          ? (json['lopNames'] as List).map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      folderUri: (json['folderUri'] ?? '').toString(),
      folderLabel: (json['folderLabel'] ?? '').toString(),
    );
  }
}

class GiaoAnSettings {
  static const String storageKey = 'dnt_giao_an_settings_v1';
  static const int minUploadAlarmId = 94000;
  static const int maxUploadAlarmId = 94099;

  final bool autoNotifyPending;
  final bool autoCheckMissingWeek;
  final bool autoOpenSmartCa;
  final bool autoSkipOversizeSign;
  final bool autoSubmitAfterSign;
  final bool autoFillPpct;

  // Weekly scheduled upload reminder
  final bool uploadReminderEnabled;
  final List<int> uploadReminderWeekdays; // 1=T2 .. 7=CN
  final int uploadReminderHour;
  final int uploadReminderMinute;
  final String uploadReminderAlertMode; // voice_ring, ring, notification
  final bool uploadReminderSkipIfDone;
  final bool uploadReminderRequireAck;

  // Silent folder auto-upload (auto-match subject/grade/week/period & upload silently)
  final String autoUploadFolderUri;
  final String autoUploadFolderLabel;
  final bool autoUploadEnabled;
  final String autoUploadTarget; // current, next, both
  final bool autoUploadAutoSubmit;
  final List<GiaoAnFolderRule> folderRules;

  bool get hasAnyAutoUploadFolder =>
      autoUploadFolderUri.isNotEmpty ||
      folderRules.any((r) => r.folderUri.isNotEmpty);

  const GiaoAnSettings({
    this.autoNotifyPending = true,
    this.autoCheckMissingWeek = true,
    this.autoOpenSmartCa = true,
    this.autoSkipOversizeSign = true,
    this.autoSubmitAfterSign = true,
    this.autoFillPpct = true,
    this.uploadReminderEnabled = true,
    this.uploadReminderWeekdays = const [6, 7],
    this.uploadReminderHour = 20,
    this.uploadReminderMinute = 0,
    this.uploadReminderAlertMode = 'voice_ring',
    this.uploadReminderSkipIfDone = true,
    this.uploadReminderRequireAck = false,
    this.autoUploadFolderUri = '',
    this.autoUploadFolderLabel = '',
    this.autoUploadEnabled = false,
    this.autoUploadTarget = 'both',
    this.autoUploadAutoSubmit = true,
    this.folderRules = const [],
  });

  GiaoAnSettings copyWith({
    bool? autoNotifyPending,
    bool? autoCheckMissingWeek,
    bool? autoOpenSmartCa,
    bool? autoSkipOversizeSign,
    bool? autoSubmitAfterSign,
    bool? autoFillPpct,
    bool? uploadReminderEnabled,
    List<int>? uploadReminderWeekdays,
    int? uploadReminderHour,
    int? uploadReminderMinute,
    String? uploadReminderAlertMode,
    bool? uploadReminderSkipIfDone,
    bool? uploadReminderRequireAck,
    String? autoUploadFolderUri,
    String? autoUploadFolderLabel,
    bool? autoUploadEnabled,
    String? autoUploadTarget,
    bool? autoUploadAutoSubmit,
    List<GiaoAnFolderRule>? folderRules,
  }) {
    return GiaoAnSettings(
      autoNotifyPending: autoNotifyPending ?? this.autoNotifyPending,
      autoCheckMissingWeek: autoCheckMissingWeek ?? this.autoCheckMissingWeek,
      autoOpenSmartCa: autoOpenSmartCa ?? this.autoOpenSmartCa,
      autoSkipOversizeSign: autoSkipOversizeSign ?? this.autoSkipOversizeSign,
      autoSubmitAfterSign: autoSubmitAfterSign ?? this.autoSubmitAfterSign,
      autoFillPpct: autoFillPpct ?? this.autoFillPpct,
      uploadReminderEnabled:
          uploadReminderEnabled ?? this.uploadReminderEnabled,
      uploadReminderWeekdays:
          uploadReminderWeekdays ?? this.uploadReminderWeekdays,
      uploadReminderHour: uploadReminderHour ?? this.uploadReminderHour,
      uploadReminderMinute: uploadReminderMinute ?? this.uploadReminderMinute,
      uploadReminderAlertMode:
          uploadReminderAlertMode ?? this.uploadReminderAlertMode,
      uploadReminderSkipIfDone:
          uploadReminderSkipIfDone ?? this.uploadReminderSkipIfDone,
      uploadReminderRequireAck:
          uploadReminderRequireAck ?? this.uploadReminderRequireAck,
      autoUploadFolderUri: autoUploadFolderUri ?? this.autoUploadFolderUri,
      autoUploadFolderLabel:
          autoUploadFolderLabel ?? this.autoUploadFolderLabel,
      autoUploadEnabled: autoUploadEnabled ?? this.autoUploadEnabled,
      autoUploadTarget: autoUploadTarget ?? this.autoUploadTarget,
      autoUploadAutoSubmit: autoUploadAutoSubmit ?? this.autoUploadAutoSubmit,
      folderRules: folderRules ?? this.folderRules,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoNotifyPending': autoNotifyPending,
        'autoCheckMissingWeek': autoCheckMissingWeek,
        'autoOpenSmartCa': autoOpenSmartCa,
        'autoSkipOversizeSign': autoSkipOversizeSign,
        'autoSubmitAfterSign': autoSubmitAfterSign,
        'autoFillPpct': autoFillPpct,
        'uploadReminderEnabled': uploadReminderEnabled,
        'uploadReminderWeekdays': uploadReminderWeekdays,
        'uploadReminderHour': uploadReminderHour,
        'uploadReminderMinute': uploadReminderMinute,
        'uploadReminderAlertMode': uploadReminderAlertMode,
        'uploadReminderSkipIfDone': uploadReminderSkipIfDone,
        'uploadReminderRequireAck': uploadReminderRequireAck,
        'autoUploadFolderUri': autoUploadFolderUri,
        'autoUploadFolderLabel': autoUploadFolderLabel,
        'autoUploadEnabled': autoUploadEnabled,
        'autoUploadTarget': autoUploadTarget,
        'autoUploadAutoSubmit': autoUploadAutoSubmit,
        'folderRules': folderRules.map((r) => r.toJson()).toList(),
      };

  factory GiaoAnSettings.fromJson(Map<String, dynamic> json) {
    final rawDays = json['uploadReminderWeekdays'];
    List<int> parsedDays = const [6, 7];
    if (rawDays is List) {
      parsedDays = rawDays
          .map((e) => int.tryParse(e.toString()) ?? 0)
          .where((d) => d >= 1 && d <= 7)
          .toSet()
          .toList()
        ..sort();
    }
    final mode = (json['uploadReminderAlertMode'] ?? 'voice_ring').toString();
    return GiaoAnSettings(
      autoNotifyPending: json['autoNotifyPending'] != false,
      autoCheckMissingWeek: json['autoCheckMissingWeek'] != false,
      autoOpenSmartCa: json['autoOpenSmartCa'] != false,
      autoSkipOversizeSign: json['autoSkipOversizeSign'] != false,
      autoSubmitAfterSign: json['autoSubmitAfterSign'] != false,
      autoFillPpct: json['autoFillPpct'] != false,
      uploadReminderEnabled: json['uploadReminderEnabled'] != false,
      uploadReminderWeekdays: parsedDays,
      uploadReminderHour:
          ((json['uploadReminderHour'] as num?)?.toInt() ?? 20).clamp(0, 23),
      uploadReminderMinute:
          ((json['uploadReminderMinute'] as num?)?.toInt() ?? 0).clamp(0, 59),
      uploadReminderAlertMode:
          (mode == 'voice_ring' || mode == 'ring' || mode == 'notification')
              ? mode
              : 'voice_ring',
      uploadReminderSkipIfDone: json['uploadReminderSkipIfDone'] != false,
      uploadReminderRequireAck: json['uploadReminderRequireAck'] == true,
      autoUploadFolderUri: (json['autoUploadFolderUri'] ?? '').toString(),
      autoUploadFolderLabel: (json['autoUploadFolderLabel'] ?? '').toString(),
      autoUploadEnabled: json['autoUploadEnabled'] == true,
      autoUploadTarget: ['current', 'next', 'both']
              .contains((json['autoUploadTarget'] ?? '').toString())
          ? json['autoUploadTarget'].toString()
          : 'both',
      autoUploadAutoSubmit: json['autoUploadAutoSubmit'] != false,
      folderRules: (json['folderRules'] is List)
          ? (json['folderRules'] as List)
              .whereType<Map>()
              .map((m) => GiaoAnFolderRule.fromJson(Map<String, dynamic>.from(m)))
              .where((r) => r.folderUri.isNotEmpty && r.monId.isNotEmpty && r.khoiId.isNotEmpty)
              .toList()
          : const [],
    );
  }

  static Future<GiaoAnSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return GiaoAnSettings.fromJson(decoded);
        }
      }
    } catch (_) {}
    return const GiaoAnSettings();
  }

  static Future<void> save(GiaoAnSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  static Future<int> rescheduleUploadReminder(
    GiaoAnSettings settings, {
    List<String> missingNextWeek = const [],
    int nextWeekNum = 0,
    bool hasCheckedStatus = false,
    bool logAction = false,
  }) async {
    await BackgroundPermissionService.instance.cancelNativeAlarmRange(
      minId: minUploadAlarmId,
      maxId: maxUploadAlarmId,
    );
    if (!settings.uploadReminderEnabled ||
        settings.uploadReminderWeekdays.isEmpty) {
      if (logAction) {
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: 'Đã tắt lịch nhắc nộp giáo án hằng tuần',
          detail: 'Không còn báo thức nhắc nộp giáo án tự động.',
        );
      }
      return 0;
    }

    final now = DateTime.now();
    int scheduled = 0;
    int nextId = minUploadAlarmId + 1;

    for (int offset = 0; offset < 21; offset++) {
      final day =
          DateTime(now.year, now.month, now.day).add(Duration(days: offset));
      if (!settings.uploadReminderWeekdays.contains(day.weekday)) continue;
      final trigger = DateTime(
        day.year,
        day.month,
        day.day,
        settings.uploadReminderHour,
        settings.uploadReminderMinute,
      );
      if (!trigger.isAfter(now.add(const Duration(seconds: 20)))) continue;

      final isThisWeek = offset <= 6;
      if (isThisWeek &&
          settings.uploadReminderSkipIfDone &&
          hasCheckedStatus &&
          nextWeekNum > 0 &&
          missingNextWeek.isEmpty) {
        continue;
      }

      if (nextId > maxUploadAlarmId) break;
      final hasMissingDetails = isThisWeek &&
          hasCheckedStatus &&
          nextWeekNum > 0 &&
          missingNextWeek.isNotEmpty;
      final title = hasMissingDetails
          ? '📚 Nhắc nộp Giáo án Tuần $nextWeekNum'
          : '📚 Nhắc nộp Giáo án tuần mới';
      final body = hasMissingDetails
          ? 'Còn thiếu ${missingNextWeek.length} giáo án (${missingNextWeek.join(', ')}). Hãy tải lên và gửi duyệt kịp thời.'
          : 'Đến giờ kiểm tra và tải lên giáo án tuần tới trên vnEdu.';
      final voiceText = hasMissingDetails
          ? 'Nhắc nhở nộp giáo án tuần $nextWeekNum. Hiện còn thiếu ${missingNextWeek.length} giáo án chưa tải lên. Vui lòng kiểm tra và nộp giáo án.'
          : 'Đến giờ kiểm tra và tải lên giáo án tuần tới trên vi en e du.';

      await BackgroundPermissionService.instance.scheduleNativeLessonAlarm(
        id: nextId++,
        triggerAt: trigger,
        title: title,
        body: body,
        voiceText: voiceText,
        alertMode: settings.uploadReminderAlertMode,
        volumePercent: 95,
        showNotification: true,
        autoDismiss: !settings.uploadReminderRequireAck,
        repeatIntervalMinutes: settings.uploadReminderRequireAck ? 5 : 0,
        repeatMaxCount: settings.uploadReminderRequireAck ? 6 : 0,
        requireAck: settings.uploadReminderRequireAck,
      );
      scheduled++;
    }

    if (logAction) {
      String two(int n) => n.toString().padLeft(2, '0');
      const labels = {
        1: 'T2',
        2: 'T3',
        3: 'T4',
        4: 'T5',
        5: 'T6',
        6: 'T7',
        7: 'CN'
      };
      final dayStr = settings.uploadReminderWeekdays
          .map((d) => labels[d] ?? 'T$d')
          .join(', ');
      await AutoActivityLogService.log(
        category: 'giaoan',
        title: 'Lên lịch nhắc nộp giáo án hằng tuần',
        detail:
            'Đã đặt $scheduled lịch vào ${two(settings.uploadReminderHour)}:${two(settings.uploadReminderMinute)} ($dayStr)',
      );
    }
    return scheduled;
  }
}

class _AutoUploadDraft {
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final String base64Data;
  String ten;
  String loaiId;
  String tbmId;
  String khoiId;
  String monId;
  Set<String> lopIds;
  int tuTuan;
  int denTuan;
  int fromTime;
  int toTime;
  String lectureContent;
  final List<String> warnings;
  String status; // ready, uploading, done, error
  String statusMsg;

  _AutoUploadDraft({
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.base64Data,
    required this.ten,
    required this.loaiId,
    required this.tbmId,
    required this.khoiId,
    required this.monId,
    required this.lopIds,
    required this.tuTuan,
    required this.denTuan,
    required this.fromTime,
    required this.toTime,
    this.lectureContent = '',
    this.warnings = const [],
    this.status = 'ready',
    this.statusMsg = '',
  });
}

class GiaoAnScreen extends StatefulWidget {
  final int openTrigger;
  final int? initialSubTab;
  final String? initialMineFilter;
  final bool autoSelectMineFiltered;
  final OfflineDashboardData dashboardData;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;

  const GiaoAnScreen({
    super.key,
    required this.openTrigger,
    this.initialSubTab,
    this.initialMineFilter,
    this.autoSelectMineFiltered = false,
    required this.dashboardData,
    required this.onBridgeCall,
    required this.onOpenVnEduWeb,
  });

  @override
  State<GiaoAnScreen> createState() => _GiaoAnScreenState();
}

class _GiaoAnScreenState extends State<GiaoAnScreen> {
  static const List<String> _quickReviewTemplates = [
    'Giáo án đảm bảo chuẩn kiến thức kỹ năng, đúng tiến độ PPCT.',
    'Nội dung đầy đủ, trình bày khoa học, rõ ràng. Duyệt.',
    'Cần bổ sung rõ hơn hoạt động luyện tập/vận dụng và kiểm tra đánh giá.',
    'Kiểm tra lại số tiết PPCT và tên bài cho khớp với kế hoạch dạy học.',
  ];

  GiaoAnSettings _settings = const GiaoAnSettings();
  bool _silentAutoUploadRunning = false;
  bool _silentAutoUploadRanSession = false;

  bool _loadingInit = true;
  bool _loadingList = false;
  bool _loadingReview = false;
  bool _loadingComments = false;
  bool _busyAction = false;
  String? _errorMsg;
  String? _listErrorMsg;
  String? _listDebugHint;

  // Sub-tab: 0 = Của tôi, 1 = Duyệt Tổ BM, 2 = Tổng quan & Nhận xét
  int _subTab = 0;

  // Metadata from MOBILE_GADT_INIT
  bool _isShire = true;
  bool _canReview = false;
  bool _outOfSpace = false;
  String _outOfSpaceMsg = '';
  String _capHoc = '2';
  Map<String, dynamic> _shire = {};
  Map<String, dynamic> _smartCa = {};
  List<Map<String, dynamic>> _toBoMons = [];
  List<Map<String, dynamic>> _toBoMonReviews = [];
  List<Map<String, dynamic>> _monHocs = [];
  List<Map<String, dynamic>> _khoiHocs = [];
  List<Map<String, dynamic>> _lopHocs = [];
  List<Map<String, dynamic>> _loaiGiaoAns = [];
  List<Map<String, dynamic>> _tuanHocs = [];
  List<Map<String, dynamic>> _teachersWithGa = [];

  // Lists
  List<Map<String, dynamic>> _myItems = [];
  List<Map<String, dynamic>> _reviewItems = [];
  List<Map<String, dynamic>> _commentBlocks = [];

  // Filters - Mine
  String _searchMine = '';
  String _statusFilterMine = 'all'; // all, draft, pending, approved, rejected, unsigned
  String _khoiFilterMine = '0';
  String _tuanFilterMine = '0';
  final Set<String> _selectedMineIds = {};
  bool _pendingAutoSelectMine = false;

  // Filters - Review
  String _reviewTbmId = '0';
  String _reviewGvId = '0';
  String _reviewStatus = '3'; // default: Chờ Tổ trưởng kiểm tra
  String _searchReview = '';
  bool _reviewOnlyUnsigned = false;
  final Set<String> _selectedReviewIds = {};

  // Comments tab
  int _commentMonth = DateTime.now().month;
  String _commentTbmId = '0';

  final TextEditingController _searchMineCtrl = TextEditingController();
  final TextEditingController _searchReviewCtrl = TextEditingController();

  static const int _kTabIndex = 12;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  int _lastStoreHocKy = AppSharedDataStore.instance.hocKy;
  bool _needsReload = false;

  void _resetScrollToTop() {
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      if (!_loadingInit && !_loadingList) _loadAll();
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    if (_lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _lastStoreHocKy != st.hocKy) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _lastStoreHocKy = st.hocKy;
      setState(() {
        _myItems = [];
        _reviewItems = [];
        _commentBlocks = [];
        _errorMsg = null;
        _listErrorMsg = null;
      });
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      if (!_loadingInit && !_loadingList) _loadAll();
    }
  }

  @override
  void initState() {
    super.initState();
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    _applyOpenPreset(triggerSetState: false);
    _loadSettingsAndInit();
  }

  void _applyOpenPreset({bool triggerSetState = true}) {
    void apply() {
      if (widget.initialSubTab != null) {
        _subTab = widget.initialSubTab!;
      }
      if (widget.initialMineFilter != null) {
        _statusFilterMine = widget.initialMineFilter!;
        _khoiFilterMine = '0';
        _tuanFilterMine = '0';
        _searchMine = '';
        _searchMineCtrl.clear();
      }
      _pendingAutoSelectMine = widget.autoSelectMineFiltered;
      if (_pendingAutoSelectMine && _myItems.isNotEmpty) {
        _selectAllFilteredMine();
      }
    }
    if (triggerSetState && mounted) {
      setState(apply);
    } else {
      apply();
    }
  }

  List<Map<String, dynamic>> _getFilteredMineItems() {
    return _myItems.where((it) {
      final st = (it['status'] ?? '').toString();
      if (_statusFilterMine == 'draft' && st != '4') return false;
      if (_statusFilterMine == 'wait_tcm' && st != '3') return false;
      if (_statusFilterMine == 'wait_bgh' && st != '5') return false;
      if (_statusFilterMine == 'pending' && st != '3' && st != '5') return false;
      if (_statusFilterMine == 'approved' && st != '1' && st != '10') return false;
      if (_statusFilterMine == 'rejected' && st != '2' && st != '6') return false;
      if (_statusFilterMine == 'unsigned' && (it['ks_status_gv'] ?? '0').toString() == '2') {
        return false;
      }
      if (_khoiFilterMine != '0' && (it['khoi_id'] ?? '').toString() != _khoiFilterMine) {
        return false;
      }
      if (_tuanFilterMine != '0') {
        final tuans = (it['tuan'] ?? '').toString().split(',').map((e) => e.trim()).toSet();
        if (!tuans.contains(_tuanFilterMine)) return false;
      }
      if (_searchMine.isNotEmpty) {
        final q = _searchMine.toLowerCase();
        final hay =
            '${it['ten'] ?? ''} ${it['lecture_content'] ?? ''} ${it['mon_hoc'] ?? ''} ${it['lop_hoc'] ?? ''} ${it['file_name'] ?? ''}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  void _selectAllFilteredMine() {
    final ids = _getFilteredMineItems()
        .map((e) => (e['id'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toList();
    _selectedMineIds
      ..clear()
      ..addAll(ids);
  }

  @override
  void didUpdateWidget(covariant GiaoAnScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      if (_needsReload) {
        _needsReload = false;
        _resetScrollToTop();
      }
      _applyOpenPreset(triggerSetState: true);
      _loadAll(silent: _myItems.isNotEmpty);
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _searchMineCtrl.dispose();
    _searchReviewCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettingsAndInit() async {
    final s = await GiaoAnSettings.load();
    if (mounted) setState(() => _settings = s);
    await _loadAll();
  }

  List<Map<String, dynamic>> _asMapList(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadAll({bool silent = false}) async {
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    if (!silent && mounted) {
      setState(() {
        _loadingInit = true;
        _errorMsg = null;
      });
    }
    try {
      final initRes = await widget.onBridgeCall('MOBILE_GADT_INIT', {});
      if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
      if (initRes['ok'] != true) {
        if (mounted) {
          setState(() {
            _loadingInit = false;
            _errorMsg = (initRes['error'] ?? 'Chưa kết nối được phiên vnEdu.').toString();
          });
        }
        return;
      }

      final shire = initRes['shire'] is Map
          ? Map<String, dynamic>.from(initRes['shire'] as Map)
          : <String, dynamic>{};
      final tbmReviews = _asMapList(initRes['toBoMonReviews']);
      final tbms = _asMapList(initRes['toBoMons']);

      if (mounted) {
        setState(() {
          _capHoc = (initRes['capHoc'] ?? '2').toString();
          _shire = shire;
          _isShire = shire['isShire'] != false;
          _canReview = initRes['canReview'] == true;
          _outOfSpace = initRes['outOfSpace'] == true;
          _outOfSpaceMsg = (initRes['outOfSpaceMsg'] ?? '').toString();
          _smartCa = initRes['smartCa'] is Map
              ? Map<String, dynamic>.from(initRes['smartCa'] as Map)
              : <String, dynamic>{};
          _toBoMons = tbms;
          _toBoMonReviews = tbmReviews;
          _monHocs = _asMapList(initRes['monHocs']);
          _khoiHocs = _asMapList(initRes['khoiHocs']);
          _lopHocs = _asMapList(initRes['lopHocs']);
          _loaiGiaoAns = _asMapList(initRes['loaiGiaoAns']);
          _tuanHocs = _asMapList(initRes['tuanHocs']);
          _teachersWithGa = _asMapList(initRes['teachersWithGa']);
          if (_reviewTbmId == '0' && tbmReviews.isNotEmpty) {
            _reviewTbmId = (tbmReviews.first['id'] ?? '0').toString();
          }
          if (_commentTbmId == '0' && tbms.isNotEmpty) {
            _commentTbmId = (tbms.first['id'] ?? '0').toString();
          }
          _loadingInit = false;
        });
      }

      await Future.wait([
        _loadMyItems(),
        if (_canReview) _loadReviewItems(),
        _loadComments(),
      ]);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingInit = false;
          _errorMsg = 'Lỗi tải dữ liệu giáo án: $e';
        });
      }
    }
  }

  String _normTeacherName(String raw) {
    final s = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    const src = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
    const dst = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final idx = src.indexOf(s[i]);
      buf.write(idx >= 0 ? dst[idx] : s[i]);
    }
    return buf.toString();
  }

  Future<void> _loadMyItems() async {
    if (mounted) {
      setState(() {
        _loadingList = true;
        _listErrorMsg = null;
      });
    }
    try {
      final tbmIds = _toBoMons
          .map((e) => (e['id'] ?? '').toString().trim())
          .where((id) => id.isNotEmpty && id != '0')
          .toList();
      final revTbmIds = _toBoMonReviews
          .map((e) => (e['id'] ?? '').toString().trim())
          .where((id) => id.isNotEmpty && id != '0')
          .toList();
      final res = await widget.onBridgeCall('MOBILE_GADT_LIST', {
        'mode': 'mine',
        'cap': int.tryParse(_capHoc) ?? 2,
        'limit': 150,
        'to_chuyen_mon_ids': tbmIds,
        'review_tbm_ids': revTbmIds,
        'teacher_name': widget.dashboardData.teacherName,
        'teachers_with_ga': _teachersWithGa,
      });
      if (mounted) {
        setState(() {
          if (res['ok'] == true) {
            final rawMine = _asMapList(res['items']);
            final myNameNorm = _normTeacherName(widget.dashboardData.teacherName);
            _myItems = myNameNorm.isEmpty
                ? rawMine
                : rawMine.where((it) {
                    final owner = _normTeacherName(
                      (it['ho_ten'] ?? it['ten_gv'] ?? it['gv_name'] ?? it['nguoi_tao'] ?? '').toString(),
                    );
                    return owner.isEmpty || owner == myNameNorm;
                  }).toList();
            _listErrorMsg = null;
            final dh = (res['debugHint'] ?? '').toString().trim();
            _listDebugHint = dh.isNotEmpty ? dh : null;
            _selectedMineIds.removeWhere(
              (id) => !_myItems.any((e) => (e['id'] ?? '').toString() == id),
            );
            if (_pendingAutoSelectMine) {
              _selectAllFilteredMine();
              _pendingAutoSelectMine = false;
            }
          } else {
            _listErrorMsg = (res['error'] ??
                    'Không tải được danh sách giáo án từ vnEdu. Hãy kiểm tra phiên đăng nhập ở tab vnEdu.')
                .toString();
          }
          _loadingList = false;
        });
        _syncUploadReminderSchedule(logAction: false);
        unawaited(_syncGiaoAnSummaryToNotifications());
        if (_settings.autoUploadEnabled &&
            _settings.hasAnyAutoUploadFolder &&
            !_silentAutoUploadRanSession &&
            !_silentAutoUploadRunning) {
          _silentAutoUploadRanSession = true;
          _runSilentFolderAutoUpload(manual: false);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingList = false;
          _listErrorMsg = 'Lỗi tải danh sách giáo án: $e';
        });
      }
    }
  }

  Future<void> _loadReviewItems() async {
    if (!_canReview) return;
    if (mounted) setState(() => _loadingReview = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_LIST', {
        'mode': 'review',
        'to_chuyen_mon': _reviewTbmId,
        'filter_gv': _reviewGvId,
        'status': _reviewStatus == 'all' ? 0 : (int.tryParse(_reviewStatus) ?? 0),
        'cap': int.tryParse(_capHoc) ?? 2,
        'limit': 150,
      });
      if (mounted) {
        setState(() {
          if (res['ok'] == true) {
            _reviewItems = _asMapList(res['items']);
            _selectedReviewIds.removeWhere(
              (id) => !_reviewItems.any((e) => (e['id'] ?? '').toString() == id),
            );
          }
          _loadingReview = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingReview = false);
    }
  }

  Future<void> _loadComments() async {
    if (mounted) setState(() => _loadingComments = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_GET_COMMENTS', {
        'thang': _commentMonth,
        'to_chuyen_mon': _commentTbmId,
      });
      if (mounted) {
        setState(() {
          if (res['ok'] == true) {
            _commentBlocks = _asMapList(res['blocks']);
          }
          _loadingComments = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingComments = false);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // =========================================================================
  // STATUS & HELPER FORMATTERS
  // =========================================================================
  String _statusLabel(String st) {
    switch (st) {
      case '1':
        return _isShire ? 'BGH đã duyệt' : 'Đã duyệt';
      case '2':
        return _isShire ? 'BGH từ chối' : 'Từ chối';
      case '3':
        return _isShire ? 'Chờ TT kiểm tra' : 'Chờ xác nhận';
      case '4':
        return 'Đang soạn thảo';
      case '5':
        return 'Chờ BGH kiểm tra';
      case '6':
        return 'TT từ chối';
      case '10':
        return 'Đã điều chỉnh';
      default:
        return 'Khác ($st)';
    }
  }

  Color _statusColor(String st) {
    switch (st) {
      case '1':
      case '10':
        return const Color(0xFF059669);
      case '2':
      case '6':
        return const Color(0xFFDC2626);
      case '3':
        return const Color(0xFFD97706);
      case '5':
        return const Color(0xFF2563EB);
      case '4':
      default:
        return const Color(0xFF64748B);
    }
  }

  int _detectCurrentWeekNum() {
    for (final w in _tuanHocs) {
      if (w['present'] == 1 || w['present'] == '1') {
        final n = int.tryParse((w['tuan'] ?? '').toString());
        if (n != null && n > 0) return n;
      }
    }
    final now = DateTime.now();
    for (final w in _tuanHocs) {
      final tu = DateTime.tryParse((w['tu_ngay'] ?? '').toString());
      final den = DateTime.tryParse((w['den_ngay'] ?? '').toString());
      if (tu != null && den != null) {
        if (!now.isBefore(tu) && !now.isAfter(den.add(const Duration(days: 1)))) {
          final n = int.tryParse((w['tuan'] ?? '').toString());
          if (n != null && n > 0) return n;
        }
      }
    }
    int maxW = 0;
    for (final it in _myItems) {
      final parts = (it['tuan'] ?? '').toString().split(',');
      for (final p in parts) {
        final n = int.tryParse(p.trim()) ?? 0;
        if (n > maxW) maxW = n;
      }
    }
    return maxW > 0 ? maxW : 1;
  }

  String _normSubjectKey(String raw) {
    final s = _normTeacherName(raw)
        .replaceAll('&', ' va ')
        .replaceAll(RegExp(r'[,./_-]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.contains('hoat dong trai nghiem') || s == 'hdtn' || s == 'hdtn hn' || s == 'hdtnhn') {
      return 'hdtn_hn';
    }
    if ((s.contains('lich su') && s.contains('dia l')) || s == 'ls dl' || s == 'lsdl') {
      return 'ls_dl';
    }
    if (s.contains('khoa hoc tu nhien') || s == 'khtn') {
      return 'khtn';
    }
    if (s.contains('giao duc cong dan') || s == 'gdcd') {
      return 'gdcd';
    }
    if (s.contains('giao duc dia phuong') || s == 'gddp') {
      return 'gddp';
    }
    if (s.contains('giao duc the chat') || s == 'gdtc') {
      return 'gdtc';
    }
    return s;
  }

  int _extractLessonWeekNum(LessonEntry l) {
    final m1 = RegExp(r'tu[aầ]n\s*(\d+)', caseSensitive: false).firstMatch(l.weekLabel);
    if (m1 != null) return int.tryParse(m1.group(1) ?? '') ?? 0;
    final m2 = RegExp(r'(?:tu[aầ]n|w|week)?\s*(\d+)', caseSensitive: false).firstMatch(l.weekKey);
    if (m2 != null) return int.tryParse(m2.group(1) ?? '') ?? 0;
    return 0;
  }

  /// Chỉ tính thiếu giáo án cho các môn+khối THỰC SỰ đã lên LBG trong đúng tuần [weekNum]
  /// (không tính các môn/khối không có LBG trong tuần đó).
  List<String> _findMissingSubjectsForWeek(int weekNum) {
    if (weekNum <= 0) return [];
    final expectedByKey = <String, String>{};
    for (final l in widget.dashboardData.lessons) {
      if (_extractLessonWeekNum(l) != weekNum) continue;
      // Chỉ tính những tiết đã thực sự lên LBG (có tên bài hoặc PPCT)
      if (l.tenBai.trim().isEmpty && l.ppctRaw.trim().isEmpty) continue;
      final mon = l.mon.trim();
      final khoiM = RegExp(r'^(\d+)').firstMatch(l.lop.trim());
      final khoi = khoiM?.group(1) ?? l.khoi.trim();
      if (mon.isNotEmpty && khoi.isNotEmpty) {
        final key = '${_normSubjectKey(mon)}__$khoi';
        expectedByKey.putIfAbsent(key, () => '$mon (Khối $khoi)');
      }
    }
    if (expectedByKey.isEmpty) return [];

    final coveredKeys = <String>{};
    for (final it in _myItems) {
      final tuans = (it['tuan'] ?? '')
          .toString()
          .split(',')
          .map((e) => int.tryParse(e.trim()) ?? -1)
          .toSet();
      if (!tuans.contains(weekNum)) continue;
      final mon = (it['mon_hoc'] ?? '').toString().trim();
      final khoi = (it['khoi_id'] ?? '').toString().trim();
      if (mon.isNotEmpty && khoi.isNotEmpty) {
        coveredKeys.add('${_normSubjectKey(mon)}__$khoi');
      }
    }
    final missing = expectedByKey.entries
        .where((e) => !coveredKeys.contains(e.key))
        .map((e) => e.value)
        .toList()
      ..sort();
    return missing;
  }

  // =========================================================================
  // ACTIONS: SUBMIT, CANCEL, DELETE, REVIEW, SMARTCA SIGN, PDF PREVIEW, EDIT
  // =========================================================================
  Future<void> _submitGiaoAn(List<String> ids) async {
    if (ids.isEmpty || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_SUBMIT', {'ids': ids});
      if (res['ok'] == true) {
        _showSnack('Đã gửi duyệt ${ids.length} giáo án!');
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: 'Gửi duyệt ${ids.length} giáo án',
          detail: (res['msg'] ?? '').toString(),
        );
        _selectedMineIds.clear();
        await _loadMyItems();
      } else {
        _showSnack((res['error'] ?? res['msg'] ?? 'Gửi duyệt thất bại.').toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _cancelSubmit(String id, String title) async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_CANCEL_SUBMIT', {'id': id});
      if (res['ok'] == true) {
        _showSnack('Đã hủy gửi duyệt "$title".');
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: 'Hủy gửi duyệt giáo án',
          detail: title,
        );
        await _loadMyItems();
      } else {
        _showSnack((res['error'] ?? res['msg'] ?? 'Không hủy được.').toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _deleteGiaoAn(List<String> ids) async {
    if (ids.isEmpty || _busyAction) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa giáo án'),
        content: Text('Bạn có chắc muốn xóa ${ids.length} giáo án đã chọn không?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busyAction = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_DELETE', {'ids': ids});
      if (res['ok'] == true) {
        _showSnack('Đã xóa ${ids.length} giáo án.');
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: 'Xóa ${ids.length} giáo án',
        );
        _selectedMineIds.clear();
        await _loadMyItems();
      } else {
        _showSnack((res['error'] ?? res['msg'] ?? 'Xóa thất bại.').toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _signSmartCa(List<String> ids, {required bool isTt}) async {
    if (ids.isEmpty || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      _showSnack(
        'Đang chuẩn bị ký số SmartCA (${ids.length} giáo án)...',
      );

      final res = await widget.onBridgeCall('MOBILE_GADT_SIGN_SMARTCA', {
        'ids': ids,
        'tt': isTt ? 1 : 0,
        'skipOversize': _settings.autoSkipOversizeSign,
      });

      // Giáo án PDF cần mở hộp thoại chèn/duyệt vị trí chữ ký SmartCA gốc trên vnEdu
      if (res['openedPlacementDialog'] == true) {
        final fileCount = (res['fileCount'] as num?)?.toInt() ?? ids.length;
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: isTt
              ? 'Mở khung chèn chữ ký SmartCA Tổ BM ($fileCount giáo án PDF)'
              : 'Mở khung chèn chữ ký SmartCA ($fileCount giáo án PDF)',
          detail: (res['msg'] ?? '').toString(),
        );
        _showSnack(
          (res['msg'] ?? 'Đã mở khung chèn chữ ký SmartCA ($fileCount giáo án PDF) trên tab vnEdu. Kiểm tra chữ ký rồi bấm Ký số!').toString(),
        );
        widget.onOpenVnEduWeb();
        return;
      }

      if (res['needVnEduDesktop'] == true) {
        _showSnack(
          (res['error'] ?? 'Hãy mở tab vnEdu đã đăng nhập rồi bấm Ký số lại.').toString(),
          isError: true,
        );
        widget.onOpenVnEduWeb();
        return;
      }

      if (res['ok'] == true) {
        AppSharedDataStore.instance.markDirty(SharedDataDomain.giaoAn);
        AppSharedDataStore.instance.markDirty(SharedDataDomain.bgh);
        final signedCount = (res['signedCount'] as num?)?.toInt() ?? ids.length;
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: isTt
              ? 'Ký số Tổ BM $signedCount giáo án'
              : 'Ký số SmartCA $signedCount giáo án',
          detail: (res['msg'] ?? '').toString(),
        );

        // Tự động gửi duyệt ngay sau khi ký số GV thành công nếu bật tùy chọn
        if (!isTt && _settings.autoSubmitAfterSign) {
          final draftIds = ids.where((id) {
            final item = _myItems.firstWhere(
              (e) => (e['id'] ?? '').toString() == id,
              orElse: () => {},
            );
            final st = (item['status'] ?? '').toString();
            return st == '4' || st == '2' || st == '6' || st == '10' || st.isEmpty;
          }).toList();
          if (draftIds.isNotEmpty) {
            final subRes = await widget.onBridgeCall('MOBILE_GADT_SUBMIT', {'ids': draftIds});
            if (subRes['ok'] == true) {
              await AutoActivityLogService.log(
                category: 'giaoan',
                title: 'Tự động gửi duyệt ${draftIds.length} giáo án sau khi ký số',
              );
              _showSnack('Đã ký số $signedCount & tự gửi duyệt ${draftIds.length} giáo án!');
            } else {
              final errMsg = (subRes['error'] ?? subRes['msg'] ?? 'Không rõ lỗi').toString();
              await AutoActivityLogService.log(
                category: 'error',
                title: 'Lỗi tự gửi duyệt ${draftIds.length} giáo án lên Tổ trưởng',
                detail: errMsg,
                status: 'error',
              );
              _showSnack('Đã ký số $signedCount giáo án (gửi Tổ trưởng lỗi: $errMsg).', isError: true);
            }
          } else {
            _showSnack('Đã ký số SmartCA thành công $signedCount giáo án!');
          }
        } else {
          _showSnack('Đã ký số SmartCA thành công $signedCount giáo án!');
        }

        if (isTt) {
          _selectedReviewIds.clear();
          await _loadReviewItems();
        } else {
          _selectedMineIds.clear();
          await _loadMyItems();
        }
      } else {
        _showSnack(
          (res['error'] ?? res['msg'] ?? 'Ký số SmartCA không thành công.').toString(),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _openReviewDialog(List<String> ids, {required int defaultStatus}) async {
    if (ids.isEmpty || _busyAction) return;
    int status = defaultStatus; // 1 = Đã kiểm tra, 2 = Không chấp nhận
    final commentCtrl = TextEditingController();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 18,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Xét duyệt Tổ BM (${ids.length} giáo án)',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(
                        value: 1,
                        label: Text('Đã kiểm tra'),
                        icon: Icon(Icons.check_circle_outline_rounded),
                      ),
                      ButtonSegment(
                        value: 2,
                        label: Text('Từ chối'),
                        icon: Icon(Icons.cancel_outlined),
                      ),
                    ],
                    selected: {status},
                    onSelectionChanged: (s) => setModalState(() => status = s.first),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mẫu nhận xét nhanh:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _quickReviewTemplates.map((tpl) {
                      return ActionChip(
                        label: Text(
                          tpl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          commentCtrl.text = tpl;
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: commentCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Nhận xét (tuỳ chọn)',
                      hintText: 'Nhập nhận xét hoặc chạm mẫu ở trên...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: status == 1
                            ? const Color(0xFF059669)
                            : Colors.red.shade600,
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      icon: Icon(status == 1 ? Icons.check_rounded : Icons.close_rounded),
                      label: Text(status == 1 ? 'Xác nhận duyệt' : 'Xác nhận từ chối'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (confirmed != true) return;
    setState(() => _busyAction = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_REVIEW', {
        'ids': ids,
        'status': status,
        'comment': commentCtrl.text.trim(),
      });
      if (res['ok'] == true) {
        _showSnack(
          status == 1
              ? 'Đã duyệt ${ids.length} giáo án!'
              : 'Đã từ chối ${ids.length} giáo án.',
        );
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: status == 1
              ? 'Duyệt Tổ BM ${ids.length} giáo án'
              : 'Từ chối ${ids.length} giáo án',
          detail: commentCtrl.text.trim(),
        );
        _selectedReviewIds.clear();
        await _loadReviewItems();
      } else {
        _showSnack((res['error'] ?? res['msg'] ?? 'Xét duyệt thất bại.').toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _previewPdf(Map<String, dynamic> item, {bool isTt = false}) async {
    final id = (item['id'] ?? '').toString();
    final title = (item['ten'] ?? 'Giáo án').toString();
    final fileName = (item['file_name'] ?? 'giao_an_$id.pdf').toString();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final urlRes = await widget.onBridgeCall('MOBILE_GADT_VIEW_URL', {
        'id': id,
        'share': 0,
        'tt': isTt ? 1 : 0,
      });
      if (urlRes['ok'] != true || (urlRes['url'] ?? '').toString().isEmpty) {
        if (mounted) Navigator.pop(context);
        _showSnack((urlRes['error'] ?? 'Không mở được tệp giáo án.').toString(), isError: true);
        return;
      }
      final pdfRes = await widget.onBridgeCall('FETCH_PDF_BASE64', {
        'url': urlRes['url'].toString(),
      });
      if (pdfRes['ok'] != true || (pdfRes['base64'] ?? '').toString().isEmpty) {
        if (mounted) Navigator.pop(context);
        _showSnack((pdfRes['error'] ?? 'Không tải được nội dung PDF giáo án.').toString(), isError: true);
        return;
      }
      final b64 = pdfRes['base64'].toString();
      final renderRes = await widget.onBridgeCall('RENDER_PDF_PAGES', {
        'base64': b64,
        'maxPages': 20,
      });
      if (mounted) Navigator.pop(context);
      final rawPages = (renderRes['pages'] is List)
          ? (renderRes['pages'] as List).map((e) => e.toString()).toList()
          : <String>[];
      final decodedPages = <Uint8List>[];
      for (final raw in rawPages) {
        try {
          final clean = raw.contains(',')
              ? raw.substring(raw.indexOf(',') + 1).trim()
              : raw.trim();
          if (clean.isNotEmpty) {
            decodedPages.add(base64Decode(clean));
          }
        } catch (_) {}
      }
      final renderErr = (renderRes['error'] ?? '').toString().trim();
      if (!mounted) return;

      await showDialog(
        context: context,
        builder: (ctx) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                IconButton(
                  tooltip: 'Chia sẻ / Lưu PDF',
                  icon: const Icon(Icons.share_rounded),
                  onPressed: () async {
                    try {
                      final dir = await getTemporaryDirectory();
                      final safeName = fileName.replaceAll(RegExp(r'[^\w.\-\u00C0-\u024F ]'), '_');
                      final f = File('${dir.path}/$safeName');
                      final cleanPdfB64 = b64.contains(',')
                          ? b64.substring(b64.indexOf(',') + 1).trim()
                          : b64.trim();
                      await f.writeAsBytes(base64Decode(cleanPdfB64));
                      await Share.shareXFiles([XFile(f.path)], text: title);
                    } catch (e) {
                      _showSnack('Lỗi chia sẻ tệp: $e', isError: true);
                    }
                  },
                ),
              ],
            ),
            body: decodedPages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        renderErr.isNotEmpty
                            ? 'Không hiển thị được trang PDF ($renderErr). Hãy dùng nút Chia sẻ ở góc trên để mở.'
                            : 'Không hiển thị được trang PDF. Hãy dùng nút Chia sẻ ở góc trên để mở.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(10),
                      itemCount: decodedPages.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, idx) {
                        return Card(
                          color: Colors.white,
                          elevation: 2,
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              Image.memory(
                                decodedPages[idx],
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) => const Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Text(
                                    'Không hiển thị được trang này.',
                                    style: TextStyle(color: Colors.black54),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Text(
                                  'Trang ${idx + 1} / ${decodedPages.length}',
                                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) Navigator.pop(context);
      _showSnack('Lỗi xem tệp: $e', isError: true);
    }
  }

  Future<void> _openCreateOrEditSheet({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final tenCtrl = TextEditingController(text: (existing?['ten'] ?? '').toString());
    final fromTimeCtrl = TextEditingController(text: (existing?['from_time'] ?? '').toString());
    final toTimeCtrl = TextEditingController(text: (existing?['to_time'] ?? '').toString());
    final lectureCtrl = TextEditingController(text: (existing?['lecture_content'] ?? '').toString());
    final fileUrlCtrl = TextEditingController(text: (existing?['file_url'] ?? '').toString());
    final descCtrl = TextEditingController(text: (existing?['description'] ?? '').toString());

    String selectedLoai = (existing?['loai_giao_an'] ??
            (_loaiGiaoAns.isNotEmpty ? _loaiGiaoAns.first['id'] : ''))
        .toString();
    String selectedTbm = (existing?['to_chuyen_mon'] ??
            (_toBoMons.isNotEmpty ? _toBoMons.first['id'] : ''))
        .toString();
    String selectedKhoi = (existing?['khoi_id'] ??
            (_khoiHocs.isNotEmpty ? _khoiHocs.first['id'] : '6'))
        .toString();
    String selectedMon = (existing?['mon_hoc_id'] ??
            (_monHocs.isNotEmpty ? _monHocs.first['id'] : '1'))
        .toString();
    final curWeek = _detectCurrentWeekNum();
    final existingWeeks = (existing?['tuan'] ?? '$curWeek').toString().split(',');
    final initTuTuan = existingWeeks.first.trim().isNotEmpty ? existingWeeks.first.trim() : '$curWeek';
    final initDenTuan = existingWeeks.last.trim().isNotEmpty ? existingWeeks.last.trim() : initTuTuan;
    final tuTuanCtrl = TextEditingController(text: initTuTuan);
    final denTuanCtrl = TextEditingController(text: initDenTuan);
    final selectedLopIds = (existing?['lop_hoc_id'] ?? '')
        .toString()
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final ppctHelper = PpctLookupController()
      ..setManualTitle(lectureCtrl.text.trim().isNotEmpty);

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final lopsForKhoi = _lopHocs.where((l) {
              final name = (l['lop_hoc'] ?? '').toString();
              return name.startsWith(selectedKhoi);
            }).toList();

            Future<PpctLookupOutcome> fetchGadtPpct() async {
              final res = await widget.onBridgeCall('MOBILE_GADT_GET_PPCT', {
                'khoi_id': selectedKhoi,
                'mon_hoc_id': selectedMon,
                'lop_hoc_ids': selectedLopIds.isNotEmpty
                    ? selectedLopIds.toList()
                    : lopsForKhoi.map((e) => (e['id'] ?? '').toString()).toList(),
                'from_time': fromTimeCtrl.text.trim(),
                'to_time': toTimeCtrl.text.trim().isEmpty
                    ? fromTimeCtrl.text.trim()
                    : toTimeCtrl.text.trim(),
              });
              return PpctLookupOutcome.fromBridge(
                res,
                apiName: 'MOBILE_GADT_GET_PPCT',
                titleKeys: const ['lectureContent', 'content', 'tenBai'],
              );
            }

            Future<void> autoFetchPpct({bool forceOverwrite = false}) async {
              if (fromTimeCtrl.text.trim().isEmpty) return;
              await ppctHelper.runNow(
                fetcher: fetchGadtPpct,
                onApplyTitle: (txt) => lectureCtrl.text = txt,
                onStateChanged: () {
                  if (ctx.mounted) setModalState(() {});
                },
                forceOverwrite: forceOverwrite,
              );
            }

            void scheduleAutoFetchPpct() {
              if (fromTimeCtrl.text.trim().isEmpty) {
                ppctHelper.cancel();
                if (ctx.mounted) setModalState(() {});
                return;
              }
              ppctHelper.schedule(
                delay: const Duration(milliseconds: 450),
                fetcher: fetchGadtPpct,
                onApplyTitle: (txt) => lectureCtrl.text = txt,
                onStateChanged: () {
                  if (ctx.mounted) setModalState(() {});
                },
              );
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 18,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isEdit ? 'Sửa thông tin giáo án' : 'Thêm giáo án nhanh',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (!isEdit)
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx, false);
                              widget.onOpenVnEduWeb();
                            },
                            icon: const Icon(Icons.upload_file_rounded, size: 17),
                            label: const Text('Up file PDF trên Web'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: tenCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên giáo án *',
                        hintText: 'VD: TIN HỌC 7',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _khoiHocs.any((k) => k['id'].toString() == selectedKhoi)
                                ? selectedKhoi
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Khối',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: _khoiHocs
                                .map((k) => DropdownMenuItem(
                                      value: k['id'].toString(),
                                      child: Text((k['khoi_hoc'] ?? k['id']).toString()),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setModalState(() {
                                selectedKhoi = v;
                                selectedLopIds.clear();
                              });
                              scheduleAutoFetchPpct();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _monHocs.any((m) => m['id'].toString() == selectedMon)
                                ? selectedMon
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Môn học',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            isExpanded: true,
                            items: _monHocs
                                .map((m) => DropdownMenuItem(
                                      value: m['id'].toString(),
                                      child: Text(
                                        (m['mon_hoc'] ?? m['id']).toString(),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setModalState(() => selectedMon = v);
                              scheduleAutoFetchPpct();
                            },
                          ),
                        ),
                      ],
                    ),
                    if (lopsForKhoi.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: lopsForKhoi.map((l) {
                          final lid = (l['id'] ?? '').toString();
                          final lname = (l['lop_hoc'] ?? lid).toString();
                          final sel = selectedLopIds.contains(lid);
                          return FilterChip(
                            label: Text(lname, style: const TextStyle(fontSize: 12)),
                            selected: sel,
                            visualDensity: VisualDensity.compact,
                            onSelected: (v) {
                              setModalState(() {
                                if (v) {
                                  selectedLopIds.add(lid);
                                } else {
                                  selectedLopIds.remove(lid);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: tuTuanCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Từ tuần',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: denTuanCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Đến tuần',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: fromTimeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Từ tiết',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (_) => scheduleAutoFetchPpct(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: toTimeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Đến tiết',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (_) => scheduleAutoFetchPpct(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: lectureCtrl,
                                maxLines: 2,
                                onChanged: (v) => ppctHelper.markManualTitle(v),
                                decoration: InputDecoration(
                                  labelText: ppctHelper.isLoading
                                      ? 'Tên bài dạy (Đang tra PPCT...)'
                                      : 'Tên bài dạy (PPCT)',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filledTonal(
                              tooltip: 'Tự lấy tên bài từ PPCT',
                              onPressed: ppctHelper.isLoading
                                  ? null
                                  : () => autoFetchPpct(forceOverwrite: true),
                              icon: ppctHelper.isLoading
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.auto_fix_high_rounded),
                            ),
                          ],
                        ),
                        if (ppctHelper.statusMessage.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              ppctHelper.statusMessage,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ppctHelper.isError
                                    ? Colors.redAccent
                                    : (ppctHelper.isLoading
                                        ? Colors.blueAccent
                                        : Colors.orange),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: fileUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Liên kết giáo án (Google Drive / URL — tuỳ chọn)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ghi chú / Mô tả',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () {
                          if (tenCtrl.text.trim().isEmpty) return;
                          Navigator.pop(ctx, true);
                        },
                        icon: const Icon(Icons.save_rounded),
                        label: Text(isEdit ? 'Lưu thay đổi' : 'Tạo giáo án'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    ppctHelper.dispose();
    if (saved != true) return;
    setState(() => _busyAction = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_SAVE_META', {
        'id': existing?['id']?.toString() ?? '',
        'ten': tenCtrl.text.trim(),
        'loai_giao_an': selectedLoai,
        'to_chuyen_mon': selectedTbm,
        'khoi_id': selectedKhoi,
        'lop_hoc_ids': selectedLopIds.toList(),
        'mon_hoc_ids': [selectedMon],
        'tu_tuan_hoc_id': tuTuanCtrl.text.trim(),
        'den_tuan_hoc_id': denTuanCtrl.text.trim().isEmpty ? tuTuanCtrl.text.trim() : denTuanCtrl.text.trim(),
        'from_time': fromTimeCtrl.text.trim(),
        'to_time': toTimeCtrl.text.trim().isEmpty
            ? fromTimeCtrl.text.trim()
            : toTimeCtrl.text.trim(),
        'lecture_content': lectureCtrl.text.trim(),
        'file_url': fileUrlCtrl.text.trim(),
        'file_name': (existing?['file_name'] ?? '').toString(),
        'description': descCtrl.text.trim(),
      });
      if (res['ok'] == true) {
        _showSnack(isEdit ? 'Đã cập nhật giáo án!' : 'Đã tạo giáo án mới!');
        await AutoActivityLogService.log(
          category: 'giaoan',
          title: isEdit ? 'Cập nhật giáo án "${tenCtrl.text.trim()}"' : 'Tạo giáo án "${tenCtrl.text.trim()}"',
        );
        await _loadMyItems();
      } else {
        _showSnack((res['error'] ?? res['msg'] ?? 'Lưu giáo án thất bại.').toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _syncGiaoAnSummaryToNotifications() async {
    try {
      int unsignedGv = 0;
      int rejected = 0;
      int draft = 0;
      final unsignedNames = <String>[];
      for (final it in _myItems) {
        final st = (it['status'] ?? '').toString();
        final fileName = (it['file_name'] ?? '').toString().trim();
        final gvSigned = (it['ks_status_gv'] ?? '0').toString() == '2';
        final ten = (it['ten_bai'] ?? it['ten'] ?? it['tieu_de'] ?? '').toString().trim();
        if (!gvSigned && fileName.isNotEmpty) {
          unsignedGv++;
          if (ten.isNotEmpty && unsignedNames.length < 6) unsignedNames.add(ten);
        }
        if (st == '2' || st == '6') rejected++;
        if (st == '4') draft++;
      }
      final curWeek = _detectCurrentWeekNum();
      final missingCur = (_settings.autoCheckMissingWeek && curWeek > 0)
          ? _findMissingSubjectsForWeek(curWeek)
          : <String>[];
      await OfflineCacheService(ExtensionStorageService()).saveGiaoAnSummary(
        unsignedGvCount: unsignedGv,
        pendingReviewCount: widget.dashboardData.giaoAnPendingReviewCount,
        rejectedCount: rejected,
        draftCount: draft,
        unsignedGvNames: unsignedNames,
        pendingReviewNames: widget.dashboardData.giaoAnPendingReviewNames,
        missingWeekNum: missingCur.isNotEmpty ? curWeek : 0,
        missingSubjects: missingCur,
      );
    } catch (_) {}
  }

  Future<void> _syncUploadReminderSchedule({bool logAction = false}) async {
    final curWeek = _detectCurrentWeekNum();
    final nextWeek = curWeek > 0 ? curWeek + 1 : 0;
    final missingNext =
        nextWeek > 0 ? _findMissingSubjectsForWeek(nextWeek) : <String>[];
    await GiaoAnSettings.rescheduleUploadReminder(
      _settings,
      missingNextWeek: missingNext,
      nextWeekNum: nextWeek,
      hasCheckedStatus: _myItems.isNotEmpty || widget.dashboardData.lessons.isNotEmpty,
      logAction: logAction,
    );
  }

  Future<void> _testUploadReminderNow() async {
    final curWeek = _detectCurrentWeekNum();
    final nextWeek = curWeek > 0 ? curWeek + 1 : 0;
    final missingNext =
        nextWeek > 0 ? _findMissingSubjectsForWeek(nextWeek) : <String>[];
    final hasMissing = nextWeek > 0 && missingNext.isNotEmpty;
    await BackgroundPermissionService.instance.scheduleNativeLessonAlarm(
      id: GiaoAnSettings.maxUploadAlarmId,
      triggerAt: DateTime.now().add(const Duration(seconds: 3)),
      title: hasMissing
          ? '📚 Nhắc nộp Giáo án Tuần $nextWeek'
          : '📚 Nhắc nộp Giáo án tuần mới',
      body: hasMissing
          ? 'Còn thiếu ${missingNext.length} giáo án (${missingNext.join(', ')}).'
          : 'Đến giờ kiểm tra và tải lên giáo án tuần tới trên vnEdu.',
      voiceText: hasMissing
          ? 'Nhắc nhở nộp giáo án tuần $nextWeek. Hiện còn thiếu ${missingNext.length} giáo án chưa tải lên.'
          : 'Đến giờ kiểm tra và tải lên giáo án tuần tới trên vi en e du.',
      alertMode: _settings.uploadReminderAlertMode,
      volumePercent: 95,
      showNotification: true,
      autoDismiss: !_settings.uploadReminderRequireAck,
      repeatIntervalMinutes: 0,
      repeatMaxCount: 0,
      requireAck: _settings.uploadReminderRequireAck,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('🔔 Sẽ phát nhắc thử sau 3 giây...')),
      );
    }
  }

  String _stripAccentsLower(String s) {
    var out = s.toLowerCase();
    const map = {
      'à': 'a', 'á': 'a', 'ả': 'a', 'ã': 'a', 'ạ': 'a',
      'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a',
      'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a',
      'è': 'e', 'é': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ẹ': 'e',
      'ê': 'e', 'ề': 'e', 'ế': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
      'ì': 'i', 'í': 'i', 'ỉ': 'i', 'ĩ': 'i', 'ị': 'i',
      'ò': 'o', 'ó': 'o', 'ỏ': 'o', 'õ': 'o', 'ọ': 'o',
      'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o',
      'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o',
      'ù': 'u', 'ú': 'u', 'ủ': 'u', 'ũ': 'u', 'ụ': 'u',
      'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u',
      'ỳ': 'y', 'ý': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ỵ': 'y',
      'đ': 'd',
    };
    map.forEach((k, v) => out = out.replaceAll(k, v));
    return out;
  }

  String _normSimple(String s) {
    return _stripAccentsLower(s).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  /// Trích xuất khoảng tiết an toàn (chấp nhận biến thể/sai sót nhỏ nhưng không nhận nhầm):
  /// Hỗ trợ: "Tiết 3+4", "Tiết 3 + 4", "Tiết 8 (KT)", "TIẾT 25-27 (KT)", "Tiết 12,13", "T15-16", "PPCT 8".
  /// Trả về (range, isAmbiguous). Nếu có >= 2 cụm tiết mâu thuẫn nhau sẽ đánh dấu ambiguous để tránh nộp nhầm.
  ((int, int)?, bool) _extractPeriodRangeStrict(String rawText) {
    final clean = _stripAccentsLower(rawText);
    // 1. Ưu tiên nhận diện từ khóa rõ ràng: tiet / tiet so / ppct
    final explicitMatches = RegExp(
      r'(?:^|[\s_\-/(\[,.;:])(?:tiet|ppct)(?:\s*so)?[\s.:_-]*0*(\d{1,3})(?:\s*(?:[-–—+&,]|\bden\b|\bva\b|\btoi\b)\s*0*(\d{1,3}))*(?=$|[\s_\-/)\],.;:(])',
    ).allMatches(clean).toList();

    List<RegExpMatch> targetMatches = explicitMatches;
    // 2. Nếu không có "tiết/ppct", mới xét dạng viết tắt "T8", "T3+4", "T25-27"
    // Chặn tuyệt đối "thứ 2..7" hoặc "t7a" (tên lớp) hoặc chữ cái dính liền phía sau
    if (targetMatches.isEmpty) {
      targetMatches = RegExp(
        r'(?:^|[\s_\-/(\[,.;:])t[\s.:_-]*0*(\d{1,3})(?:\s*(?:[-–—+&,]|\bden\b|\bva\b|\btoi\b)\s*0*(\d{1,3}))*(?=$|[\s_\-/)\],.;:(])',
      ).allMatches(clean).where((m) {
        final before = clean.substring(0, m.start);
        if (RegExp(r'\bthu\s*$').hasMatch(before)) return false;
        return true;
      }).toList();
    }

    if (targetMatches.isEmpty) return (null, false);

    final ranges = <(int, int)>[];
    for (final m in targetMatches) {
      final matchedStr = m.group(0) ?? '';
      final nums = RegExp(r'\d{1,3}')
          .allMatches(matchedStr)
          .map((x) => int.tryParse(x.group(0) ?? '') ?? 0)
          .where((n) => n >= 1 && n <= 250)
          .toList();
      if (nums.isEmpty) continue;
      nums.sort();
      final a = nums.first;
      final b = nums.last;
      // Một bài giáo án hợp lệ tối đa kéo dài 12 tiết liên tiếp (chặn nối nhầm năm/số khác)
      if (b - a > 12) return (null, true);
      final r = (a, b);
      if (!ranges.contains(r)) ranges.add(r);
    }
    if (ranges.isEmpty) return (null, false);
    if (ranges.length > 1) return (null, true);
    return (ranges.first, false);
  }

  (int, int)? _extractPeriodRange(String rawText) {
    final res = _extractPeriodRangeStrict(rawText);
    return res.$2 ? null : res.$1;
  }

  /// Trích xuất khoảng tuần an toàn: "Tuần 15", "Tuần 15-16", "Tuần 15+16", "W15"
  ((int, int)?, bool) _extractWeekRangeStrict(String rawText) {
    final clean = _stripAccentsLower(rawText);
    final matches = RegExp(
      r'(?:^|[\s_\-/(\[,.;:])(?:tuan|w)[\s.:_-]*0*(\d{1,2})(?:\s*(?:[-–—+&,]|\bden\b|\bva\b|\btoi\b)\s*0*(\d{1,2}))?(?=$|[\s_\-/)\],.;:(])',
    ).allMatches(clean).toList();
    if (matches.isEmpty) return (null, false);
    final ranges = <(int, int)>[];
    for (final m in matches) {
      final a = int.tryParse(m.group(1) ?? '') ?? 0;
      if (a < 1 || a > 40) continue;
      final b = m.group(2) != null
          ? (int.tryParse(m.group(2) ?? '') ?? a)
          : a;
      if (b < a || b > 40 || (b - a) > 8) return (null, true);
      final r = (a, b);
      if (!ranges.contains(r)) ranges.add(r);
    }
    if (ranges.isEmpty) return (null, false);
    if (ranges.length > 1) return (null, true);
    return (ranges.first, false);
  }

  (int, int)? _extractWeekRange(String rawText) {
    final res = _extractWeekRangeStrict(rawText);
    return res.$2 ? null : res.$1;
  }

  static const Map<String, List<String>> _subjectAliasMap = {
    'tin': ['tin hoc', 'tinhoc', 'tin'],
    'toan': ['toan hoc', 'toan', 'dai so', 'hinh hoc'],
    'ngu van': ['ngu van', 'nguvan', 'van hoc', 'van'],
    'tieng anh': ['tieng anh', 'tienganh', 'anh van', 'english', 't anh', 'ta'],
    'khoa hoc tu nhien': [
      'khtn', 'kh tu nhien', 'khoa hoc tu nhien',
      'vat li', 'vat ly', 'hoa hoc', 'sinh hoc',
    ],
    'lich su': [
      'lsdl', 'ls dl', 'ls va dl', 'su dia', 'su va dia',
      'lich su va dia li', 'lich su va dia ly',
      'lich su dia li', 'lich su dia ly',
      'lich su', 'dia li', 'dia ly',
    ],
    'giao duc cong dan': ['gdcd', 'cong dan', 'giao duc cong dan'],
    'cong nghe': ['cong nghe', 'congnghe', 'cn'],
    'giao duc the chat': ['gdtc', 'the duc', 'giao duc the chat'],
    'am nhac': ['am nhac', 'amnhac', 'a nhac', 'nhac'],
    'mi thuat': ['mi thuat', 'my thuat', 'mithuat', 'mythuat', 'mt'],
    'nghe thuat': ['nghe thuat'],
    'hoat dong trai nghiem': [
      'hdtn hn', 'hdtnhn', 'hdtn', 'tn hn', 'tnhn',
      'trai nghiem huong nghiep', 'trai nghiem', 'huong nghiep',
    ],
    'giao duc dia phuong': ['gddp', 'gd dia phuong', 'dia phuong', 'giao duc dia phuong'],
  };

  /// Kiểm tra tên môn có khớp nghiêm ngặt trên ranh giới từ (tránh khớp nhầm chuỗi con).
  /// Trả về độ dài khớp tốt nhất (0 nếu không khớp).
  int _subjectMatchScore(String monName, String normText) {
    final mNorm = _normSimple(monName);
    if (mNorm.isEmpty || normText.isEmpty) return 0;
    int best = 0;

    bool hasBoundaryMatch(String phrase) {
      final p = phrase.trim();
      if (p.isEmpty) return false;
      // Với mã viết tắt ngắn <= 2 ký tự (ta, cn, mt), yêu cầu đứng độc lập hoặc dính ngay trước số khối (VD: cn7, ta9)
      if (p.length <= 2) {
        return RegExp('(^|\\s)$p(?=(\\s|\$|[1-9](?:\\s|\$|[a-z])))').hasMatch(normText);
      }
      return RegExp('(^|\\s)$p(?=(\\s|\$|[0-9]))').hasMatch(normText);
    }

    if (hasBoundaryMatch(mNorm)) {
      best = mNorm.length + 20;
    }

    for (final entry in _subjectAliasMap.entries) {
      final keyHit = mNorm.contains(entry.key) ||
          entry.key.contains(mNorm) ||
          entry.value.any((a) => a.length >= 4 && mNorm.contains(a));
      if (!keyHit) continue;
      for (final alias in entry.value) {
        if (hasBoundaryMatch(alias)) {
          final sc = alias.length + 10;
          if (sc > best) best = sc;
        }
      }
    }
    return best;
  }

  /// Xác định duy nhất 1 môn từ danh sách `_monHocs`.
  /// Trả về (matchedMonMap, isAmbiguous). Nếu khớp >= 2 môn khác nhau cùng mức ưu tiên sẽ báo ambiguous.
  (Map<String, dynamic>?, bool) _resolveSubjectStrict(String rawText) {
    final normText = _normSimple(rawText);
    final scored = <(Map<String, dynamic>, int)>[];
    for (final m in _monHocs) {
      final mName = (m['mon_hoc'] ?? '').toString();
      final sc = _subjectMatchScore(mName, normText);
      if (sc > 0) scored.add((m, sc));
    }
    if (scored.isEmpty) return (null, false);
    if (scored.length == 1) return (scored.first.$1, false);
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    // Chỉ chọn khi môn đứng đầu rõ ràng cụ thể hơn hẳn (ví dụ tên đầy đủ khớp thay vì chỉ từ khóa chung)
    final top = scored.first;
    final second = scored[1];
    final topName = _normSimple((top.$1['mon_hoc'] ?? '').toString());
    final secName = _normSimple((second.$1['mon_hoc'] ?? '').toString());
    if (topName.contains(secName) && top.$2 > second.$2) {
      return (top.$1, false);
    }
    return (null, true);
  }

  /// Loại bỏ các cụm số gây nhiễu (tiết, tuần, bài, chủ đề, chương, học kỳ, năm học, công văn)
  /// TRƯỚC khi dò Khối/Lớp để tuyệt đối không nhận nhầm số tiết/tuần thành Khối.
  String _stripNonGradeNumbers(String rawText) {
    var clean = _stripAccentsLower(rawText);
    // Bỏ phần mở rộng file
    clean = clean.replaceFirst(RegExp(r'\.[a-z0-9]{2,5}$'), '');
    // Bỏ cụm Tiết / PPCT / T<số>
    clean = clean.replaceAll(
      RegExp(r'(?:^|[\s_\-/(\[,.;:])(?:tiet|ppct)(?:\s*so)?[\s.:_-]*0*\d{1,3}(?:\s*(?:[-–—+&,]|\bden\b|\bva\b|\btoi\b)\s*0*\d{1,3})*'),
      ' ',
    );
    clean = clean.replaceAll(
      RegExp(r'(?:^|[\s_\-/(\[,.;:])t[\s.:_-]*0*\d{1,3}(?:\s*(?:[-–—+&,]|\bden\b|\bva\b|\btoi\b)\s*0*\d{1,3})*(?=$|[\s_\-/)\],.;:(])'),
      ' ',
    );
    // Bỏ cụm Tuần / W<số>
    clean = clean.replaceAll(
      RegExp(r'(?:^|[\s_\-/(\[,.;:])(?:tuan|w)[\s.:_-]*0*\d{1,2}(?:\s*(?:[-–—+&,]|\bden\b|\bva\b|\btoi\b)\s*0*\d{1,2})*'),
      ' ',
    );
    // Bỏ Bài, Chủ đề, Chương, Phần, Học kỳ, Năm học, Thứ, Công văn 5512
    clean = clean.replaceAll(
      RegExp(r'(?:^|[\s_\-/(\[,.;:])(?:bai|chu\s*de|chuong|phan|hk|hoc\s*ki|hoc\s*ky|thu|cv|cong\s*van|nam\s*hoc|nam)[\s.:_-]*\d{1,4}(?:\s*[-–—+&]\s*\d{1,4})*'),
      ' ',
    );
    clean = clean.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b|\b5512\b'), ' ');
    return clean;
  }

  /// Trích xuất Khối & Lớp cụ thể một cách nghiêm ngặt (không nhận nhầm số tiết/tuần/bài thành Khối).
  /// Trả về (khoiId, explicitLopIds, isAmbiguous).
  (String?, Set<String>, bool) _extractGradeAndClassesStrict(String rawText) {
    final cleaned = _stripNonGradeNumbers(rawText);
    final norm = _normSimple(cleaned);
    final validKhois = _khoiHocs.map((k) => k['id'].toString()).toSet();

    // 1. Tìm tên lớp cụ thể khớp với danh sách `_lopHocs` (VD: "9A", "7A1", "8B")
    final explicitLopIds = <String>{};
    final explicitGrades = <String>{};
    for (final l in _lopHocs) {
      final lName = _normSimple((l['lop_hoc'] ?? '').toString());
      final lId = (l['id'] ?? '').toString();
      if (lName.length < 2 || lId.isEmpty) continue;
      // Tên lớp thường có dạng số + chữ (VD: 9a, 7a1, 8b)
      if (!RegExp(r'^([1-9]|1[0-2])[a-z]').hasMatch(lName)) continue;
      if (RegExp('(^|\\s)(?:lop\\s*)?$lName(\\s|\$)').hasMatch(norm)) {
        explicitLopIds.add(lId);
        final gm = RegExp(r'^([1-9]|1[0-2])').firstMatch(lName);
        if (gm != null) explicitGrades.add(gm.group(1)!);
      }
    }
    if (explicitGrades.length > 1) return (null, {}, true);
    if (explicitGrades.length == 1) {
      final g = explicitGrades.first;
      if (validKhois.isEmpty || validKhois.contains(g)) {
        return (g, explicitLopIds, false);
      }
    }

    // 2. Tìm Khối gắn sau từ khóa môn/khối/lớp (VD: "Tin học 9", "HĐTN,HN 7", "K8", "Khối 6", "Tin9")
    final foundGrades = <String>{};
    final ctxMatches = RegExp(
      r'(?:^|\s)(?:khoi|lop|k|tin|tinhoc|hoc|toan|van|nguvan|anh|tienganh|ta|khtn|nhien|lsdl|dl|dia|su|gdcd|dan|cn|nghe|congnghe|hdtn|hdtnhn|hn|tnhn|nghiep|nghiem|gddp|phuong|nhac|amnhac|mt|thuat|gdtc|chat|duc|ga)\s*([1-9]|1[0-2])(?=\s|$|[a-z])',
    ).allMatches(norm);
    for (final m in ctxMatches) {
      final g = m.group(1)!;
      if (validKhois.isEmpty || validKhois.contains(g)) foundGrades.add(g);
    }

    // 3. Kiểm tra thêm số đứng độc lập trong phần đã lọc sạch tiết/tuần/bài (để bắt cả trường hợp ghi lẫn 2 khối)
    for (final m in RegExp(r'(?:^|\s)([1-9]|1[0-2])(?=\s|$)').allMatches(norm)) {
      final g = m.group(1)!;
      if (validKhois.isEmpty || validKhois.contains(g)) foundGrades.add(g);
    }

    if (foundGrades.isEmpty) return (null, {}, false);
    if (foundGrades.length > 1) return (null, {}, true);
    return (foundGrades.first, {}, false);
  }

  _AutoUploadDraft _parseFileToDraft(Map<String, dynamic> fileMap) {
    final name = (fileMap['name'] ?? 'giao_an.pdf').toString();
    final baseName = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final warnings = <String>[];

    final lastExisting = _myItems.isNotEmpty ? _myItems.first : null;
    final defaultLoai = (lastExisting?['loai_giao_an'] ??
            (_loaiGiaoAns.isNotEmpty ? _loaiGiaoAns.first['id'] : ''))
        .toString();
    final defaultTbm = (lastExisting?['to_chuyen_mon'] ??
            (_toBoMons.isNotEmpty ? _toBoMons.first['id'] : ''))
        .toString();

    // 1. Match subject (strict, zero false positive)
    String monId = (lastExisting?['mon_hoc_id'] ??
            (_monHocs.isNotEmpty ? _monHocs.first['id'] : '1'))
        .toString();
    String matchedMonName = '';
    final (matchedMon, monAmbiguous) = _resolveSubjectStrict(baseName);
    if (matchedMon != null) {
      monId = matchedMon['id'].toString();
      matchedMonName = (matchedMon['mon_hoc'] ?? '').toString();
    } else if (monAmbiguous) {
      warnings.add('Tên tệp khớp nhiều môn cùng lúc — vui lòng chọn lại Môn');
    } else {
      warnings.add('Không thấy rõ tên Môn trong tên tệp — vui lòng kiểm tra Môn');
    }

    // 2. Match grade & specific classes (strict, ignores period/week/lesson numbers)
    String khoiId = (lastExisting?['khoi_id'] ??
            (_khoiHocs.isNotEmpty ? _khoiHocs.first['id'] : '6'))
        .toString();
    final (detectedGrade, explicitLopIds, gradeAmbiguous) =
        _extractGradeAndClassesStrict(baseName);
    if (detectedGrade != null &&
        _khoiHocs.any((k) => k['id'].toString() == detectedGrade)) {
      khoiId = detectedGrade;
    } else if (gradeAmbiguous) {
      warnings.add('Tên tệp có nhiều số Khối/Lớp khác nhau — vui lòng kiểm tra Khối');
    } else {
      warnings.add('Không thấy rõ Khối/Lớp trong tên tệp — vui lòng kiểm tra Khối');
    }

    // 3. Auto-select matching classes (prefer explicit classes like 9A if stated)
    final lopIds = explicitLopIds.isNotEmpty
        ? explicitLopIds
        : _lopHocs
            .where((l) => (l['lop_hoc'] ?? '').toString().startsWith(khoiId))
            .map((l) => (l['id'] ?? '').toString())
            .where((id) => id.isNotEmpty)
            .toSet();

    // 4. Detect week (tuTuan - denTuan)
    final curWeek = _detectCurrentWeekNum();
    int tuTuan = curWeek > 0 ? curWeek + 1 : 1;
    int denTuan = tuTuan;
    final (weekRange, _) = _extractWeekRangeStrict(baseName);
    if (weekRange != null) {
      tuTuan = weekRange.$1;
      denTuan = weekRange.$2;
    }

    // 5. Detect periods (fromTime - toTime) strictly
    int fromTime = 1;
    int toTime = 1;
    final (periodRange, periodAmbiguous) = _extractPeriodRangeStrict(baseName);
    if (periodRange != null) {
      fromTime = periodRange.$1;
      toTime = periodRange.$2;
    } else {
      if (periodAmbiguous) {
        warnings.add('Tên tệp có nhiều cụm Tiết mâu thuẫn — vui lòng kiểm tra số Tiết');
      } else {
        warnings.add('Không thấy số Tiết trong tên tệp — tạm điền tiết kế tiếp');
      }
      int maxPrev = 0;
      for (final it in _myItems) {
        if (it['khoi_id']?.toString() == khoiId &&
            it['mon_hoc_id']?.toString() == monId) {
          final tEnd =
              int.tryParse((it['to_time'] ?? it['from_time'] ?? '0').toString()) ?? 0;
          if (tEnd > maxPrev) maxPrev = tEnd;
        }
      }
      if (maxPrev > 0) {
        fromTime = maxPrev + 1;
        toTime = maxPrev + 1;
      } else {
        fromTime = tuTuan;
        toTime = tuTuan;
      }
    }

    final fallbackMonList = _monHocs
        .where((m) => m['id'].toString() == monId)
        .map((m) => (m['mon_hoc'] ?? '').toString())
        .toList();
    final monLabel = matchedMonName.isNotEmpty
        ? matchedMonName
        : (fallbackMonList.isNotEmpty ? fallbackMonList.first : baseName);
    final hasKtTag = RegExp(r'\(\s*kt\s*\)|\bkiem\s*tra\b').hasMatch(_stripAccentsLower(baseName));
    final ten = monLabel.isNotEmpty
        ? '${monLabel.toUpperCase()} $khoiId${hasKtTag ? ' (KT)' : ''}'
        : baseName;

    return _AutoUploadDraft(
      fileName: name,
      mimeType: (fileMap['mimeType'] ?? 'application/octet-stream').toString(),
      sizeBytes: (fileMap['size'] as num?)?.toInt() ?? 0,
      base64Data: (fileMap['base64'] ?? '').toString(),
      ten: ten,
      loaiId: defaultLoai,
      tbmId: defaultTbm,
      khoiId: khoiId,
      monId: monId,
      lopIds: lopIds,
      tuTuan: tuTuan,
      denTuan: denTuan,
      fromTime: fromTime,
      toTime: toTime,
      warnings: warnings,
    );
  }

  Future<void> _runSilentFolderAutoUpload({bool manual = false}) async {
    if (_silentAutoUploadRunning) return;
    if (!_settings.hasAnyAutoUploadFolder) {
      if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Vui lòng chọn thư mục giáo án (theo môn/lớp hoặc thư mục chung) trước!')),
        );
      }
      return;
    }
    _silentAutoUploadRunning = true;
    try {
      final curWeek = _detectCurrentWeekNum();
      if (curWeek <= 0) return;

      final targetWeeks = <int>[];
      if (_settings.autoUploadTarget == 'current' || _settings.autoUploadTarget == 'both') {
        targetWeeks.add(curWeek);
      }
      if (_settings.autoUploadTarget == 'next' || _settings.autoUploadTarget == 'both') {
        targetWeeks.add(curWeek + 1);
      }

      // Collect missing (monId, monName, khoiId, weekNum) slots
      final missingSlots = <Map<String, dynamic>>[];
      for (final wk in targetWeeks) {
        final missingLabels = _findMissingSubjectsForWeek(wk);
        for (final label in missingLabels) {
          final gradeM = RegExp(r'(\d{1,2})\s*$').firstMatch(label.trim());
          final khoiId = gradeM?.group(1) ?? '';
          if (khoiId.isEmpty) continue;
          final monRaw = label.substring(0, gradeM!.start).replaceAll(RegExp(r'[-–•K]+$'), '').trim();
          final monNorm = _normSimple(monRaw);
          String monId = '';
          String monName = monRaw;
          for (final m in _monHocs) {
            final mn = (m['mon_hoc'] ?? '').toString();
            final mnNorm = _normSimple(mn);
            if (mnNorm == monNorm || mnNorm.contains(monNorm) || monNorm.contains(mnNorm)) {
              monId = m['id'].toString();
              monName = mn;
              break;
            }
          }
          if (monId.isEmpty) continue;

          // Determine next period number for this (monId, khoiId)
          int maxPrev = 0;
          for (final it in _myItems) {
            if (it['khoi_id']?.toString() == khoiId &&
                it['mon_hoc_id']?.toString() == monId) {
              final tEnd = int.tryParse((it['to_time'] ?? it['from_time'] ?? '0').toString()) ?? 0;
              if (tEnd > maxPrev) maxPrev = tEnd;
            }
          }
          final periodNum = maxPrev > 0 ? maxPrev + 1 : wk;
          missingSlots.add({
            'week': wk,
            'monId': monId,
            'monName': monName,
            'khoiId': khoiId,
            'period': periodNum,
          });
        }
      }

      if (missingSlots.isEmpty) {
        if (manual && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('✅ Giáo án các tuần đã chọn đều đã nộp đủ!')),
          );
        }
        return;
      }

      // Cache danh sách tệp Word đã quét theo từng treeUri để không quét lặp
      final folderCache = <String, List<Map<String, dynamic>>>{};
      Future<List<Map<String, dynamic>>> getWordFilesInFolder(String treeUri) async {
        if (treeUri.isEmpty) return const [];
        if (folderCache.containsKey(treeUri)) return folderCache[treeUri]!;
        final scanRes = await BackgroundPermissionService.instance.scanGiaoAnFolder(treeUri);
        if (scanRes['ok'] != true) {
          folderCache[treeUri] = const [];
          return const [];
        }
        final raw = (scanRes['files'] is List)
            ? (scanRes['files'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .where((f) {
                  final fn = (f['name'] ?? '').toString();
                  final ext = fn.contains('.') ? fn.split('.').last.toLowerCase() : '';
                  return !fn.startsWith('~\$') && (ext == 'docx' || ext == 'doc');
                })
                .toList()
            : <Map<String, dynamic>>[];
        folderCache[treeUri] = raw;
        return raw;
      }

      final lastExisting = _myItems.isNotEmpty ? _myItems.first : null;
      final defaultLoai = (lastExisting?['loai_giao_an'] ??
              (_loaiGiaoAns.isNotEmpty ? _loaiGiaoAns.first['id'] : ''))
          .toString();
      final defaultTbm = (lastExisting?['to_chuyen_mon'] ??
              (_toBoMons.isNotEmpty ? _toBoMons.first['id'] : ''))
          .toString();

      int uploadedCount = 0;
      final uploadedSummary = <String>[];
      final skippedWarnings = <String>[];
      final createdIds = <String>[];
      final usedUris = <String>{};

      Future<void> matchAndUploadForTarget({
        required int wk,
        required String monId,
        required String monName,
        required String khoiId,
        required int period,
        required List<Map<String, dynamic>> files,
        required bool isDedicatedFolder,
        List<String> fixedLopIds = const [],
        String ruleTag = '',
      }) async {
        final candidates = <Map<String, dynamic>>[];
        for (final f in files) {
          final uri = (f['uri'] ?? '').toString();
          if (uri.isEmpty || usedUris.contains(uri)) continue;
          final fName = (f['name'] ?? '').toString();
          final rawRel = (f['relativePath'] ?? fName).toString();

          final (resolvedMon, monAmbig) = _resolveSubjectStrict(rawRel);
          final (resolvedGrade, explicitLops, gradeAmbig) =
              _extractGradeAndClassesStrict(rawRel);

          if (isDedicatedFolder) {
            // Thư mục đã gán cố định Môn + Khối + Lớp -> chỉ cần khớp số Tiết (hoặc Tuần)
            // Nhưng vẫn chặn nếu trong thư mục có tệp ghi rõ Môn KHÁC hoặc Khối KHÁC để tránh để nhầm thư mục!
            if (monAmbig) continue;
            if (resolvedMon != null && resolvedMon['id'].toString() != monId) continue;
            if (gradeAmbig) continue;
            if (resolvedGrade != null && resolvedGrade != khoiId) continue;
          } else {
            // Thư mục chung -> bắt buộc xác định DUY NHẤT cả Môn và Khối
            if (monAmbig || resolvedMon == null) continue;
            if (resolvedMon['id'].toString() != monId) continue;
            if (gradeAmbig || resolvedGrade == null || resolvedGrade != khoiId) continue;
          }

          final (pRange, pAmbig) = _extractPeriodRangeStrict(rawRel);
          final (wRange, wAmbig) = _extractWeekRangeStrict(rawRel);
          if (pAmbig) continue;

          int matchedFrom = period;
          int matchedTo = period;
          int priority = 0;
          if (pRange != null) {
            if (period < pRange.$1 || period > pRange.$2) continue;
            matchedFrom = pRange.$1;
            matchedTo = pRange.$2;
            priority = 2;
          } else if (!wAmbig && wRange != null && wk >= wRange.$1 && wk <= wRange.$2) {
            priority = 1;
          } else {
            continue;
          }

          candidates.add({
            'file': f,
            'fromTime': matchedFrom,
            'toTime': matchedTo,
            'explicitLops': explicitLops,
            'priority': priority,
          });
        }

        if (candidates.isEmpty) return;

        final maxPrio = candidates.map((c) => c['priority'] as int).reduce((a, b) => a > b ? a : b);
        var topCandidates = candidates.where((c) => c['priority'] == maxPrio).toList();

        if (topCandidates.length > 1) {
          final distinctBases = topCandidates
              .map((c) => ((c['file'] as Map)['name'] ?? '')
                  .toString()
                  .replaceFirst(RegExp(r'\.[^.]+$'), '')
                  .trim()
                  .toLowerCase())
              .toSet();
          if (distinctBases.length > 1) {
            skippedWarnings.add('$monName $khoiId${ruleTag.isNotEmpty ? ' ($ruleTag)' : ''} Tiết $period (trùng ${topCandidates.length} tệp)');
            return;
          }
          topCandidates.sort((a, b) {
            final extA = ((a['file'] as Map)['name'] ?? '').toString().split('.').last.toLowerCase();
            final extB = ((b['file'] as Map)['name'] ?? '').toString().split('.').last.toLowerCase();
            return (extB == 'docx' ? 1 : 0).compareTo(extA == 'docx' ? 1 : 0);
          });
        }

        final chosen = topCandidates.first;
        final bestFile = chosen['file'] as Map<String, dynamic>;
        final matchedFromTime = chosen['fromTime'] as int;
        final matchedToTime = chosen['toTime'] as int;
        final explicitLops = chosen['explicitLops'] as Set<String>;

        final fileUri = (bestFile['uri'] ?? '').toString();
        final fileName = (bestFile['name'] ?? 'giao_an.docx').toString();
        final fileMime = (bestFile['mimeType'] ?? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document').toString();
        final hasKtTag = RegExp(r'\(\s*kt\s*\)|\bkiem\s*tra\b').hasMatch(_stripAccentsLower(fileName));

        final readRes = await BackgroundPermissionService.instance
            .readDocumentUriBase64(fileUri);
        if (readRes['ok'] != true) return;
        final b64 = (readRes['base64'] ?? '').toString();
        if (b64.isEmpty) return;

        final lopIds = fixedLopIds.isNotEmpty
            ? fixedLopIds
            : (explicitLops.isNotEmpty
                ? explicitLops.toList()
                : _lopHocs
                    .where((l) => (l['lop_hoc'] ?? '').toString().startsWith(khoiId))
                    .map((l) => (l['id'] ?? '').toString())
                    .where((id) => id.isNotEmpty)
                    .toList());

        String lectureContent = '';
        if (_settings.autoFillPpct) {
          try {
            final ppctRes = await widget.onBridgeCall('MOBILE_GADT_GET_PPCT', {
              'khoi_id': khoiId,
              'mon_hoc_id': monId,
              'lop_hoc_ids': lopIds,
              'from_time': matchedFromTime.toString(),
              'to_time': matchedToTime.toString(),
            });
            if (ppctRes['ok'] == true) {
              lectureContent = (ppctRes['content'] ?? ppctRes['lectureContent'] ?? '').toString().trim();
            }
          } catch (e) {
            debugPrint('[MOBILE_GADT_GET_PPCT] Lỗi tra PPCT nền: $e');
          }
        }

        final upRes = await widget.onBridgeCall('MOBILE_GADT_UPLOAD_FILE', {
          'ten': '${monName.toUpperCase()} $khoiId${hasKtTag ? ' (KT)' : ''}',
          'loai_giao_an': defaultLoai,
          'to_chuyen_mon': defaultTbm,
          'khoi_id': khoiId,
          'lop_hoc_ids': lopIds,
          'mon_hoc_ids': [monId],
          'phan_mon_id': '0',
          'tu_tuan_hoc_id': wk.toString(),
          'den_tuan_hoc_id': wk.toString(),
          'from_time': matchedFromTime.toString(),
          'to_time': matchedToTime.toString(),
          'chuong_trinh': 'Cơ bản',
          'lecture_content': lectureContent,
          'to_pdf': true,
          'nen_pdf': true,
          'file_name': fileName,
          'file_mime': fileMime,
          'file_base64': b64,
        });

        if (upRes['ok'] == true) {
          usedUris.add(fileUri);
          uploadedCount++;
          final tietLbl = matchedFromTime == matchedToTime
              ? 'Tiết $matchedFromTime'
              : 'Tiết $matchedFromTime-$matchedToTime';
          uploadedSummary.add('$monName $khoiId${ruleTag.isNotEmpty ? ' ($ruleTag)' : ''} • T$wk - $tietLbl');
          final cid = (upRes['id'] ?? '').toString();
          if (cid.isNotEmpty) createdIds.add(cid);
        }
      }

      for (final slot in missingSlots) {
        final wk = slot['week'] as int;
        final monId = slot['monId'] as String;
        final monName = slot['monName'] as String;
        final khoiId = slot['khoiId'] as String;
        final period = slot['period'] as int;

        // Ưu tiên 1: Thư mục riêng theo Môn - Khối - Lớp
        final matchingRules = _settings.folderRules
            .where((r) => r.monId == monId && r.khoiId == khoiId && r.folderUri.isNotEmpty)
            .toList();
        if (matchingRules.isNotEmpty) {
          for (final rule in matchingRules) {
            final ruleFiles = await getWordFilesInFolder(rule.folderUri);
            if (ruleFiles.isEmpty) continue;
            await matchAndUploadForTarget(
              wk: wk,
              monId: monId,
              monName: monName,
              khoiId: khoiId,
              period: period,
              files: ruleFiles,
              isDedicatedFolder: true,
              fixedLopIds: rule.lopIds,
              ruleTag: rule.lopNames.isNotEmpty ? rule.lopNames.join(',') : '',
            );
          }
        } else if (_settings.autoUploadFolderUri.isNotEmpty) {
          // Ưu tiên 2: Thư mục chung (dự phòng)
          final rootFiles = await getWordFilesInFolder(_settings.autoUploadFolderUri);
          if (rootFiles.isNotEmpty) {
            await matchAndUploadForTarget(
              wk: wk,
              monId: monId,
              monName: monName,
              khoiId: khoiId,
              period: period,
              files: rootFiles,
              isDedicatedFolder: false,
            );
          }
        }
      }

      if (_settings.autoUploadAutoSubmit && createdIds.isNotEmpty) {
        try {
          final subRes = await widget.onBridgeCall('MOBILE_GADT_SUBMIT', {'ids': createdIds});
          if (subRes['ok'] == true) {
            await AutoActivityLogService.log(
              category: 'giaoan',
              title: 'Tự động gửi ${createdIds.length} giáo án lên Tổ trưởng kiểm tra',
              detail: uploadedSummary.join(', '),
            );
          } else {
            await AutoActivityLogService.log(
              category: 'error',
              title: 'Lỗi tự gửi ${createdIds.length} giáo án lên Tổ trưởng',
              detail: (subRes['error'] ?? subRes['msg'] ?? '').toString(),
              status: 'error',
            );
          }
        } catch (e, st) {
          await AutoActivityLogService.logError('Tự gửi duyệt giáo án', e, st);
        }
      }

      if (uploadedCount > 0 || skippedWarnings.isNotEmpty) {
        if (uploadedCount > 0) {
          await AutoActivityLogService.log(
            category: 'giaoan',
            title: 'Tự động tìm & up $uploadedCount giáo án từ thư mục',
            detail: uploadedSummary.join(', '),
          );
          await _loadMyItems();
        }
        if (skippedWarnings.isNotEmpty) {
          await AutoActivityLogService.log(
            category: 'giaoan',
            title: 'Bỏ qua ${skippedWarnings.length} mục tránh nộp nhầm',
            detail: skippedWarnings.join('; '),
          );
        }
        if (manual && mounted) {
          final msg = uploadedCount > 0
              ? '✅ Đã tự tìm & up $uploadedCount giáo án: ${uploadedSummary.join(', ')}${skippedWarnings.isNotEmpty ? ' • Bỏ qua: ${skippedWarnings.join('; ')}' : ''}'
              : '⚠️ Đã bỏ qua để tránh nộp nhầm: ${skippedWarnings.join('; ')}';
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        }
      } else if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Không khớp chắc chắn được tệp Word nào cho ${missingSlots.length} giáo án đang thiếu. Bấm "Hướng dẫn" để xem cách đặt tên.',
            ),
          ),
        );
      }
    } finally {
      _silentAutoUploadRunning = false;
    }
  }

  Future<GiaoAnFolderRule?> _showFolderRuleDialog({GiaoAnFolderRule? existing}) async {
    if (_monHocs.isEmpty || _khoiHocs.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đang tải danh sách Môn/Khối từ vnEdu, vui lòng thử lại sau vài giây.')),
        );
      }
      return null;
    }

    String selectedMonId = existing?.monId ??
        (_myItems.isNotEmpty ? (_myItems.first['mon_hoc_id'] ?? '').toString() : '');
    if (!_monHocs.any((m) => m['id'].toString() == selectedMonId)) {
      selectedMonId = _monHocs.first['id'].toString();
    }

    String selectedKhoiId = existing?.khoiId ??
        (_myItems.isNotEmpty ? (_myItems.first['khoi_id'] ?? '').toString() : '');
    if (!_khoiHocs.any((k) => k['id'].toString() == selectedKhoiId)) {
      selectedKhoiId = _khoiHocs.first['id'].toString();
    }

    Set<String> selectedLopIds = Set<String>.from(existing?.lopIds ?? const <String>[]);
    String folderUri = existing?.folderUri ?? '';
    String folderLabel = existing?.folderLabel ?? '';

    return showDialog<GiaoAnFolderRule>(
      context: context,
      builder: (dCtx) {
        return StatefulBuilder(
          builder: (dCtx, setDState) {
            final lopsInKhoi = _lopHocs
                .where((l) => (l['lop_hoc'] ?? '').toString().startsWith(selectedKhoiId))
                .toList();
            return AlertDialog(
              title: Text(
                existing == null ? 'Thêm thư mục theo Môn / Lớp' : 'Sửa thư mục Môn / Lớp',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      value: _monHocs.any((m) => m['id'].toString() == selectedMonId)
                          ? selectedMonId
                          : (_monHocs.isNotEmpty ? _monHocs.first['id'].toString() : null),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Môn học',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: _monHocs
                          .map((m) => DropdownMenuItem<String>(
                                value: m['id'].toString(),
                                child: Text((m['mon_hoc'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDState(() => selectedMonId = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: _khoiHocs.any((k) => k['id'].toString() == selectedKhoiId)
                          ? selectedKhoiId
                          : (_khoiHocs.isNotEmpty ? _khoiHocs.first['id'].toString() : null),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Khối',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: _khoiHocs
                          .map((k) => DropdownMenuItem<String>(
                                value: k['id'].toString(),
                                child: Text('Khối ${k['id']}'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setDState(() {
                            selectedKhoiId = v;
                            selectedLopIds.clear();
                          });
                        }
                      },
                    ),
                    if (lopsInKhoi.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Lớp áp dụng (bỏ trống = tất cả lớp thuộc khối):',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: lopsInKhoi.map((l) {
                          final lid = (l['id'] ?? '').toString();
                          final lname = (l['lop_hoc'] ?? '').toString();
                          final isSel = selectedLopIds.contains(lid);
                          return FilterChip(
                            label: Text(lname, style: const TextStyle(fontSize: 12)),
                            selected: isSel,
                            visualDensity: VisualDensity.compact,
                            onSelected: (v) {
                              setDState(() {
                                if (v) {
                                  selectedLopIds.add(lid);
                                } else {
                                  selectedLopIds.remove(lid);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await BackgroundPermissionService.instance
                              .pickGiaoAnFolder();
                          if (picked != null && picked['ok'] == true) {
                            setDState(() {
                              folderUri = (picked['treeUri'] ?? '').toString();
                              folderLabel = (picked['label'] ?? 'Thư mục giáo án').toString();
                            });
                          }
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 18),
                        label: Text(
                          folderLabel.isNotEmpty ? folderLabel : 'Chọn thư mục chứa tệp Word',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dCtx),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: folderUri.isEmpty
                      ? null
                      : () {
                          final monMatches = _monHocs
                              .where((m) => m['id'].toString() == selectedMonId)
                              .toList();
                          final monName = monMatches.isNotEmpty
                              ? (monMatches.first['mon_hoc'] ?? '').toString()
                              : 'Môn $selectedMonId';
                          final lopNames = lopsInKhoi
                              .where((l) => selectedLopIds.contains((l['id'] ?? '').toString()))
                              .map((l) => (l['lop_hoc'] ?? '').toString())
                              .toList();
                          Navigator.pop(
                            dCtx,
                            GiaoAnFolderRule(
                              id: existing?.id ?? '${DateTime.now().millisecondsSinceEpoch}',
                              monId: selectedMonId,
                              monName: monName,
                              khoiId: selectedKhoiId,
                              lopIds: selectedLopIds.toList(),
                              lopNames: lopNames,
                              folderUri: folderUri,
                              folderLabel: folderLabel,
                            ),
                          );
                        },
                  child: const Text('Lưu thư mục'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAutoUploadGuideDialog() {
    showDialog<void>(
      context: context,
      builder: (dCtx) {
        final cs = Theme.of(dCtx).colorScheme;
        Widget sectionTitle(String icon, String title) => Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                '$icon $title',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
            );
        Widget bullet(String text) => Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Text(
                text,
                style: TextStyle(fontSize: 12.5, height: 1.38, color: cs.onSurface),
              ),
            );
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.menu_book_rounded, color: Color(0xFF0F766E), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Hướng dẫn đặt tên & tự động nộp',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    '⭐ Cách 1 (Khuyên dùng — Chuẩn 100%):\nGán THƯ MỤC RIÊNG cho từng Môn – Khối – Lớp. Bên trong thư mục đó, tệp Word chỉ cần ghi số Tiết (VD: Tiết 3+4.docx, Tiết 8 (KT).docx) là tự khớp chính xác!\n\n📁 Cách 2 (Dùng 1 thư mục chung):\nĐặt tên đủ 3 phần: [Môn] + [Khối/Lớp] + [Tiết]',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.4),
                  ),
                ),
                sectionTitle('✅', 'Ví dụ đặt tên ĐÚNG (khớp chuẩn 100%)'),
                bullet('• Tin học 9 Tiết 3+4.docx  (nộp tiết 3 đến 4, tất cả lớp khối 9)'),
                bullet('• TIN HỌC 9 Tiết 8 (KT).docx  (tự giữ nhãn (KT) khi nộp)'),
                bullet('• HĐTN,HN 7 TIẾT 25-27 (KT).docx  (hỗ trợ môn viết tắt)'),
                bullet('• Toan 8A T12-13.docx  (ghi rõ 8A → chỉ chọn riêng lớp 8A)'),
                bullet('• Chỉ nhặt tệp Word (.docx, .doc), tự bỏ qua PDF/Excel/tệp tạm ~\$ và tự đổi sang PDF khi nộp lên vnEdu.'),
                bullet('• Hoặc chia thư mục: GiaoAn / Tin 9 / Tiet 3+4.docx'),
                sectionTitle('✨', 'Các cách viết & sai sót nhỏ vẫn hiểu được'),
                bullet('• Viết không dấu, HOA/thường, thừa khoảng trắng đều được.'),
                bullet('• Nối nhiều tiết bằng dấu +, -, , hoặc chữ "và", "đến" (VD: Tiết 3 + 4, Tiết 03-04, T25-27).'),
                bullet('• Viết tắt môn: HĐTN,HN / HDTN, KHTN, LSĐL / LS-ĐL, GDCD, GDDP, GDTC, CN, MT, TA, Tin, Văn, Toán.'),
                sectionTitle('⛔', 'Cần TRÁNH để máy không bỏ qua / không nhầm'),
                bullet('• Thiếu tên Môn hoặc thiếu Khối (VD: Giao an tiet 8.docx).'),
                bullet('• Ghi lẫn 2 môn hoặc 2 khối trong cùng 1 tên tệp (VD: Tin 7 8 Tiet 5.docx).'),
                bullet('• Để 2 tệp khác tên cùng trùng 1 tiết trong cùng thư mục (VD: bản cũ + bản mới) → hãy xóa hoặc cất bản cũ ra chỗ khác.'),
                sectionTitle('🛡️', 'Nguyên tắc an toàn tuyệt đối'),
                bullet('• Tự động nộp ngầm chỉ tải lên khi khớp DUY NHẤT 1 Môn, 1 Khối, 1 Tiết và 1 tệp. Nếu còn nghi ngờ, app tự bỏ qua và ghi vào Nhật ký hoạt động để bạn kiểm tra.'),
                bullet('• Khi chọn tệp thủ công, tệp nào thiếu hoặc mơ hồ sẽ hiện khung cảnh báo màu cam để bạn rà lại trước khi bấm Tải lên.'),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dCtx),
              child: const Text('Đã hiểu'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openAutoUploadFlow() async {
    if (_busyAction) return;
    final picked = await BackgroundPermissionService.instance.pickGiaoAnFiles();
    if (!mounted || picked == null) return;
    final rawFiles = (picked['files'] is List) ? (picked['files'] as List) : [];
    if (rawFiles.isEmpty) {
      final errs = (picked['errors'] is List)
          ? (picked['errors'] as List).join('; ')
          : (picked['error'] ?? 'Chưa chọn được tệp giáo án hợp lệ.').toString();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errs)));
      return;
    }

    final drafts = rawFiles
        .whereType<Map>()
        .map((f) => _parseFileToDraft(Map<String, dynamic>.from(f)))
        .toList();

    bool convertToPdf = true;
    bool compressPdf = true;
    bool autoSubmitAfterUpload = _settings.autoSubmitAfterSign;
    bool isUploading = false;
    int uploadedOk = 0;
    int currentIdx = 0;
    bool ppctLoaded = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (!ppctLoaded && _settings.autoFillPpct) {
              ppctLoaded = true;
              Future(() async {
                for (final d in drafts) {
                  try {
                    final res = await widget.onBridgeCall('MOBILE_GADT_GET_PPCT', {
                      'khoi_id': d.khoiId,
                      'mon_hoc_id': d.monId,
                      'lop_hoc_ids': d.lopIds.toList(),
                      'from_time': d.fromTime.toString(),
                      'to_time': d.toTime.toString(),
                    });
                    final txt = (res['content'] ?? res['lectureContent'] ?? '').toString().trim();
                    if (res['ok'] == true && txt.isNotEmpty && d.lectureContent.trim().isEmpty) {
                      d.lectureContent = txt;
                      if (ctx.mounted) setModalState(() {});
                    }
                  } catch (e) {
                    debugPrint('[MOBILE_GADT_GET_PPCT] Lỗi tra PPCT hàng loạt: $e');
                  }
                }
              });
            }

            Future<void> runBatchUpload() async {
              if (isUploading || drafts.isEmpty) return;
              setModalState(() {
                isUploading = true;
                uploadedOk = 0;
                currentIdx = 0;
              });
              final createdIds = <String>[];
              for (int i = 0; i < drafts.length; i++) {
                final d = drafts[i];
                if (d.status == 'done') continue;
                setModalState(() {
                  currentIdx = i + 1;
                  d.status = 'uploading';
                  d.statusMsg = 'Đang tải lên vnEdu...';
                });
                try {
                  final res = await widget.onBridgeCall('MOBILE_GADT_UPLOAD_FILE', {
                    'ten': d.ten,
                    'loai_giao_an': d.loaiId,
                    'to_chuyen_mon': d.tbmId,
                    'khoi_id': d.khoiId,
                    'lop_hoc_ids': d.lopIds.toList(),
                    'mon_hoc_ids': [d.monId],
                    'phan_mon_id': '0',
                    'tu_tuan_hoc_id': d.tuTuan.toString(),
                    'den_tuan_hoc_id': d.denTuan.toString(),
                    'from_time': d.fromTime.toString(),
                    'to_time': d.toTime.toString(),
                    'chuong_trinh': 'Cơ bản',
                    'lecture_content': d.lectureContent,
                    'to_pdf': convertToPdf,
                    'nen_pdf': compressPdf,
                    'file_name': d.fileName,
                    'file_mime': d.mimeType,
                    'file_base64': d.base64Data,
                  });
                  if (res['ok'] == true) {
                    final cid = (res['id'] ?? '').toString();
                    if (cid.isNotEmpty) createdIds.add(cid);
                    d.status = 'done';
                    d.statusMsg = 'Đã tải lên thành công';
                    uploadedOk++;
                  } else {
                    d.status = 'error';
                    d.statusMsg = (res['error'] ?? res['msg'] ?? 'Lỗi tải lên').toString();
                  }
                } catch (e) {
                  d.status = 'error';
                  d.statusMsg = e.toString();
                }
                if (ctx.mounted) setModalState(() {});
              }

              if (autoSubmitAfterUpload && createdIds.isNotEmpty) {
                try {
                  await widget.onBridgeCall('MOBILE_GADT_SUBMIT', {'ids': createdIds});
                } catch (_) {}
              }

              await AutoActivityLogService.log(
                category: 'giaoan',
                title: 'Tự động tải lên $uploadedOk/${drafts.length} giáo án',
                detail: drafts
                    .where((d) => d.status == 'done')
                    .map((d) => '${d.ten} (T${d.tuTuan})')
                    .join(', '),
              );

              if (ctx.mounted) setModalState(() => isUploading = false);
              await _loadMyItems();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '✅ Đã up tự động $uploadedOk/${drafts.length} giáo án${autoSubmitAfterUpload && createdIds.isNotEmpty ? ' và gửi duyệt!' : '!'}',
                    ),
                  ),
                );
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.85,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.cloud_upload_rounded, color: Color(0xFF0284C7)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Up giáo án tự động (${drafts.length} tệp)',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _showAutoUploadGuideDialog,
                          icon: const Icon(Icons.help_outline_rounded, size: 18),
                          label: const Text('Hướng dẫn', style: TextStyle(fontSize: 12.5)),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        FilterChip(
                          label: const Text('Đổi Word → PDF & nén', style: TextStyle(fontSize: 12)),
                          selected: convertToPdf && compressPdf,
                          visualDensity: VisualDensity.compact,
                          onSelected: isUploading
                              ? null
                              : (v) => setModalState(() {
                                    convertToPdf = v;
                                    compressPdf = v;
                                  }),
                        ),
                        FilterChip(
                          label: const Text('Tự gửi duyệt sau khi up', style: TextStyle(fontSize: 12)),
                          selected: autoSubmitAfterUpload,
                          visualDensity: VisualDensity.compact,
                          onSelected: isUploading
                              ? null
                              : (v) => setModalState(() => autoSubmitAfterUpload = v),
                        ),
                      ],
                    ),
                    if (isUploading) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: drafts.isNotEmpty ? currentIdx / drafts.length : null,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Đang tải lên $currentIdx/${drafts.length} giáo án...',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: drafts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final d = drafts[idx];
                          final statusColor = d.status == 'done'
                              ? Colors.green
                              : (d.status == 'error'
                                  ? Colors.red
                                  : (d.status == 'uploading'
                                      ? Colors.blue
                                      : Colors.grey));
                          return Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        d.fileName,
                                        style: const TextStyle(
                                            fontSize: 13, fontWeight: FontWeight.w700),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (!isUploading && d.status != 'done')
                                      IconButton(
                                        icon: const Icon(Icons.close, size: 16),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        onPressed: () =>
                                            setModalState(() => drafts.removeAt(idx)),
                                      ),
                                  ],
                                ),
                                if (d.warnings.isNotEmpty && d.status != 'done') ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.5)),
                                    ),
                                    child: Text(
                                      d.warnings.map((w) => '⚠️ $w').join('\n'),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.amber.shade900,
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: DropdownButtonFormField<String>(
                                        value: _monHocs.any((m) => m['id'].toString() == d.monId)
                                            ? d.monId
                                            : null,
                                        isDense: true,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Môn',
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                        ),
                                        items: _monHocs
                                            .map((m) => DropdownMenuItem(
                                                  value: m['id'].toString(),
                                                  child: Text(
                                                    (m['mon_hoc'] ?? m['id']).toString(),
                                                    style: const TextStyle(fontSize: 12),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ))
                                            .toList(),
                                        onChanged: isUploading
                                            ? null
                                            : (v) {
                                                if (v == null) return;
                                                setModalState(() {
                                                  d.monId = v;
                                                  final mMatches = _monHocs
                                                      .where((m) => m['id'].toString() == v)
                                                      .map((m) => (m['mon_hoc'] ?? '').toString())
                                                      .toList();
                                                  final mLbl = mMatches.isNotEmpty ? mMatches.first : '';
                                                  if (mLbl.isNotEmpty) {
                                                    d.ten = '${mLbl.toUpperCase()} ${d.khoiId}';
                                                  }
                                                });
                                              },
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 2,
                                      child: DropdownButtonFormField<String>(
                                        value: _khoiHocs.any((k) => k['id'].toString() == d.khoiId)
                                            ? d.khoiId
                                            : null,
                                        isDense: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Khối',
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                        ),
                                        items: _khoiHocs
                                            .map((k) => DropdownMenuItem(
                                                  value: k['id'].toString(),
                                                  child: Text(
                                                    'K${k['id']}',
                                                    style: const TextStyle(fontSize: 12),
                                                  ),
                                                ))
                                            .toList(),
                                        onChanged: isUploading
                                            ? null
                                            : (v) {
                                                if (v == null) return;
                                                setModalState(() {
                                                  d.khoiId = v;
                                                  d.lopIds = _lopHocs
                                                      .where((l) => (l['lop_hoc'] ?? '')
                                                          .toString()
                                                          .startsWith(v))
                                                      .map((l) => (l['id'] ?? '').toString())
                                                      .toSet();
                                                });
                                              },
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    SizedBox(
                                      width: 58,
                                      child: TextFormField(
                                        initialValue: d.tuTuan.toString(),
                                        enabled: !isUploading,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'Tuần',
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                                        ),
                                        style: const TextStyle(fontSize: 12),
                                        onChanged: (v) {
                                          final n = int.tryParse(v.trim());
                                          if (n != null && n >= 1 && n <= 38) {
                                            d.tuTuan = n;
                                            d.denTuan = n;
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    SizedBox(
                                      width: 58,
                                      child: TextFormField(
                                        initialValue: d.fromTime == d.toTime
                                            ? d.fromTime.toString()
                                            : '${d.fromTime}-${d.toTime}',
                                        enabled: !isUploading,
                                        decoration: const InputDecoration(
                                          labelText: 'Tiết',
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                                        ),
                                        style: const TextStyle(fontSize: 12),
                                        onChanged: (v) {
                                          final nums = RegExp(r'\d+')
                                              .allMatches(v)
                                              .map((m) => int.tryParse(m.group(0) ?? '') ?? 0)
                                              .where((n) => n >= 1)
                                              .toList();
                                          if (nums.isNotEmpty) {
                                            nums.sort();
                                            d.fromTime = nums.first;
                                            d.toTime = nums.last;
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                if (d.lectureContent.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'PPCT: ${d.lectureContent}',
                                    style: const TextStyle(
                                        fontSize: 11.5, color: Color(0xFF0F766E)),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                                if (d.statusMsg.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    d.statusMsg,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: (isUploading || drafts.isEmpty)
                            ? null
                            : runBatchUpload,
                        icon: const Icon(Icons.rocket_launch_rounded, size: 18),
                        label: Text(
                          isUploading
                              ? 'Đang tải lên ($currentIdx/${drafts.length})...'
                              : 'Bắt đầu up tự động (${drafts.length} tệp)',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openSettingsSheet() async {
    GiaoAnSettings temp = _settings;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> update(GiaoAnSettings next, {bool reschedule = false}) async {
              setModalState(() => temp = next);
              setState(() => _settings = next);
              await GiaoAnSettings.save(next);
              if (reschedule) {
                await _syncUploadReminderSchedule(logAction: true);
              }
            }

            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.auto_awesome_rounded, color: Color(0xFF10B981)),
                        SizedBox(width: 8),
                        Text(
                          'Tự động hóa & Tùy chọn Giáo án',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.autoNotifyPending,
                      title: const Text('Thông báo giáo án cần xử lý',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Tự báo khi có giáo án bị từ chối, đang soạn chưa gửi hoặc chờ duyệt Tổ BM',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(temp.copyWith(autoNotifyPending: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.autoCheckMissingWeek,
                      title: const Text('Cảnh báo thiếu giáo án theo tuần',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Đối chiếu lịch dạy tuần hiện tại & tuần tới để nhắc môn chưa nộp giáo án',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(temp.copyWith(autoCheckMissingWeek: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.autoOpenSmartCa,
                      title: const Text('Tự mở VNPT SmartCA khi ký số',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Tự chuyển sang ứng dụng SmartCA để xác nhận rồi tự quay lại VnEdu Tools',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(temp.copyWith(autoOpenSmartCa: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.autoSkipOversizeSign,
                      title: const Text('Tự bỏ qua tệp quá dung lượng khi ký hàng loạt',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Không dừng cả lô ký số nếu có 1 tệp PDF vượt giới hạn dung lượng',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(temp.copyWith(autoSkipOversizeSign: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.autoSubmitAfterSign,
                      title: const Text('Tự động gửi duyệt sau khi ký số',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Ngay khi GV ký số SmartCA thành công, tự gửi giáo án nháp lên Tổ trưởng',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(temp.copyWith(autoSubmitAfterSign: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.autoFillPpct,
                      title: const Text('Hỗ trợ tự điền tên bài từ PPCT',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Tra cứu tự động tên bài dạy chuẩn từ hệ thống vnEdu theo số tiết',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(temp.copyWith(autoFillPpct: v)),
                    ),
                    const Divider(height: 20),
                    Row(
                      children: [
                        const Icon(Icons.folder_copy_rounded, color: Color(0xFF0F766E), size: 20),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Tự động tìm & up giáo án từ thư mục',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _showAutoUploadGuideDialog,
                          icon: const Icon(Icons.help_outline_rounded, size: 17),
                          label: const Text('Hướng dẫn', style: TextStyle(fontSize: 12)),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Khuyên dùng: gán thư mục riêng cho từng Môn / Lớp — khi đó app chỉ cần đối chiếu đúng số Tiết trong tệp Word (.docx/.doc) nên chính xác 100%.',
                      style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    if (temp.folderRules.isNotEmpty) ...[
                      for (int rIdx = 0; rIdx < temp.folderRules.length; rIdx++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.25)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.folder_special_rounded, color: Color(0xFF0F766E), size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${temp.folderRules[rIdx].monName} • Khối ${temp.folderRules[rIdx].khoiId} (${temp.folderRules[rIdx].lopDisplay})',
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                                    ),
                                    Text(
                                      '📁 ${temp.folderRules[rIdx].folderLabel}',
                                      style: TextStyle(fontSize: 11.5, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Sửa thư mục',
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  final edited = await _showFolderRuleDialog(existing: temp.folderRules[rIdx]);
                                  if (edited != null) {
                                    final nextRules = List<GiaoAnFolderRule>.from(temp.folderRules);
                                    nextRules[rIdx] = edited;
                                    await update(temp.copyWith(folderRules: nextRules, autoUploadEnabled: true));
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'Xóa',
                                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  final nextRules = List<GiaoAnFolderRule>.from(temp.folderRules)..removeAt(rIdx);
                                  await update(temp.copyWith(folderRules: nextRules));
                                },
                              ),
                            ],
                          ),
                        ),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final added = await _showFolderRuleDialog();
                              if (added != null) {
                                final nextRules = List<GiaoAnFolderRule>.from(temp.folderRules)..add(added);
                                await update(temp.copyWith(folderRules: nextRules, autoUploadEnabled: true));
                              }
                            },
                            icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                            label: const Text('Thêm thư mục Môn / Lớp', maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        if (temp.hasAnyAutoUploadFolder) ...[
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _runSilentFolderAutoUpload(manual: true);
                            },
                            icon: const Icon(Icons.bolt_rounded, size: 18),
                            label: const Text('Up ngay'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            onPressed: () async {
                              final picked = await BackgroundPermissionService.instance
                                  .pickGiaoAnFolder();
                              if (picked != null && picked['ok'] == true) {
                                final uri = (picked['treeUri'] ?? '').toString();
                                final lbl = (picked['label'] ?? 'Thư mục giáo án').toString();
                                await update(temp.copyWith(
                                  autoUploadFolderUri: uri,
                                  autoUploadFolderLabel: lbl,
                                  autoUploadEnabled: true,
                                ));
                              }
                            },
                            icon: const Icon(Icons.folder_open_rounded, size: 16),
                            label: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                temp.autoUploadFolderLabel.isNotEmpty
                                    ? 'Thư mục chung (dự phòng): ${temp.autoUploadFolderLabel}'
                                    : 'Hoặc chọn 1 thư mục chung (dự phòng)',
                                style: const TextStyle(fontSize: 12),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                        if (temp.autoUploadFolderUri.isNotEmpty)
                          IconButton(
                            tooltip: 'Bỏ thư mục chung',
                            icon: const Icon(Icons.close, size: 16),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => update(temp.copyWith(
                              autoUploadFolderUri: '',
                              autoUploadFolderLabel: '',
                            )),
                          ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.autoUploadEnabled,
                      title: const Text('Bật tự động tìm & up ngầm',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Tự đối chiếu tiết/tuần đang thiếu và up bài khớp trong thư mục',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(temp.copyWith(autoUploadEnabled: v)),
                    ),
                    if (temp.autoUploadEnabled) ...[
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final opt in const [
                            ('current', 'Tuần hiện tại'),
                            ('next', 'Tuần tới'),
                            ('both', 'Cả 2 tuần'),
                          ])
                            ChoiceChip(
                              label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                              selected: temp.autoUploadTarget == opt.$1,
                              visualDensity: VisualDensity.compact,
                              onSelected: (sel) {
                                if (sel) update(temp.copyWith(autoUploadTarget: opt.$1));
                              },
                            ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: temp.autoUploadAutoSubmit,
                        title: const Text('Tự gửi duyệt ngay sau khi up ngầm',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        onChanged: (v) => update(temp.copyWith(autoUploadAutoSubmit: v)),
                      ),
                    ],
                    const Divider(height: 20),
                    const Row(
                      children: [
                        Icon(Icons.alarm_rounded, color: Color(0xFF0284C7), size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Hẹn giờ nhắc up giáo án hằng tuần',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: temp.uploadReminderEnabled,
                      title: const Text('Bật lịch nhắc nộp giáo án tuần mới',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                          'Tự đổ chuông/thông báo theo ngày & giờ cố định hằng tuần',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => update(
                        temp.copyWith(uploadReminderEnabled: v),
                        reschedule: true,
                      ),
                    ),
                    if (temp.uploadReminderEnabled) ...[
                      const Text(
                        'Chọn ngày nhắc trong tuần:',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final d in const [1, 2, 3, 4, 5, 6, 7])
                            FilterChip(
                              label: Text(
                                d == 7 ? 'CN' : 'T${d + 1}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: temp.uploadReminderWeekdays.contains(d),
                              visualDensity: VisualDensity.compact,
                              onSelected: (sel) {
                                final nextDays = List<int>.from(temp.uploadReminderWeekdays);
                                if (sel) {
                                  if (!nextDays.contains(d)) nextDays.add(d);
                                } else {
                                  nextDays.remove(d);
                                }
                                nextDays.sort();
                                update(
                                  temp.copyWith(uploadReminderWeekdays: nextDays),
                                  reschedule: true,
                                );
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Text(
                            'Giờ nhắc:',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 10),
                          ActionChip(
                            avatar: const Icon(Icons.schedule_rounded, size: 16),
                            label: Text(
                              '${temp.uploadReminderHour.toString().padLeft(2, '0')}:${temp.uploadReminderMinute.toString().padLeft(2, '0')}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: ctx,
                                initialTime: TimeOfDay(
                                  hour: temp.uploadReminderHour,
                                  minute: temp.uploadReminderMinute,
                                ),
                              );
                              if (picked != null) {
                                await update(
                                  temp.copyWith(
                                    uploadReminderHour: picked.hour,
                                    uploadReminderMinute: picked.minute,
                                  ),
                                  reschedule: true,
                                );
                              }
                            },
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: _testUploadReminderNow,
                            icon: const Icon(Icons.notifications_active_outlined, size: 16),
                            label: const Text('Thử nhắc'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final opt in const [
                            ('voice_ring', 'Chuông + Giọng đọc'),
                            ('ring', 'Chỉ chuông'),
                            ('notification', 'Chỉ thông báo'),
                          ])
                            ChoiceChip(
                              label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                              selected: temp.uploadReminderAlertMode == opt.$1,
                              visualDensity: VisualDensity.compact,
                              onSelected: (sel) {
                                if (sel) {
                                  update(
                                    temp.copyWith(uploadReminderAlertMode: opt.$1),
                                    reschedule: true,
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: temp.uploadReminderSkipIfDone,
                        title: const Text('Tự bỏ qua nếu tuần tới đã nộp đủ',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        subtitle: const Text(
                            'Không làm phiền nếu đã tải lên đủ các môn cho tuần tới',
                            style: TextStyle(fontSize: 12)),
                        onChanged: (v) => update(
                          temp.copyWith(uploadReminderSkipIfDone: v),
                          reschedule: true,
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: temp.uploadReminderRequireAck,
                        title: const Text('Nhắc liên tục cho tới khi xác nhận',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        subtitle: const Text(
                            'Bật màn hình nhắc & lặp lại mỗi 5 phút tới khi bấm Đã hiểu',
                            style: TextStyle(fontSize: 12)),
                        onChanged: (v) => update(
                          temp.copyWith(uploadReminderRequireAck: v),
                          reschedule: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // =========================================================================
  // UI BUILDERS
  // =========================================================================
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_loadingInit) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Đang tải dữ liệu Quản lý Giáo án từ vnEdu...'),
          ],
        ),
      );
    }

    if (_errorMsg != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 52, color: cs.error),
              const SizedBox(height: 12),
              Text(
                _errorMsg!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: _loadAll,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Thử lại'),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.onOpenVnEduWeb,
                    icon: const Icon(Icons.open_in_browser_rounded),
                    label: const Text('Mở trang vnEdu'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final pendingReviewCount = _reviewItems
        .where((e) => (e['status'] ?? '').toString() == '3')
        .length;

    return Stack(
      children: [
        Column(
          children: [
            // Top bar: sub-tab switcher + settings + refresh
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(
                  bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildSubTabPill(0, 'Của tôi (${_myItems.length})', Icons.menu_book_rounded),
                          if (_canReview) ...[
                            const SizedBox(width: 6),
                            _buildSubTabPill(
                              1,
                              pendingReviewCount > 0
                                  ? 'Duyệt Tổ ($pendingReviewCount)'
                                  : 'Duyệt Tổ BM',
                              Icons.fact_check_rounded,
                            ),
                          ],
                          const SizedBox(width: 6),
                          _buildSubTabPill(2, 'Tổng quan', Icons.insights_rounded),
                          const SizedBox(width: 6),
                          _buildSubTabPill(3, 'Soạn AI', Icons.auto_awesome_rounded),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Up giáo án tự động (chọn nhiều file)',
                    icon: const Icon(Icons.cloud_upload_rounded, color: Color(0xFF0284C7)),
                    onPressed: _busyAction ? null : _openAutoUploadFlow,
                  ),
                  IconButton(
                    tooltip: 'Tùy chọn tự động & Hẹn giờ nhắc',
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: _openSettingsSheet,
                  ),
                  IconButton(
                    tooltip: 'Làm mới',
                    icon: _busyAction
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    onPressed: _busyAction ? null : () => _loadAll(silent: true),
                  ),
                ],
              ),
            ),

            if (_outOfSpace)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: Colors.red.withValues(alpha: isDark ? 0.25 : 0.12),
                child: Row(
                  children: [
                    const Icon(Icons.storage_rounded, size: 18, color: Colors.red),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _outOfSpaceMsg.isNotEmpty
                            ? _outOfSpaceMsg
                            : 'Cảnh báo: Dung lượng lưu trữ giáo án của trường sắp đầy.',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),

            Expanded(
              child: _subTab == 0
                  ? _buildMyTab(isDark, cs)
                  : (_subTab == 1 && _canReview
                      ? _buildReviewTab(isDark, cs)
                      : (_subTab == 3
                          ? GiaoAnAiGeneratorTab(
                              monHocs: _monHocs,
                              khoiHocs: _khoiHocs,
                              onLookupPpct: ({required String mon, required String khoi, required String tiet}) async {
                                final cleanKhoi = khoi.replaceAll(RegExp(r'\D'), '');
                                final monLower = mon.trim().toLowerCase();
                                String monId = '';
                                for (final m in _monHocs) {
                                  final name = (m['mon_hoc'] ?? '').toString().trim().toLowerCase();
                                  if (name.isNotEmpty && (name == monLower || name.contains(monLower) || monLower.contains(name))) {
                                    monId = (m['id'] ?? '').toString();
                                    break;
                                  }
                                }
                                final parts = tiet.split(RegExp(r'[-–,]')).map((s) => s.replaceAll(RegExp(r'\D'), '')).where((s) => s.isNotEmpty).toList();
                                final fromT = parts.isNotEmpty ? parts.first : '';
                                final toT = parts.length > 1 ? parts.last : fromT;
                                if (fromT.isEmpty) return '';
                                if (monId.isNotEmpty && cleanKhoi.isNotEmpty) {
                                  final lops = _lopHocs
                                      .where((l) => (l['lop_hoc'] ?? '').toString().startsWith(cleanKhoi))
                                      .map((l) => (l['id'] ?? '').toString())
                                      .where((s) => s.isNotEmpty)
                                      .toList();
                                  final res = await widget.onBridgeCall('MOBILE_GADT_GET_PPCT', {
                                    'khoi_id': cleanKhoi,
                                    'mon_hoc_id': monId,
                                    'lop_hoc_ids': lops,
                                    'from_time': fromT,
                                    'to_time': toT,
                                  });
                                  final txt = (res['lectureContent'] ?? '').toString().trim();
                                  if (txt.isNotEmpty) return txt;
                                }
                                final lopGuess = _lopHocs
                                    .map((l) => (l['lop_hoc'] ?? '').toString())
                                    .firstWhere(
                                      (name) => cleanKhoi.isNotEmpty && name.startsWith(cleanKhoi),
                                      orElse: () => '',
                                    );
                                final res2 = await widget.onBridgeCall('MOBILE_LBG_LOOKUP_PPCT', {
                                  'lop': lopGuess,
                                  'mon': mon.trim(),
                                  'khoi': cleanKhoi,
                                  'tiet': fromT,
                                });
                                return (res2['tenBai'] ?? '').toString().trim();
                              },
                              onCreateVnEduWithFile: ({
                                required String title,
                                required String monName,
                                required String khoi,
                                required String savedDocxPath,
                              }) {
                                setState(() => _subTab = 0);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Đã lưu ${savedDocxPath.split('/').last}. Bạn có thể chọn tệp hoặc nộp ngay lên vnEdu.',
                                    ),
                                  ),
                                );
                                _openCreateOrEditSheet(
                                  existing: {
                                    'ten': title,
                                    'khoi_id': khoi,
                                  },
                                );
                              },
                            )
                          : _buildOverviewTab(isDark, cs))),
            ),
          ],
        ),

        // Floating batch action bar (Mine) — chỉ hiện nút cho các bài thực sự chưa gửi / chưa ký / xóa được
        if (_subTab == 0 && _selectedMineIds.isNotEmpty)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Builder(
              builder: (_) {
                final selectedItems = _myItems
                    .where((it) => _selectedMineIds.contains((it['id'] ?? '').toString()))
                    .toList();
                final submittableIds = <String>[];
                final signableIds = <String>[];
                final deletableIds = <String>[];
                for (final it in selectedItems) {
                  final id = (it['id'] ?? '').toString();
                  if (id.isEmpty) continue;
                  final st = (it['status'] ?? '').toString();
                  final fileName = (it['file_name'] ?? '').toString().trim();
                  final gvSigned = (it['ks_status_gv'] ?? '0').toString() == '2';
                  if (st == '4' || st == '2' || st == '6') {
                    submittableIds.add(id);
                    deletableIds.add(id);
                  }
                  if (!gvSigned && fileName.isNotEmpty) {
                    signableIds.add(id);
                  }
                }
                final totalSel = _selectedMineIds.length;
                final actions = <Widget>[
                  if (submittableIds.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: _busyAction ? null : () => _submitGiaoAn(submittableIds),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: Text(
                        submittableIds.length < totalSel
                            ? 'Gửi duyệt (${submittableIds.length})'
                            : 'Gửi duyệt',
                      ),
                    ),
                  if (signableIds.isNotEmpty)
                    FilledButton.icon(
                      onPressed: _busyAction
                          ? null
                          : () => _signSmartCa(signableIds, isTt: false),
                      icon: const Icon(Icons.verified_rounded, size: 16),
                      label: Text(
                        signableIds.length < totalSel
                            ? 'Ký số (${signableIds.length})'
                            : 'Ký số',
                      ),
                    ),
                  if (deletableIds.isNotEmpty)
                    IconButton(
                      tooltip: 'Xóa (${deletableIds.length})',
                      color: Colors.red.shade600,
                      onPressed: _busyAction ? null : () => _deleteGiaoAn(deletableIds),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  if (submittableIds.isEmpty && signableIds.isEmpty && deletableIds.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        'Đã gửi & ký số hết',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                ];
                return _buildBatchBar(
                  count: totalSel,
                  onClear: () => setState(() => _selectedMineIds.clear()),
                  actions: actions,
                );
              },
            ),
          ),

        // Floating batch action bar (Review) — chỉ hiện nút cho các bài chờ duyệt / chưa ký TT
        if (_subTab == 1 && _canReview && _selectedReviewIds.isNotEmpty)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Builder(
              builder: (_) {
                final selectedItems = _reviewItems
                    .where((it) => _selectedReviewIds.contains((it['id'] ?? '').toString()))
                    .toList();
                final reviewableIds = <String>[];
                final ttSignableIds = <String>[];
                for (final it in selectedItems) {
                  final id = (it['id'] ?? '').toString();
                  if (id.isEmpty) continue;
                  final st = (it['status'] ?? '').toString();
                  final fileName = (it['file_name'] ?? '').toString().trim();
                  final ttSigned = (it['ks_status_tt'] ?? '0').toString() == '2';
                  if (st == '3') reviewableIds.add(id);
                  if (!ttSigned && fileName.isNotEmpty) ttSignableIds.add(id);
                }
                final totalSel = _selectedReviewIds.length;
                final actions = <Widget>[
                  if (reviewableIds.isNotEmpty)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                      onPressed: _busyAction
                          ? null
                          : () => _openReviewDialog(reviewableIds, defaultStatus: 1),
                      icon: const Icon(Icons.check_rounded, size: 16),
                      label: Text(
                        reviewableIds.length < totalSel
                            ? 'Duyệt (${reviewableIds.length})'
                            : 'Duyệt',
                      ),
                    ),
                  if (ttSignableIds.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: _busyAction
                          ? null
                          : () => _signSmartCa(ttSignableIds, isTt: true),
                      icon: const Icon(Icons.verified_rounded, size: 16),
                      label: Text(
                        ttSignableIds.length < totalSel
                            ? 'Ký TT (${ttSignableIds.length})'
                            : 'Ký TT',
                      ),
                    ),
                  if (reviewableIds.isNotEmpty)
                    IconButton(
                      tooltip: 'Từ chối (${reviewableIds.length})',
                      color: Colors.red.shade600,
                      onPressed: _busyAction
                          ? null
                          : () => _openReviewDialog(reviewableIds, defaultStatus: 2),
                      icon: const Icon(Icons.cancel_outlined),
                    ),
                  if (reviewableIds.isEmpty && ttSignableIds.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        'Đã duyệt & ký TT hết',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                ];
                return _buildBatchBar(
                  count: totalSel,
                  onClear: () => setState(() => _selectedReviewIds.clear()),
                  actions: actions,
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildSubTabPill(int idx, String label, IconData icon) {
    final active = _subTab == idx;
    return ChoiceChip(
      avatar: Icon(icon, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      selected: active,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _subTab = idx),
    );
  }

  Widget _buildBatchBar({
    required int count,
    required VoidCallback onClear,
    required List<Widget> actions,
  }) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: onClear,
              visualDensity: VisualDensity.compact,
            ),
            Text(
              'Đã chọn $count',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const Spacer(),
            ...actions.expand((w) => [w, const SizedBox(width: 6)]),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 0: GIÁO ÁN CỦA TÔI
  // =========================================================================
  Widget _buildMyTab(bool isDark, ColorScheme cs) {
    int draftCount = 0;
    int waitingTcmCount = 0;
    int waitingBghCount = 0;
    int approvedCount = 0;
    int rejectedCount = 0;
    int unsignedCount = 0;
    for (final it in _myItems) {
      final st = (it['status'] ?? '').toString();
      if (st == '4') draftCount++;
      if (st == '3') waitingTcmCount++;
      if (st == '5') waitingBghCount++;
      if (st == '1' || st == '10') approvedCount++;
      if (st == '2' || st == '6') rejectedCount++;
      if ((it['ks_status_gv'] ?? '0').toString() != '2') unsignedCount++;
    }

    final filtered = _getFilteredMineItems();
    final filteredIds = filtered
        .map((e) => (e['id'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toList();
    final allFilteredSelected =
        filteredIds.isNotEmpty && filteredIds.every(_selectedMineIds.contains);

    final curWeek = _detectCurrentWeekNum();
    final missingCurWeek = _settings.autoCheckMissingWeek
        ? _findMissingSubjectsForWeek(curWeek)
        : <String>[];

    return RefreshIndicator(
      onRefresh: _loadMyItems,
      child: ListView(
        padding: EdgeInsets.fromLTRB(12, 10, 12, _selectedMineIds.isNotEmpty ? 84 : 24),
        children: [
          // Bảng tiến độ duyệt Tổ chuyên môn & BGH (nhấn để lọc nhanh)
          if (_myItems.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.fact_check_rounded, size: 16, color: cs.primary),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Tiến độ duyệt Tổ CM & Ban Giám hiệu',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        '${_myItems.length} bài',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildApprovalStatTile(
                          label: 'Chờ Tổ',
                          count: waitingTcmCount,
                          filterKey: 'wait_tcm',
                          color: const Color(0xFFD97706),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildApprovalStatTile(
                          label: 'Tổ duyệt',
                          subLabel: 'Chờ BGH',
                          count: waitingBghCount,
                          filterKey: 'wait_bgh',
                          color: const Color(0xFF2563EB),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildApprovalStatTile(
                          label: 'BGH duyệt',
                          count: approvedCount,
                          filterKey: 'approved',
                          color: const Color(0xFF059669),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildApprovalStatTile(
                          label: 'Từ chối',
                          count: rejectedCount,
                          filterKey: 'rejected',
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],

          // KPI interactive filter strip
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildKpiChip('Tất cả', _myItems.length, 'all', const Color(0xFF0068B7)),
                _buildKpiChip('Chưa ký số', unsignedCount, 'unsigned', const Color(0xFF7C3AED)),
                _buildKpiChip('Chờ Tổ', waitingTcmCount, 'wait_tcm', const Color(0xFFD97706)),
                _buildKpiChip('Tổ duyệt • Chờ BGH', waitingBghCount, 'wait_bgh', const Color(0xFF2563EB)),
                _buildKpiChip('BGH đã duyệt', approvedCount, 'approved', const Color(0xFF059669)),
                _buildKpiChip('Từ chối', rejectedCount, 'rejected', const Color(0xFFDC2626)),
                _buildKpiChip('Đang soạn', draftCount, 'draft', const Color(0xFF64748B)),
              ],
            ),
          ),

          if (missingCurWeek.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.amber.shade800, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tuần $curWeek còn thiếu ${missingCurWeek.length} giáo án:',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          missingCurWeek.join(', '),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),
          // Search + Quick Create button
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchMineCtrl,
                  decoration: InputDecoration(
                    hintText: 'Tìm tên bài, môn, lớp, tệp PDF...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchMine.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchMineCtrl.clear();
                              setState(() => _searchMine = '');
                            },
                          )
                        : null,
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onChanged: (v) => setState(() => _searchMine = v.trim()),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _busyAction ? null : () => _openCreateOrEditSheet(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Thêm'),
              ),
            ],
          ),

          const SizedBox(height: 8),
          // Compact Khối & Tuần filter row + Select all draft shortcut
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                DropdownButton<String>(
                  value: (_khoiFilterMine == '0' ||
                          _khoiHocs.any((k) => k['id'].toString() == _khoiFilterMine))
                      ? _khoiFilterMine
                      : '0',
                  underline: const SizedBox.shrink(),
                  isDense: true,
                  items: [
                    const DropdownMenuItem(value: '0', child: Text('Tất cả khối', style: TextStyle(fontSize: 12.5))),
                    ..._khoiHocs.map((k) => DropdownMenuItem(
                          value: k['id'].toString(),
                          child: Text((k['khoi_hoc'] ?? k['id']).toString(),
                              style: const TextStyle(fontSize: 12.5)),
                        )),
                  ],
                  onChanged: (v) => setState(() => _khoiFilterMine = v ?? '0'),
                ),
                const SizedBox(width: 10),
                DropdownButton<String>(
                  value: (_tuanFilterMine == '0' ||
                          _tuanHocs.any((t) => t['tuan'].toString() == _tuanFilterMine))
                      ? _tuanFilterMine
                      : '0',
                  underline: const SizedBox.shrink(),
                  isDense: true,
                  items: [
                    const DropdownMenuItem(value: '0', child: Text('Tất cả tuần', style: TextStyle(fontSize: 12.5))),
                    ..._tuanHocs.map((t) => DropdownMenuItem(
                          value: t['tuan'].toString(),
                          child: Text('Tuần ${t['tuan']}', style: const TextStyle(fontSize: 12.5)),
                        )),
                  ],
                  onChanged: (v) => setState(() => _tuanFilterMine = v ?? '0'),
                ),
                const SizedBox(width: 8),
                if (filteredIds.isNotEmpty)
                  ActionChip(
                    avatar: Icon(
                      allFilteredSelected ? Icons.deselect_rounded : Icons.select_all_rounded,
                      size: 16,
                      color: allFilteredSelected ? cs.onPrimaryContainer : cs.primary,
                    ),
                    label: Text(
                      allFilteredSelected
                          ? 'Bỏ chọn (${filteredIds.length})'
                          : 'Chọn tất cả (${filteredIds.length})',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: allFilteredSelected ? cs.onPrimaryContainer : null,
                      ),
                    ),
                    backgroundColor: allFilteredSelected ? cs.primaryContainer : null,
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        if (allFilteredSelected) {
                          _selectedMineIds.removeAll(filteredIds);
                        } else {
                          _selectedMineIds.addAll(filteredIds);
                        }
                      });
                    },
                  ),
                if (filteredIds.isNotEmpty && draftCount > 0) const SizedBox(width: 6),
                if (draftCount > 0)
                  ActionChip(
                    avatar: const Icon(Icons.done_all_rounded, size: 15),
                    label: Text('Chọn $draftCount nháp', style: const TextStyle(fontSize: 11.5)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        for (final it in _myItems) {
                          if ((it['status'] ?? '').toString() == '4') {
                            _selectedMineIds.add((it['id'] ?? '').toString());
                          }
                        }
                      });
                    },
                  ),
              ],
            ),
          ),

          const SizedBox(height: 6),
          if (_loadingList)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_listErrorMsg != null)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: isDark ? 0.18 : 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
              ),
              child: Column(
                children: [
                  const Icon(Icons.cloud_off_rounded, color: Colors.red, size: 32),
                  const SizedBox(height: 8),
                  Text(
                    _listErrorMsg!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _loadMyItems,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Thử tải lại'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _loadAll(silent: false),
                        icon: const Icon(Icons.sync_rounded, size: 16),
                        label: const Text('Khởi tạo lại'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Column(
                children: [
                  Text(
                    _myItems.isEmpty
                        ? 'Chưa tải được giáo án nào cho năm học hiện tại.'
                        : 'Không có giáo án nào khớp bộ lọc.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  if (_myItems.isEmpty && _listDebugHint != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _listDebugHint!,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant.withValues(alpha: 0.8)),
                    ),
                  ],
                  if (_myItems.isEmpty) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => _loadAll(silent: false),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Tải lại danh sách'),
                    ),
                  ] else if (_tuanFilterMine != '0' || _khoiFilterMine != '0') ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _tuanFilterMine = '0';
                        _khoiFilterMine = '0';
                      }),
                      icon: const Icon(Icons.filter_alt_off_rounded, size: 16),
                      label: const Text('Xem tất cả khối & tuần'),
                    ),
                  ],
                ],
              ),
            )
          else
            ...filtered.map((it) => _buildGiaoAnCard(it, isReview: false, isDark: isDark)),
        ],
      ),
    );
  }

  Widget _buildKpiChip(String label, int count, String key, Color color) {
    final active = _statusFilterMine == key;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => setState(() => _statusFilterMine = key),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active ? color : color.withValues(alpha: 0.11),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: active ? 1 : 0.35)),
          ),
          child: Text(
            '$label ($count)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : color,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildApprovalStatTile({
    required String label,
    String? subLabel,
    required int count,
    required String filterKey,
    required Color color,
  }) {
    final active = _statusFilterMine == filterKey;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() {
        _statusFilterMine = active ? 'all' : filterKey;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        decoration: BoxDecoration(
          color: active ? color : color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: active ? 1 : 0.30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: active ? Colors.white : color,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : color,
              ),
            ),
            if (subLabel != null)
              Text(
                subLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  color: active ? Colors.white.withValues(alpha: 0.9) : color.withValues(alpha: 0.8),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildApprovalStepPill(String role, String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            '$role: $text',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 1: DUYỆT TỔ BỘ MÔN
  // =========================================================================
  Widget _buildReviewTab(bool isDark, ColorScheme cs) {
    final unsignedTtCount = _reviewItems
        .where((it) => (it['ks_status_tt'] ?? '0').toString() != '2')
        .length;
    final filtered = _reviewItems.where((it) {
      if (_reviewOnlyUnsigned && (it['ks_status_tt'] ?? '0').toString() == '2') {
        return false;
      }
      if (_searchReview.isNotEmpty) {
        final q = _searchReview.toLowerCase();
        final hay =
            '${it['ho_ten'] ?? ''} ${it['ten'] ?? ''} ${it['lecture_content'] ?? ''} ${it['mon_hoc'] ?? ''} ${it['lop_hoc'] ?? ''}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: _loadReviewItems,
      child: ListView(
        padding: EdgeInsets.fromLTRB(12, 10, 12, _selectedReviewIds.isNotEmpty ? 84 : 24),
        children: [
          // Filter bar for Review
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _reviewStatus,
                  decoration: const InputDecoration(
                    labelText: 'Trạng thái',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: '3', child: Text('Chờ TT kiểm tra', style: TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: '5', child: Text('Chờ BGH kiểm tra', style: TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: '1', child: Text('Đã duyệt', style: TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: 'all', child: Text('Tất cả', style: TextStyle(fontSize: 12.5))),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _reviewStatus = v);
                    _loadReviewItems();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: (_reviewGvId == '0' ||
                          _teachersWithGa.any((t) => (t['gv_id'] ?? '0').toString() == _reviewGvId))
                      ? _reviewGvId
                      : '0',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Giáo viên',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: '0', child: Text('Tất cả GV', style: TextStyle(fontSize: 12.5))),
                    ..._teachersWithGa.map((t) => DropdownMenuItem(
                          value: (t['gv_id'] ?? '0').toString(),
                          child: Text(
                            (t['ho_ten'] ?? t['gv_id']).toString(),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        )),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _reviewGvId = v);
                    _loadReviewItems();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              FilterChip(
                selected: !_reviewOnlyUnsigned,
                label: Text(
                  'Tất cả (${_reviewItems.length})',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                onSelected: (_) => setState(() => _reviewOnlyUnsigned = false),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 8),
              FilterChip(
                selected: _reviewOnlyUnsigned,
                selectedColor: const Color(0xFF7C3AED).withValues(alpha: 0.22),
                checkmarkColor: const Color(0xFF7C3AED),
                label: Text(
                  'Chưa ký số TT ($unsignedTtCount)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _reviewOnlyUnsigned ? const Color(0xFF7C3AED) : null,
                  ),
                ),
                onSelected: (v) => setState(() => _reviewOnlyUnsigned = v),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchReviewCtrl,
                  decoration: InputDecoration(
                    hintText: 'Tìm giáo viên, tên bài, môn...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onChanged: (v) => setState(() => _searchReview = v.trim()),
                ),
              ),
              const SizedBox(width: 8),
              if (filtered.isNotEmpty)
                ActionChip(
                  avatar: const Icon(Icons.select_all_rounded, size: 16),
                  label: Text(
                    _selectedReviewIds.length == filtered.length ? 'Bỏ chọn' : 'Chọn hết',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () {
                    setState(() {
                      if (_selectedReviewIds.length == filtered.length) {
                        _selectedReviewIds.clear();
                      } else {
                        for (final it in filtered) {
                          _selectedReviewIds.add((it['id'] ?? '').toString());
                        }
                      }
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loadingReview)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  'Không có giáo án Tổ BM nào ở trạng thái này.',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
            )
          else
            ...filtered.map((it) => _buildGiaoAnCard(it, isReview: true, isDark: isDark)),
        ],
      ),
    );
  }

  // =========================================================================
  // LESSON PLAN CARD
  // =========================================================================
  Widget _buildGiaoAnCard(
    Map<String, dynamic> it, {
    required bool isReview,
    required bool isDark,
  }) {
    final id = (it['id'] ?? '').toString();
    final st = (it['status'] ?? '').toString();
    final stColor = _statusColor(st);
    final selectedSet = isReview ? _selectedReviewIds : _selectedMineIds;
    final isSelected = selectedSet.contains(id);
    final gvSigned = (it['ks_status_gv'] ?? '0').toString() == '2';
    final ttSigned = (it['ks_status_tt'] ?? '0').toString() == '2';
    final htSigned = (it['ks_status_ht'] ?? '0').toString() == '2';
    final ten = (it['ten'] ?? 'Giáo án').toString();
    final lecture = (it['lecture_content'] ?? '').toString().trim();
    final mon = (it['mon_hoc'] ?? '').toString();
    final lop = (it['lop_hoc'] ?? '').toString();
    final tuan = (it['tuan_display'] ?? 'Tuần ${it['tuan'] ?? ''}').toString();
    final fromT = (it['from_time'] ?? '').toString();
    final toT = (it['to_time'] ?? '').toString();
    final tietLabel = fromT.isNotEmpty
        ? (toT.isNotEmpty && toT != fromT ? 'Tiết $fromT–$toT' : 'Tiết $fromT')
        : '';
    final fileName = (it['file_name'] ?? '').toString();
    final gvName = (it['ho_ten'] ?? '').toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isSelected
              ? const Color(0xFF10B981)
              : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45),
          width: isSelected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onLongPress: () {
          setState(() {
            if (isSelected) {
              selectedSet.remove(id);
            } else {
              selectedSet.add(id);
            }
          });
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: isSelected,
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) {
                      setState(() {
                        if (v == true) {
                          selectedSet.add(id);
                        } else {
                          selectedSet.remove(id);
                        }
                      });
                    },
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                ten,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: stColor.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _statusLabel(st),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: stColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        if (isReview && gvName.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              'GV: $gvName',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0068B7),
                              ),
                            ),
                          ),
                        Text(
                          [
                            if (mon.isNotEmpty) mon,
                            if (lop.isNotEmpty) 'Lớp $lop',
                            tuan,
                            if (tietLabel.isNotEmpty) tietLabel,
                          ].join(' • '),
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (lecture.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            lecture,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                        if (!isReview) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (st == '5' || st == '1' || st == '10' || ttSigned)
                                _buildApprovalStepPill(
                                  'Tổ CM',
                                  'Đã duyệt',
                                  const Color(0xFF059669),
                                  Icons.check_circle_rounded,
                                )
                              else if (st == '6')
                                _buildApprovalStepPill(
                                  'Tổ CM',
                                  'Từ chối',
                                  const Color(0xFFDC2626),
                                  Icons.cancel_rounded,
                                )
                              else if (st == '3')
                                _buildApprovalStepPill(
                                  'Tổ CM',
                                  'Chờ duyệt',
                                  const Color(0xFFD97706),
                                  Icons.hourglass_top_rounded,
                                )
                              else
                                _buildApprovalStepPill(
                                  'Tổ CM',
                                  'Chưa gửi',
                                  const Color(0xFF64748B),
                                  Icons.edit_note_rounded,
                                ),
                              if (st == '1' || st == '10' || htSigned)
                                _buildApprovalStepPill(
                                  'BGH',
                                  'Đã duyệt',
                                  const Color(0xFF059669),
                                  Icons.verified_rounded,
                                )
                              else if (st == '2')
                                _buildApprovalStepPill(
                                  'BGH',
                                  'Từ chối',
                                  const Color(0xFFDC2626),
                                  Icons.cancel_rounded,
                                )
                              else if (st == '5')
                                _buildApprovalStepPill(
                                  'BGH',
                                  'Chờ duyệt',
                                  const Color(0xFF2563EB),
                                  Icons.hourglass_top_rounded,
                                )
                              else
                                _buildApprovalStepPill(
                                  'BGH',
                                  'Chưa duyệt',
                                  const Color(0xFF64748B),
                                  Icons.schedule_rounded,
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 6),
                        // File + Ký số progress badges
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (fileName.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.red.withValues(alpha: 0.09),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.picture_as_pdf_rounded,
                                        size: 13, color: Colors.red),
                                    const SizedBox(width: 4),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 165),
                                      child: Text(
                                        fileName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            _buildSignBadge('GV', gvSigned),
                            _buildSignBadge('TT', ttSigned),
                            _buildSignBadge('BGH', htSigned),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Quick action buttons
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (fileName.isNotEmpty)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: _busyAction ? null : () => _previewPdf(it, isTt: isReview),
                      icon: const Icon(Icons.visibility_rounded, size: 15),
                      label: const Text('Xem PDF', style: TextStyle(fontSize: 12)),
                    ),
                  if (!isReview) ...[
                    if (!gvSigned && fileName.isNotEmpty)
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _busyAction ? null : () => _signSmartCa([id], isTt: false),
                        icon: const Icon(Icons.verified_rounded, size: 15),
                        label: const Text('Ký số', style: TextStyle(fontSize: 12)),
                      ),
                    if (st == '4' || st == '2' || st == '6')
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: const Color(0xFF0068B7),
                        ),
                        onPressed: _busyAction ? null : () => _submitGiaoAn([id]),
                        icon: const Icon(Icons.send_rounded, size: 14),
                        label: const Text('Gửi duyệt', style: TextStyle(fontSize: 12)),
                      ),
                    if ((st == '3' && !ttSigned) || (st == '5' && !htSigned))
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _busyAction ? null : () => _cancelSubmit(id, ten),
                        icon: const Icon(Icons.undo_rounded, size: 15),
                        label: const Text('Hủy gửi', style: TextStyle(fontSize: 12)),
                      ),
                    if (st == '4' || st == '2' || st == '6')
                      IconButton(
                        tooltip: 'Sửa thông tin',
                        visualDensity: VisualDensity.compact,
                        onPressed: _busyAction ? null : () => _openCreateOrEditSheet(existing: it),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                    if (st == '4' || st == '2' || st == '6')
                      IconButton(
                        tooltip: 'Xóa',
                        visualDensity: VisualDensity.compact,
                        color: Colors.red.shade600,
                        onPressed: _busyAction ? null : () => _deleteGiaoAn([id]),
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      ),
                  ] else ...[
                    if (st == '3') ...[
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: const Color(0xFF059669),
                        ),
                        onPressed: _busyAction
                            ? null
                            : () => _openReviewDialog([id], defaultStatus: 1),
                        icon: const Icon(Icons.check_rounded, size: 15),
                        label: const Text('Duyệt', style: TextStyle(fontSize: 12)),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: Colors.red.shade600,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _busyAction
                            ? null
                            : () => _openReviewDialog([id], defaultStatus: 2),
                        icon: const Icon(Icons.close_rounded, size: 15),
                        label: const Text('Từ chối', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                    if (!ttSigned && fileName.isNotEmpty)
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _busyAction ? null : () => _signSmartCa([id], isTt: true),
                        icon: const Icon(Icons.verified_rounded, size: 15),
                        label: const Text('Ký số TT', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSignBadge(String role, bool signed) {
    final c = signed ? const Color(0xFF059669) : Colors.grey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        signed ? '$role ✓' : '$role –',
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c),
      ),
    );
  }

  // =========================================================================
  // TAB 2: TỔNG QUAN, KIỂM TRA THIẾU TUẦN & NHẬN XÉT TT/BGH
  // =========================================================================
  Widget _buildOverviewTab(bool isDark, ColorScheme cs) {
    final curWeek = _detectCurrentWeekNum();
    final missingCur = _findMissingSubjectsForWeek(curWeek);
    final missingNext = _findMissingSubjectsForWeek(curWeek + 1);
    final smartCaReady = _smartCa['ready'] == true;
    final smartCaValid = (_smartCa['validRange'] ?? '').toString();

    return RefreshIndicator(
      onRefresh: () async {
        await _loadMyItems();
        await _loadComments();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: [
          // 1. Kiểm tra tiến độ nộp tuần hiện tại & tuần tới
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.event_available_rounded, color: Color(0xFF10B981)),
                      SizedBox(width: 8),
                      Text(
                        'Kiểm tra thiếu giáo án theo tuần',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildWeekCheckRow('Tuần $curWeek (Hiện tại)', missingCur),
                  const SizedBox(height: 8),
                  _buildWeekCheckRow('Tuần ${curWeek + 1} (Tuần tới)', missingNext),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          // 2. Nhận xét của Tổ trưởng & BGH theo tháng
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.rate_review_rounded, color: Color(0xFF0068B7)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Nhận xét của Tổ trưởng & BGH',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                        ),
                      ),
                      DropdownButton<int>(
                        value: _commentMonth,
                        isDense: true,
                        underline: const SizedBox.shrink(),
                        items: List.generate(
                          12,
                          (i) => DropdownMenuItem(
                            value: i + 1,
                            child: Text('Tháng ${i + 1}', style: const TextStyle(fontSize: 13)),
                          ),
                        ),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _commentMonth = v);
                          _loadComments();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_loadingComments)
                    const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
                  else if (_commentBlocks.isEmpty)
                    Text(
                      'Chưa có nhận xét nào trong tháng $_commentMonth.',
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    )
                  else
                    ..._commentBlocks.map((b) {
                      final lbl = (b['label'] ?? 'Nhận xét').toString();
                      final content = (b['content'] ?? '').toString();
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(lbl,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                            const SizedBox(height: 4),
                            Text(
                              content.isEmpty ? '(Chưa có nội dung)' : content,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          // 3. Thông tin cấu hình trường & Ký số SmartCA
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.shield_outlined, color: Color(0xFF7C3AED)),
                      SizedBox(width: 8),
                      Text(
                        'Cấu hình trường & Chữ ký số',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildInfoLine(
                    'Quy trình duyệt',
                    _isShire ? '2 cấp (Tổ chuyên môn → BGH)' : '1 cấp',
                  ),
                  _buildInfoLine(
                    'Giới hạn thời gian nộp',
                    _shire['submit_ga_time'] == true
                        ? 'Có giới hạn (${_shire['submit_ga_time_from'] ?? ''} – ${_shire['submit_ga_time_to'] ?? ''})'
                        : 'Không giới hạn giờ nộp',
                  ),
                  _buildInfoLine(
                    'VNPT SmartCA',
                    smartCaReady
                        ? 'Sẵn sàng${smartCaValid.isNotEmpty ? ' (Hiệu lực: $smartCaValid)' : ''}'
                        : 'Chưa kết nối chứng thư số',
                  ),
                  _buildInfoLine(
                    'Dung lượng lưu trữ',
                    _outOfSpace ? 'Cảnh báo sắp đầy' : 'Ổn định',
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: widget.onOpenVnEduWeb,
                    icon: const Icon(Icons.open_in_browser_rounded, size: 17),
                    label: const Text('Mở giao diện Giáo án đầy đủ trên Web vnEdu'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekCheckRow(String label, List<String> missing) {
    final ok = missing.isEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
          size: 18,
          color: ok ? const Color(0xFF059669) : Colors.orange.shade700,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              Text(
                ok ? 'Đã đủ giáo án theo lịch dạy.' : 'Còn thiếu: ${missing.join(', ')}',
                style: TextStyle(
                  fontSize: 12,
                  color: ok ? const Color(0xFF059669) : Colors.orange.shade800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoLine(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              k,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(v, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
