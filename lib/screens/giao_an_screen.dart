import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auto_activity_log_service.dart';
import '../services/offline_cache_service.dart';

class GiaoAnSettings {
  static const String storageKey = 'dnt_giao_an_settings_v1';

  final bool autoNotifyPending;
  final bool autoCheckMissingWeek;
  final bool autoOpenSmartCa;
  final bool autoSkipOversizeSign;
  final bool autoSubmitAfterSign;
  final bool autoFillPpct;

  const GiaoAnSettings({
    this.autoNotifyPending = true,
    this.autoCheckMissingWeek = true,
    this.autoOpenSmartCa = true,
    this.autoSkipOversizeSign = true,
    this.autoSubmitAfterSign = false,
    this.autoFillPpct = true,
  });

  GiaoAnSettings copyWith({
    bool? autoNotifyPending,
    bool? autoCheckMissingWeek,
    bool? autoOpenSmartCa,
    bool? autoSkipOversizeSign,
    bool? autoSubmitAfterSign,
    bool? autoFillPpct,
  }) {
    return GiaoAnSettings(
      autoNotifyPending: autoNotifyPending ?? this.autoNotifyPending,
      autoCheckMissingWeek: autoCheckMissingWeek ?? this.autoCheckMissingWeek,
      autoOpenSmartCa: autoOpenSmartCa ?? this.autoOpenSmartCa,
      autoSkipOversizeSign: autoSkipOversizeSign ?? this.autoSkipOversizeSign,
      autoSubmitAfterSign: autoSubmitAfterSign ?? this.autoSubmitAfterSign,
      autoFillPpct: autoFillPpct ?? this.autoFillPpct,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoNotifyPending': autoNotifyPending,
        'autoCheckMissingWeek': autoCheckMissingWeek,
        'autoOpenSmartCa': autoOpenSmartCa,
        'autoSkipOversizeSign': autoSkipOversizeSign,
        'autoSubmitAfterSign': autoSubmitAfterSign,
        'autoFillPpct': autoFillPpct,
      };

  factory GiaoAnSettings.fromJson(Map<String, dynamic> json) {
    return GiaoAnSettings(
      autoNotifyPending: json['autoNotifyPending'] != false,
      autoCheckMissingWeek: json['autoCheckMissingWeek'] != false,
      autoOpenSmartCa: json['autoOpenSmartCa'] != false,
      autoSkipOversizeSign: json['autoSkipOversizeSign'] != false,
      autoSubmitAfterSign: json['autoSubmitAfterSign'] == true,
      autoFillPpct: json['autoFillPpct'] != false,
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
}

class GiaoAnScreen extends StatefulWidget {
  final int openTrigger;
  final OfflineDashboardData dashboardData;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;

  const GiaoAnScreen({
    super.key,
    required this.openTrigger,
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

  bool _loadingInit = true;
  bool _loadingList = false;
  bool _loadingReview = false;
  bool _loadingComments = false;
  bool _busyAction = false;
  String? _errorMsg;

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

  // Filters - Review
  String _reviewTbmId = '0';
  String _reviewGvId = '0';
  String _reviewStatus = '3'; // default: Chờ Tổ trưởng kiểm tra
  String _searchReview = '';
  final Set<String> _selectedReviewIds = {};

  // Comments tab
  int _commentMonth = DateTime.now().month;
  String _commentTbmId = '0';

  final TextEditingController _searchMineCtrl = TextEditingController();
  final TextEditingController _searchReviewCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettingsAndInit();
  }

  @override
  void didUpdateWidget(covariant GiaoAnScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      _loadAll(silent: _myItems.isNotEmpty);
    }
  }

  @override
  void dispose() {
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
    if (!silent && mounted) {
      setState(() {
        _loadingInit = true;
        _errorMsg = null;
      });
    }
    try {
      final initRes = await widget.onBridgeCall('MOBILE_GADT_INIT', {});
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

  Future<void> _loadMyItems() async {
    if (mounted) setState(() => _loadingList = true);
    try {
      final res = await widget.onBridgeCall('MOBILE_GADT_LIST', {
        'mode': 'mine',
        'cap': int.tryParse(_capHoc) ?? 2,
        'limit': 150,
      });
      if (mounted) {
        setState(() {
          if (res['ok'] == true) {
            _myItems = _asMapList(res['items']);
            _selectedMineIds.removeWhere(
              (id) => !_myItems.any((e) => (e['id'] ?? '').toString() == id),
            );
          }
          _loadingList = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingList = false);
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

  /// So sánh các môn+khối có trong lịch dạy (hoặc danh sách giáo án cũ) với giáo án đã nộp của tuần [weekNum].
  List<String> _findMissingSubjectsForWeek(int weekNum) {
    if (weekNum <= 0) return [];
    final expected = <String>{};
    for (final l in widget.dashboardData.lessons) {
      final mon = l.mon.trim();
      final khoiM = RegExp(r'^(\d+)').firstMatch(l.lop.trim());
      if (mon.isNotEmpty && khoiM != null) {
        expected.add('$mon (Khối ${khoiM.group(1)})');
      }
    }
    if (expected.isEmpty) {
      for (final it in _myItems) {
        final mon = (it['mon_hoc'] ?? '').toString().trim();
        final khoi = (it['khoi_id'] ?? '').toString().trim();
        if (mon.isNotEmpty && khoi.isNotEmpty) {
          expected.add('$mon (Khối $khoi)');
        }
      }
    }
    if (expected.isEmpty) return [];

    final covered = <String>{};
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
        covered.add('$mon (Khối $khoi)');
      }
    }
    final missing = expected.where((e) => !covered.contains(e)).toList()..sort();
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
        _settings.autoOpenSmartCa
            ? 'Đang gửi yêu cầu ký số SmartCA (${ids.length} giáo án) & mở app VNPT SmartCA...'
            : 'Đang gửi yêu cầu ký số SmartCA (${ids.length} giáo án)... Hãy xác nhận trên VNPT SmartCA.',
      );

      final signFuture = widget.onBridgeCall('MOBILE_GADT_SIGN_SMARTCA', {
        'ids': ids,
        'tt': isTt ? 1 : 0,
        'skipOversize': _settings.autoSkipOversizeSign,
      });

      if (_settings.autoOpenSmartCa) {
        Future.delayed(const Duration(milliseconds: 1400), () {
          widget.onBridgeCall('MOBILE_OPEN_SMARTCA_APP', {});
        });
      }

      final res = await signFuture;

      if (_settings.autoOpenSmartCa) {
        unawaited(widget.onBridgeCall('MOBILE_BRING_APP_TO_FOREGROUND', {}));
      }

      if (res['ok'] == true) {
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
            return (item['status'] ?? '').toString() == '4';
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
              _showSnack('Đã ký số $signedCount giáo án (gửi duyệt tự động lỗi).');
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
        _showSnack('Không tải được nội dung PDF giáo án.', isError: true);
        return;
      }
      final b64 = pdfRes['base64'].toString();
      final renderRes = await widget.onBridgeCall('RENDER_PDF_PAGES', {
        'base64': b64,
        'maxPages': 20,
      });
      if (mounted) Navigator.pop(context);
      final pages = (renderRes['pages'] is List)
          ? (renderRes['pages'] as List).map((e) => e.toString()).toList()
          : <String>[];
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
                      await f.writeAsBytes(base64Decode(b64));
                      await Share.shareXFiles([XFile(f.path)], text: title);
                    } catch (e) {
                      _showSnack('Lỗi chia sẻ tệp: $e', isError: true);
                    }
                  },
                ),
              ],
            ),
            body: pages.isEmpty
                ? const Center(child: Text('Không hiển thị được trang PDF. Hãy dùng nút Chia sẻ ở góc trên để mở.'))
                : InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(10),
                      itemCount: pages.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, idx) {
                        final bytes = base64Decode(pages[idx]);
                        return Card(
                          elevation: 2,
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              Image.memory(bytes, fit: BoxFit.contain),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Text(
                                  'Trang ${idx + 1} / ${pages.length}',
                                  style: const TextStyle(fontSize: 11, color: Colors.grey),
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
    bool fetchingPpct = false;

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

            Future<void> autoFetchPpct() async {
              if (fromTimeCtrl.text.trim().isEmpty) return;
              setModalState(() => fetchingPpct = true);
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
              setModalState(() {
                fetchingPpct = false;
                final txt = (res['lectureContent'] ?? '').toString().trim();
                if (txt.isNotEmpty) {
                  lectureCtrl.text = txt;
                }
              });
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
                              if (v != null) setModalState(() => selectedMon = v);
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
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: lectureCtrl,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Tên bài dạy (PPCT)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          tooltip: 'Tự lấy tên bài từ PPCT',
                          onPressed: fetchingPpct ? null : autoFetchPpct,
                          icon: fetchingPpct
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.auto_fix_high_rounded),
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

  Future<void> _openSettingsSheet() async {
    GiaoAnSettings temp = _settings;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> update(GiaoAnSettings next) async {
              setModalState(() => temp = next);
              setState(() => _settings = next);
              await GiaoAnSettings.save(next);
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
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tùy chọn tự động',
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
                      : _buildOverviewTab(isDark, cs)),
            ),
          ],
        ),

        // Floating batch action bar (Mine)
        if (_subTab == 0 && _selectedMineIds.isNotEmpty)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _buildBatchBar(
              count: _selectedMineIds.length,
              onClear: () => setState(() => _selectedMineIds.clear()),
              actions: [
                FilledButton.tonalIcon(
                  onPressed: _busyAction ? null : () => _submitGiaoAn(_selectedMineIds.toList()),
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: const Text('Gửi duyệt'),
                ),
                FilledButton.icon(
                  onPressed: _busyAction
                      ? null
                      : () => _signSmartCa(_selectedMineIds.toList(), isTt: false),
                  icon: const Icon(Icons.verified_rounded, size: 16),
                  label: const Text('Ký số'),
                ),
                IconButton(
                  tooltip: 'Xóa đã chọn',
                  color: Colors.red.shade600,
                  onPressed: _busyAction ? null : () => _deleteGiaoAn(_selectedMineIds.toList()),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
          ),

        // Floating batch action bar (Review)
        if (_subTab == 1 && _canReview && _selectedReviewIds.isNotEmpty)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _buildBatchBar(
              count: _selectedReviewIds.length,
              onClear: () => setState(() => _selectedReviewIds.clear()),
              actions: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                  onPressed: _busyAction
                      ? null
                      : () => _openReviewDialog(_selectedReviewIds.toList(), defaultStatus: 1),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Duyệt'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _busyAction
                      ? null
                      : () => _signSmartCa(_selectedReviewIds.toList(), isTt: true),
                  icon: const Icon(Icons.verified_rounded, size: 16),
                  label: const Text('Ký TT'),
                ),
                IconButton(
                  tooltip: 'Từ chối',
                  color: Colors.red.shade600,
                  onPressed: _busyAction
                      ? null
                      : () => _openReviewDialog(_selectedReviewIds.toList(), defaultStatus: 2),
                  icon: const Icon(Icons.cancel_outlined),
                ),
              ],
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
    int pendingCount = 0;
    int approvedCount = 0;
    int rejectedCount = 0;
    int unsignedCount = 0;
    for (final it in _myItems) {
      final st = (it['status'] ?? '').toString();
      if (st == '4') draftCount++;
      if (st == '3' || st == '5') pendingCount++;
      if (st == '1' || st == '10') approvedCount++;
      if (st == '2' || st == '6') rejectedCount++;
      if ((it['ks_status_gv'] ?? '0').toString() != '2') unsignedCount++;
    }

    final filtered = _myItems.where((it) {
      final st = (it['status'] ?? '').toString();
      if (_statusFilterMine == 'draft' && st != '4') return false;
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

    final curWeek = _detectCurrentWeekNum();
    final missingCurWeek = _settings.autoCheckMissingWeek
        ? _findMissingSubjectsForWeek(curWeek)
        : <String>[];

    return RefreshIndicator(
      onRefresh: _loadMyItems,
      child: ListView(
        padding: EdgeInsets.fromLTRB(12, 10, 12, _selectedMineIds.isNotEmpty ? 84 : 24),
        children: [
          // KPI interactive filter strip
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildKpiChip('Tất cả', _myItems.length, 'all', const Color(0xFF0068B7)),
                _buildKpiChip('Đang soạn', draftCount, 'draft', const Color(0xFF64748B)),
                _buildKpiChip('Chờ duyệt', pendingCount, 'pending', const Color(0xFFD97706)),
                _buildKpiChip('Đã duyệt', approvedCount, 'approved', const Color(0xFF059669)),
                _buildKpiChip('Từ chối', rejectedCount, 'rejected', const Color(0xFFDC2626)),
                _buildKpiChip('Chưa ký số', unsignedCount, 'unsigned', const Color(0xFF7C3AED)),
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
                  value: _khoiFilterMine,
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
                  value: _tuanFilterMine,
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
          else if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  'Không có giáo án nào khớp bộ lọc.',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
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

  // =========================================================================
  // TAB 1: DUYỆT TỔ BỘ MÔN
  // =========================================================================
  Widget _buildReviewTab(bool isDark, ColorScheme cs) {
    final filtered = _reviewItems.where((it) {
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
                  value: _reviewGvId,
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
