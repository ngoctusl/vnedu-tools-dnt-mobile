import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';
import '../services/app_shared_data_store.dart';
import '../widgets/bgh_education_stats_tab.dart';
import '../widgets/bgh_batch_transfer_sign_tab.dart';
import '../widgets/bgh_pcgd_manager_tab.dart';

/// Trung tâm Điều hành BGH & Tổ CM 2.1 (Gói BGH — gộp Tổ trưởng/Tổ phó + BGH + Admin trường):
/// - 100% API xác thực nguyên văn trên vnEdu v5 + cầu mở nhanh 1 chạm các phân hệ ExtJS
/// - Tab 1: Giám sát nhập điểm toàn trường (`getTkTinhHinhNhapDiem`, `getGSDiemGV`)
/// - Tab 2: Tổ CM (TT/TP): Tổng quan duyệt GA tổ (`tongquantt`, `dsGiaoVienTbm`), LBG ủy quyền tổ (`getListGvUyQuyenByTo`)
/// - Tab 3: Phê duyệt nhanh (`getPheDuyetSochunhiem`, `approveBghRecord` cho SCN/Đổi tên/GA/KHCN)
/// - Tab 4: Phân công GD (`edu.pcgd.getList`), TT25/Kết chuyển, Đồng bộ MOET & Cổng mở nhanh Nghỉ phép/Kỳ thi
/// - Tab 5: Công tắc Khóa/Mở sổ nhanh, Nhật ký hệ thống (`activity_log.searchResult`) & Khôi phục HS lỡ xóa
class BghDashboardScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;
  final VoidCallback? onOpenSubstituteSearch;
  final VoidCallback? onOpenKySoSmartCa;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;

  const BghDashboardScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
    this.onOpenSubstituteSearch,
    this.onOpenKySoSmartCa,
    required this.onOpenVnEduModule,
  });

  @override
  State<BghDashboardScreen> createState() => _BghDashboardScreenState();
}

class _BghDashboardScreenState extends State<BghDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _hocKy = AppSharedDataStore.instance.hocKy;
  int _capHoc = AppSharedDataStore.instance.capHoc; // 1: Tiểu học, 2: THCS, 3: THPT
  bool _loading = false;
  int _seenDomainVer = -1;
  int _currentDomainVer() {
    final s = AppSharedDataStore.instance;
    return s.domainVersion(SharedDataDomain.bgh) +
        s.domainVersion(SharedDataDomain.giaoAn) +
        s.domainVersion(SharedDataDomain.lbg) +
        s.domainVersion(SharedDataDomain.gvbm) +
        s.domainVersion(SharedDataDomain.gvcn);
  }
  bool _hasLoaded = false;
  bool _busyAction = false;
  String? _error;

  List<Map<String, dynamic>> _tkNhapDiem = [];
  List<Map<String, dynamic>> _gsDiemGv = [];
  List<Map<String, dynamic>> _tongQuanTt = [];
  List<Map<String, dynamic>> _dsGvTbm = [];
  List<Map<String, dynamic>> _lbgUyQuyenTo = [];
  List<Map<String, dynamic>> _pheDuyetScn = [];
  List<Map<String, dynamic>> _pcgd = [];
  List<Map<String, dynamic>> _activityLogs = [];
  dynamic _gadtHt;
  dynamic _tt25;
  dynamic _ketChuyen;

  final TextEditingController _logSearchCtrl = TextEditingController();

  void _hydrateFromStore(AppSharedDataStore st) {
    final res = st.bghDashboardData;
    if (res.isEmpty || res['ok'] != true) return;
    _hasLoaded = true;
    _tkNhapDiem = _asMaps(res['tkNhapDiem']);
    _gsDiemGv = _asMaps(res['gsDiemGv']);
    _gadtHt = res['gadtHt'];
    _tongQuanTt = _asMaps(res['tongQuanTt']);
    _dsGvTbm = _asMaps(res['dsGvTbm']);
    _lbgUyQuyenTo = _asMaps(res['lbgUyQuyenTo']);
    _pheDuyetScn = _asMaps(res['pheDuyetScn']);
    _pcgd = _asMaps(res['pcgd']);
    _tt25 = res['tt25'];
    _ketChuyen = res['ketChuyen'];
  }

  static const int _kTabIndex = 24;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  bool _needsReload = false;
  bool _storeListenerAttached = false;

  void _resetScrollToTop() {
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      if (!_loading) _loadDashboard();
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    final ctxChanged = _lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _hocKy != st.hocKy ||
        _capHoc != st.capHoc;
    if (ctxChanged) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _hocKy = st.hocKy;
      _capHoc = st.capHoc;
      _hasLoaded = false;
      _tkNhapDiem = [];
      _gsDiemGv = [];
      _tongQuanTt = [];
      _dsGvTbm = [];
      _lbgUyQuyenTo = [];
      _pheDuyetScn = [];
      _pcgd = [];
      _error = null;
      setState(() {});
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      if (!_loading && widget.openTrigger > 0) {
        _loadDashboard();
      }
      return;
    }
    if (!_hasLoaded && st.bghDashboardData.isNotEmpty) {
      _hydrateFromStore(st);
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 6, vsync: this);
    final st = AppSharedDataStore.instance;
    _hocKy = st.hocKy;
    _capHoc = st.capHoc;
    _lastStoreEpoch = st.sessionEpoch;
    _lastStoreNamHoc = st.namHoc;
    _hydrateFromStore(st);
    st.addTabListener(_onActiveTabChanged);
    st.ensurePrefsLoaded().then((_) {
      if (!mounted) return;
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      if (_hocKy != st.hocKy || _capHoc != st.capHoc) {
        setState(() {
          _hocKy = st.hocKy;
          _capHoc = st.capHoc;
        });
      }
      if (!_storeListenerAttached) {
        st.addListener(_onSharedStoreChanged);
        _storeListenerAttached = true;
      }
    });
  }

  @override
  void didUpdateWidget(covariant BghDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      final ver = _currentDomainVer();
      final dirty = _seenDomainVer >= 0 && ver != _seenDomainVer;
      if ((_needsReload || _tkNhapDiem.isEmpty || dirty) && !_loading) {
        if (_needsReload) {
          _needsReload = false;
          _resetScrollToTop();
        }
        _seenDomainVer = ver;
        _loadDashboard();
      }
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    if (_storeListenerAttached) {
      AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    }
    _tabCtrl.dispose();
    _logSearchCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadDashboard({bool force = false}) async {
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    Map<String, dynamic> res;
    try {
      final st = AppSharedDataStore.instance;
      res = await VnEduV2ApiService.fetchBghSchoolDashboard(
        widget.getWebController(),
        hocKy: _hocKy,
        capHoc: _capHoc,
        tuTuan: st.tuTuan,
        denTuan: st.denTuan,
        force: force,
      );
    } catch (e) {
      if (mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch) {
        setState(() {
          _loading = false;
          _error = 'Lỗi tải dữ liệu giám sát toàn trường: $e';
        });
      }
      return;
    } finally {
      if (mounted && AppSharedDataStore.instance.sessionEpoch != reqEpoch && _loading) {
        setState(() => _loading = false);
      }
    }
    if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
    if (res['ok'] != true) {
      setState(() {
        _loading = false;
        _error = (res['error'] ?? 'Không tải được dữ liệu giám sát toàn trường.').toString();
      });
      return;
    }
    setState(() {
      _loading = false;
      _hasLoaded = true;
      _tkNhapDiem = _asMaps(res['tkNhapDiem']);
      _gsDiemGv = _asMaps(res['gsDiemGv']);
      _gadtHt = res['gadtHt'];
      _tongQuanTt = _asMaps(res['tongQuanTt']);
      _dsGvTbm = _asMaps(res['dsGvTbm']);
      _lbgUyQuyenTo = _asMaps(res['lbgUyQuyenTo']);
      _pheDuyetScn = _asMaps(res['pheDuyetScn']);
      _pcgd = _asMaps(res['pcgd']);
      _tt25 = res['tt25'];
      _ketChuyen = res['ketChuyen'];
    });
    AppSharedDataStore.instance.ingestBghDashboard(res);
  }

  List<Map<String, dynamic>> _buildBghRedAlertItems() {
    final st = AppSharedDataStore.instance;
    final items = <Map<String, dynamic>>[];

    if (st.unsignedSdbCount > 0) {
      items.add({
        'label': 'Sổ đầu bài chưa ký',
        'count': st.unsignedSdbCount,
        'detail': '${st.unsignedSdbCount} tiết SĐB chưa ký xác nhận',
        'level': 'red',
        'tabIndex': -1,
      });
    }
    if (st.kySoTotalPending > 0) {
      final parts = <String>[
        if (st.kySoBghPending > 0) 'BGH: ${st.kySoBghPending}',
        if (st.kySoGvcnReady > 0) 'GVCN: ${st.kySoGvcnReady}',
        if (st.kySoGvbmPending > 0) 'GVBM: ${st.kySoGvbmPending}',
      ];
      items.add({
        'label': 'Ký số SĐB chờ xử lý',
        'count': st.kySoTotalPending,
        'detail': parts.join(' • '),
        'level': 'red',
        'tabIndex': -1,
      });
    }
    if (st.giaoAnTotalPending > 0) {
      final parts = <String>[
        if (st.giaoAnPendingReview > 0) 'Chờ duyệt: ${st.giaoAnPendingReview}',
        if (st.giaoAnRejected > 0) 'Bị trả: ${st.giaoAnRejected}',
        if (st.giaoAnUnsignedGv > 0) 'Chưa ký: ${st.giaoAnUnsignedGv}',
        if (st.giaoAnDraft > 0) 'Nháp: ${st.giaoAnDraft}',
      ];
      items.add({
        'label': 'Giáo án tồn / chờ duyệt',
        'count': st.giaoAnTotalPending,
        'detail': parts.join(' • '),
        'level': st.giaoAnRejected > 0 ? 'red' : 'orange',
        'tabIndex': 2,
      });
    }
    if (_pheDuyetScn.isNotEmpty) {
      items.add({
        'label': 'Sổ chủ nhiệm chờ phê duyệt',
        'count': _pheDuyetScn.length,
        'detail': '${_pheDuyetScn.length} hồ sơ cần BGH duyệt',
        'level': 'red',
        'tabIndex': 3,
      });
    }
    if (_gsDiemGv.isNotEmpty) {
      items.add({
        'label': 'Cảnh báo tiến độ nhập điểm GV',
        'count': _gsDiemGv.length,
        'detail': '${_gsDiemGv.length} mục giám sát điểm cần đôn đốc',
        'level': 'orange',
        'tabIndex': 0,
      });
    }
    if (st.soKetMissingCount > 0) {
      items.add({
        'label': 'Sơ kết / Nhận xét còn thiếu',
        'count': st.soKetMissingCount,
        'detail': '${st.soKetMissingCount} mục chưa hoàn tất',
        'level': 'orange',
        'tabIndex': -1,
      });
    }
    if (st.lbgMaxApprovedWeek > 0 && st.denTuan > st.lbgMaxApprovedWeek) {
      final lag = st.denTuan - st.lbgMaxApprovedWeek;
      items.add({
        'label': 'Lịch báo giảng chưa duyệt đến Tuần ${st.denTuan}',
        'count': lag,
        'detail': 'BGH mới duyệt đến Tuần ${st.lbgMaxApprovedWeek} (chậm $lag tuần)',
        'level': 'orange',
        'tabIndex': 2,
      });
    }
    return items;
  }

  Future<void> _copyBghRedAlertZalo() async {
    final st = AppSharedDataStore.instance;
    final alerts = _buildBghRedAlertItems();
    final now = DateTime.now();
    final d =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final school = st.effectiveSchoolName.isNotEmpty
        ? st.effectiveSchoolName
        : 'NHÀ TRƯỜNG';
    final buf = StringBuffer()
      ..writeln('BẢNG ĐỎ NHẮC VIỆC CHUYÊN MÔN - $school ($d)')
      ..writeln('Học kỳ $_hocKy • Tuần ${st.tuTuan}-${st.denTuan}:');
    if (alerts.isEmpty) {
      buf.writeln('- Hiện chưa ghi nhận đầu mục tồn đọng cần nhắc.');
    } else {
      for (final a in alerts) {
        buf.writeln('- ${a['label']}: ${a['detail']}');
      }
    }
    if (_gsDiemGv.isNotEmpty) {
      buf.writeln();
      buf.writeln('Danh sách GV cần đôn đốc tiến độ điểm:');
      for (final row in _gsDiemGv.take(15)) {
        final name = (row['ho_ten'] ?? row['ten_gv'] ?? 'GV').toString();
        final lop = (row['ten_lop'] ?? '').toString();
        final mon = (row['ten_mon'] ?? '').toString();
        final tt = (row['trang_thai'] ?? '').toString();
        final parts = [
          if (lop.isNotEmpty) 'Lớp $lop',
          if (mon.isNotEmpty) mon,
          if (tt.isNotEmpty) tt,
        ].join(' • ');
        buf.writeln('  + $name${parts.isNotEmpty ? ' ($parts)' : ''}');
      }
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã copy Bảng đỏ Nhắc việc toàn trường để dán vào nhóm Zalo BGH/Hội đồng!'),
        backgroundColor: Color(0xFF059669),
      ),
    );
  }

  Widget _buildBghRedAlertCard(ColorScheme cs, bool isDark) {
    final alerts = _buildBghRedAlertItems();
    final totalCount = alerts.fold<int>(0, (s, e) => s + ((e['count'] as int?) ?? 0));
    final hasRed = alerts.any((e) => e['level'] == 'red');
    final bannerColor = alerts.isEmpty
        ? Colors.green
        : (hasRed ? Colors.red : Colors.orange);

    return Card(
      color: bannerColor.withOpacity(isDark ? 0.14 : 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: bannerColor.withOpacity(0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  alerts.isEmpty
                      ? Icons.verified_rounded
                      : Icons.notification_important_rounded,
                  color: bannerColor,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    alerts.isEmpty
                        ? 'Bảng đỏ Nhắc việc toàn trường • 0 tồn đọng'
                        : 'Bảng đỏ Nhắc việc toàn trường ($totalCount đầu mục)',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      color: bannerColor,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  onPressed: _copyBghRedAlertZalo,
                  icon: const Icon(Icons.copy_rounded, size: 15),
                  label: const Text('Copy Zalo', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
            if (alerts.isEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Tất cả đầu mục đã đồng bộ (SĐB, Ký số, Giáo án, LBG, Phê duyệt SCN, Tiến độ điểm) đều sạch tồn.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ] else ...[
              const SizedBox(height: 8),
              ...alerts.map((a) {
                final itemColor =
                    a['level'] == 'red' ? Colors.red : Colors.orange;
                final tabIdx = (a['tabIndex'] as int?) ?? -1;
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: tabIdx >= 0 && tabIdx < _tabCtrl.length
                      ? () => _tabCtrl.animateTo(tabIdx)
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: itemColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                a['label'].toString(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                              Text(
                                a['detail'].toString(),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: itemColor.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${a['count']}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              color: itemColor,
                            ),
                          ),
                        ),
                        if (tabIdx >= 0)
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: cs.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _copyListZalo(String header, List<Map<String, dynamic>> rows) async {
    final lines = <String>['$header (${rows.length} mục):'];
    for (final row in rows.take(30)) {
      final name = (row['ho_ten'] ?? row['ten_gv'] ?? row['ten_lop'] ?? row['ten'] ?? 'Mục').toString();
      final detail = (row['ten_mon'] ?? row['ty_le'] ?? row['trang_thai'] ?? row['ghi_chu'] ?? '').toString();
      lines.add('- $name${detail.isNotEmpty ? ': $detail' : ''}');
    }
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã copy danh sách để dán vào nhóm Zalo!')),
    );
  }

  Future<void> _approveItem(String type, String id, String label) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận phê duyệt'),
        content: Text('Phê duyệt "$label" trên hệ thống vnEdu?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Phê duyệt')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busyAction = true);
    final res = await VnEduV2ApiService.approveBghRecord(
      widget.getWebController(),
      type: type,
      id: id,
    );
    if (!mounted) return;
    setState(() => _busyAction = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi phê duyệt "$label" thành công.'
              : 'Phê duyệt chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
  }


  Future<void> _confirmPushMoet(String modType, String label) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Đồng bộ CSDL ngành ($label)'),
        content: Text('Đẩy dữ liệu $label lên hàng đợi đồng bộ CSDL ngành (MOET)?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Đẩy ngay')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busyAction = true);
    final res = await VnEduV2ApiService.pushMoetSync(
      widget.getWebController(),
      moduleType: modType,
    );
    if (!mounted) return;
    setState(() => _busyAction = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã đưa yêu cầu đồng bộ $label vào hàng đợi MOET.'
              : 'Đồng bộ chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
  }

  Future<void> _confirmToggleLock(String target, String label, bool lock) async {
    final actionText = lock ? 'KHÓA' : 'MỞ KHÓA';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xác nhận $actionText $label'),
        content: Text('Bạn chắc chắn muốn $actionText $label (HK $_hocKy) cho toàn trường trên vnEdu?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: lock ? Colors.red : Colors.green),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(actionText),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busyAction = true);
    final res = await VnEduV2ApiService.toggleSchoolLock(
      widget.getWebController(),
      target: target,
      lock: lock,
      hocKy: _hocKy,
    );
    if (!mounted) return;
    setState(() => _busyAction = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi lệnh $actionText $label lên vnEdu.'
              : 'Lệnh chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
  }

  Future<void> _loadLogs() async {
    setState(() => _busyAction = true);
    final res = await VnEduV2ApiService.fetchActivityLogs(
      widget.getWebController(),
      keyword: _logSearchCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _busyAction = false;
      _activityLogs = _asMaps(res['logs']);
    });
  }


  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = cs.primary;

    return Column(
      children: [
        Material(
          color: isDark ? cs.surfaceContainerHighest.withOpacity(0.35) : cs.surface,
          child: TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: accent,
            unselectedLabelColor: cs.onSurfaceVariant,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.dashboard_rounded, size: 17), text: 'Giám sát'),
              Tab(icon: Icon(Icons.pie_chart_rounded, size: 17), text: 'Thống kê GD'),
              Tab(icon: Icon(Icons.groups_2_rounded, size: 17), text: 'Tổ CM'),
              Tab(icon: Icon(Icons.verified_rounded, size: 17), text: 'Duyệt & Ký số'),
              Tab(icon: Icon(Icons.hub_rounded, size: 17), text: 'PCGD & MOET'),
              Tab(icon: Icon(Icons.admin_panel_settings_rounded, size: 17), text: 'Khóa sổ'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildMonitorTab(cs, isDark, accent),
              BghEducationStatsTab(
                getWebController: widget.getWebController,
                hocKy: _hocKy,
                defaultCapHoc: _capHoc,
                onOpenVnEduWeb: widget.onOpenVnEduWeb,
              ),
              _buildTtcmTab(cs, isDark, accent),
              BghBatchTransferSignTab(
                getWebController: widget.getWebController,
                hocKy: _hocKy,
                defaultCapHoc: _capHoc,
                pheDuyetScn: _pheDuyetScn,
                busyParentAction: _busyAction,
                onApproveScn: _approveItem,
                onOpenVnEduWeb: widget.onOpenVnEduWeb,
                onOpenKySoSmartCa: widget.onOpenKySoSmartCa,
                onOpenVnEduModule: widget.onOpenVnEduModule,
              ),
              BghPcgdManagerTab(
                getWebController: widget.getWebController,
                hocKy: _hocKy,
                defaultCapHoc: _capHoc,
                busyParentAction: _busyAction,
                tt25: _tt25,
                ketChuyen: _ketChuyen,
                onOpenVnEduWeb: widget.onOpenVnEduWeb,
                onOpenSubstituteSearch: widget.onOpenSubstituteSearch,
                onOpenVnEduModule: widget.onOpenVnEduModule,
                onPushMoet: _confirmPushMoet,
              ),
              _buildAdminControlTab(cs, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMonitorTab(ColorScheme cs, bool isDark, Color accent) {
    return RefreshIndicator(
      onRefresh: () => _loadDashboard(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 88),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.workspace_premium_rounded, color: accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Giám sát toàn trường (Chỉ đọc)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                    ),
                    DropdownButton<int>(
                      value: _capHoc,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('Tiểu học')),
                        DropdownMenuItem(value: 2, child: Text('THCS')),
                        DropdownMenuItem(value: 3, child: Text('THPT')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _capHoc = v);
                          AppSharedDataStore.instance.setCapHoc(v);
                          _loadDashboard(force: true);
                        }
                      },
                    ),
                    const SizedBox(width: 6),
                    DropdownButton<int>(
                      value: _hocKy,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 1, child: Text('HK I')),
                        DropdownMenuItem(value: 2, child: Text('HK II')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _hocKy = v);
                          AppSharedDataStore.instance.setHocKy(v);
                          _loadDashboard(force: true);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loading ? null : () => _loadDashboard(force: true),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loading ? 'Đang tải...' : 'Tải dữ liệu BGH & Tổ CM'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _gsDiemGv.isNotEmpty
                          ? () => _copyListZalo('TIẾN ĐỘ NHẬP ĐIỂM HK $_hocKy', _gsDiemGv)
                          : widget.onOpenVnEduWeb,
                      child: Text(_gsDiemGv.isNotEmpty ? 'Copy Zalo' : 'Mở vnEdu'),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: cs.error, fontSize: 12.5)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildBghRedAlertCard(cs, isDark),
        const SizedBox(height: 10),
        Row(
          children: [
            _statPill('TK nhập điểm', '${_tkNhapDiem.length}', accent, isDark),
            const SizedBox(width: 8),
            _statPill('GS điểm GV', '${_gsDiemGv.length}', Colors.orange, isDark),
            const SizedBox(width: 8),
            _statPill('Chờ duyệt SCN', '${_pheDuyetScn.length}', Colors.teal, isDark),
          ],
        ),
        const SizedBox(height: 12),
        if (_gsDiemGv.isEmpty && _tkNhapDiem.isEmpty && !_loading)
          _emptyHint(cs, _hasLoaded ? 'Đã tải dữ liệu HK $_hocKy — không có mục cảnh báo thiếu điểm ở cấp học đã chọn.' : 'Bấm "Tải dữ liệu BGH & Tổ CM" sau khi đăng nhập vnEdu để xem tiến độ toàn trường.')
        else ...[
          if (_tkNhapDiem.isNotEmpty) ...[
            const Text('Thống kê tình hình nhập điểm', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            ..._tkNhapDiem.take(25).map((r) {
              final titleRaw = VnEduV2ApiService.cleanApiText(
                r['ten_lop'] ?? r['ten_lop_hoc'] ?? r['ten_mon'] ?? r['ten_mon_hoc'] ?? r['ho_ten'] ?? '',
                maxLen: 80,
              );
              final title = titleRaw.isNotEmpty ? titleRaw : 'Bản ghi';
              final mon = VnEduV2ApiService.cleanApiText(r['ten_mon'] ?? r['ten_mon_hoc'] ?? '', maxLen: 50);
              final tyLe = VnEduV2ApiService.cleanApiText(r['ty_le'] ?? r['ti_le'] ?? r['phan_tram'] ?? '', maxLen: 24);
              final soDiem = VnEduV2ApiService.cleanApiText(r['so_diem'] ?? r['da_nhap'] ?? '', maxLen: 24);
              final chuaNhap = VnEduV2ApiService.cleanApiText(r['chua_nhap'] ?? r['so_cot_thieu'] ?? '', maxLen: 24);
              final sub = [
                if (mon.isNotEmpty && mon != title) 'Môn $mon',
                if (tyLe.isNotEmpty) 'Tỷ lệ: $tyLe',
                if (soDiem.isNotEmpty) 'Đã nhập: $soDiem',
                if (chuaNhap.isNotEmpty && chuaNhap != '0') 'Thiếu: $chuaNhap',
              ].join(' • ');
              return Card(
                margin: const EdgeInsets.only(bottom: 7),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.analytics_outlined, color: accent),
                  title: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: sub.isEmpty
                      ? null
                      : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              );
            }),
          ],
          if (_gsDiemGv.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Giám sát tiến độ nhập điểm theo GV', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            ..._gsDiemGv.take(25).map((r) {
              final nameRaw = VnEduV2ApiService.cleanApiText(
                r['ho_ten'] ?? r['ten_gv'] ?? r['giao_vien'] ?? '',
                maxLen: 70,
              );
              final name = nameRaw.isNotEmpty ? nameRaw : 'Giáo viên';
              final lop = VnEduV2ApiService.cleanApiText(r['ten_lop'] ?? r['ten_lop_hoc'] ?? '', maxLen: 36);
              final mon = VnEduV2ApiService.cleanApiText(r['ten_mon'] ?? r['ten_mon_hoc'] ?? '', maxLen: 44);
              final stt = VnEduV2ApiService.cleanApiText(r['trang_thai'] ?? r['tinh_trang'] ?? '', maxLen: 44);
              final thieu = VnEduV2ApiService.cleanApiText(r['so_cot_thieu'] ?? r['chua_nhap'] ?? '', maxLen: 20);
              final sub = [
                if (lop.isNotEmpty) 'Lớp $lop',
                if (mon.isNotEmpty) 'Môn $mon',
                if (stt.isNotEmpty) stt,
                if (thieu.isNotEmpty && thieu != '0') 'Thiếu $thieu',
              ].join(' • ');
              return Card(
                margin: const EdgeInsets.only(bottom: 7),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.person_search_rounded, color: Colors.orange),
                  title: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: sub.isEmpty
                      ? null
                      : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              );
            }),
          ],
        ],
      ],
      ),
    );
  }

  Widget _buildTtcmTab(ColorScheme cs, bool isDark, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            _statPill('GA Tổ CM', '${_tongQuanTt.length}', accent, isDark),
            const SizedBox(width: 8),
            _statPill('GV Tổ BM', '${_dsGvTbm.length}', Colors.indigo, isDark),
            const SizedBox(width: 8),
            _statPill('LBG ủy quyền', '${_lbgUyQuyenTo.length}', Colors.teal, isDark),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _tongQuanTt.isNotEmpty
                      ? () => _copyListZalo('TIẾN ĐỘ GIÁO ÁN TỔ CHUYÊN MÔN', _tongQuanTt)
                      : () => _loadDashboard(force: true),
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: Text(_tongQuanTt.isNotEmpty ? 'Copy tiến độ GA tổ' : 'Tải dữ liệu Tổ CM'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => widget.onOpenVnEduModule(
                    VnEduV2ApiService.kModKhcn,
                    'Kế hoạch cá nhân (Tổ CM)',
                  ),
                  icon: const Icon(Icons.assignment_turned_in_rounded, size: 17),
                  label: const Text('Duyệt KHCN tổ'),
                ),
              ],
            ),
          ),
        ),
        ...(() {
          final cleanGa = VnEduV2ApiService.cleanApiText(_gadtHt, maxLen: 220);
          if (cleanGa.isEmpty) return const <Widget>[];
          return <Widget>[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: Icon(Icons.summarize_rounded, color: accent),
                title: const Text('Tổng quan Giáo án điện tử toàn trường', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: Text(cleanGa, style: const TextStyle(fontSize: 12)),
              ),
            ),
          ];
        })(),
        const SizedBox(height: 8),
        if (_tongQuanTt.isEmpty && _dsGvTbm.isEmpty)
          _emptyHint(cs, 'Chưa có dữ liệu Tổ chuyên môn. Bấm "Tải dữ liệu BGH & Tổ CM" ở Tab 1.')
        else ...[
          if (_tongQuanTt.isNotEmpty) ...[
            const Text('Tiến độ nộp & duyệt Giáo án Tổ CM', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            ..._tongQuanTt.take(25).map((r) {
              final title = (r['ho_ten'] ?? r['ten_gv'] ?? r['ten_to'] ?? 'Giáo viên').toString();
              final sub = [
                if (r['da_duyet'] != null) 'Đã duyệt: ${r['da_duyet']}',
                if (r['cho_duyet'] != null) 'Chờ duyệt: ${r['cho_duyet']}',
                if (r['tong'] != null) 'Tổng: ${r['tong']}',
              ].join(' • ');
              return Card(
                margin: const EdgeInsets.only(bottom: 7),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.menu_book_rounded, color: accent),
                  title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: sub.isEmpty ? null : Text(sub),
                ),
              );
            }),
          ],
          if (_dsGvTbm.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Danh sách Giáo viên Tổ bộ môn (${_dsGvTbm.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            ..._dsGvTbm.take(50).map((r) {
              final name = VnEduV2ApiService.cleanApiText(
                r['ho_ten'] ?? r['ten_gv'] ?? r['full_name'] ?? r['ten'] ?? r['name'] ?? 'Giáo viên',
              );
              final sub = [
                if (r['ten_to'] != null && r['ten_to'].toString().trim().isNotEmpty) 'Tổ: ${r['ten_to']}',
                if (r['ten_mon'] != null && r['ten_mon'].toString().trim().isNotEmpty) 'Môn: ${r['ten_mon']}',
                if (r['chuc_vu'] != null && r['chuc_vu'].toString().trim().isNotEmpty) '${r['chuc_vu']}',
              ].join(' • ');
              return Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: Colors.indigo.withValues(alpha: 0.14),
                    child: const Icon(Icons.person_rounded, size: 17, color: Colors.indigo),
                  ),
                  title: Text(name.isEmpty ? 'Giáo viên' : name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.2)),
                  subtitle: sub.isEmpty ? null : Text(sub, style: const TextStyle(fontSize: 11.5)),
                ),
              );
            }),
          ],
          if (_lbgUyQuyenTo.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Lịch báo giảng ủy quyền theo Tổ', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            ..._lbgUyQuyenTo.take(20).map((r) => Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.calendar_today_rounded, color: Colors.teal),
                    title: Text(VnEduV2ApiService.cleanApiText(r['ho_ten'] ?? r['ten_gv'] ?? r['ten'] ?? 'Giáo viên')),
                  ),
                )),
          ],
        ],
      ],
    );
  }

  Widget _buildAdminControlTab(ColorScheme cs, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Công tắc Khóa / Mở sổ toàn trường (HK $_hocKy)',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 10),
                _lockRow('Sổ điểm', 'so_diem'),
                const SizedBox(height: 8),
                _lockRow('Sổ điểm danh hôm nay', 'diem_danh'),
                const SizedBox(height: 8),
                _lockRow('Sổ hạnh kiểm', 'hanh_kiem'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tra cứu Nhật ký thao tác hệ thống',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _logSearchCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Từ khóa (tên GV, thao tác...)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _busyAction ? null : _loadLogs,
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      icon: const Icon(Icons.search_rounded, size: 18),
                      label: const Text('Tra cứu'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_activityLogs.isNotEmpty)
          ..._activityLogs.map((l) {
            final title = (l['action'] ?? l['noi_dung'] ?? l['message'] ?? 'Thao tác').toString();
            final sub = [
              if (l['username'] != null) '${l['username']}',
              if (l['created_at'] != null) '${l['created_at']}',
              if (l['ip'] != null) 'IP: ${l['ip']}',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: Icon(Icons.history_rounded, color: accent),
                title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: sub.isEmpty ? null : Text(sub, style: const TextStyle(fontSize: 11.5)),
              ),
            );
          }),
      ],
    );
  }

  Widget _lockRow(String label, String target) {
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
        OutlinedButton(
          onPressed: _busyAction ? null : () => _confirmToggleLock(target, label, false),
          child: const Text('Mở khóa', style: TextStyle(fontSize: 12)),
        ),
        const SizedBox(width: 6),
        FilledButton(
          onPressed: _busyAction ? null : () => _confirmToggleLock(target, label, true),
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          child: const Text('Khóa', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  Widget _statPill(String label, String val, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(isDark ? 0.18 : 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.28)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(ColorScheme cs, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
      child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
    );
  }
}
