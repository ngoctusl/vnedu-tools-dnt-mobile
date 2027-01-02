import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';
import '../services/app_shared_data_store.dart';
import '../utils/input_sanitizer.dart';
import '../services/teacher_gradebook_service.dart';

/// Trung tâm GVBM 2.1 (Gói GVBM — 100% API xác thực + mở nhanh phân hệ vnEdu):
/// - Tab 1: Quét thiếu điểm, Lớp/Môn giảng dạy & Giám sát điểm GV
/// - Tab 2: Sổ Liên Lạc đột xuất GVBM (`phpviet_truong.sll_gvbm_dot_xuat`)
/// - Tab 3: Ký số Học bạ môn dạy (`danhSachKyMonPhu`), Quyền KHCN & Cổng mở nhanh vnEdu
class GvbmHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;

  const GvbmHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
    required this.onOpenVnEduModule,
  });

  @override
  State<GvbmHubScreen> createState() => _GvbmHubScreenState();
}

class _GvbmHubScreenState extends State<GvbmHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _hocKy = AppSharedDataStore.instance.hocKy;
  bool _loadingAudit = false;
  int _seenDomainVer = -1;
  int _currentDomainVer() {
    final s = AppSharedDataStore.instance;
    return s.domainVersion(SharedDataDomain.gvbm) +
        s.domainVersion(SharedDataDomain.sdb) +
        s.domainVersion(SharedDataDomain.kySo);
  }
  bool _hasLoaded = false;
  bool _sendingSll = false;
  String? _auditError;

  List<Map<String, dynamic>> _lopMon = [];
  List<Map<String, dynamic>> _thieuDiem = [];
  List<Map<String, dynamic>> _gsDiemGv = [];
  List<Map<String, dynamic>> _hocBaMon = [];
  dynamic _khcnRole;

  String _selectedLopId = '';
  List<GradebookSheet> _savedSheets = [];
  bool _loadingSheets = false;
  String _selectedSheetKey = '__ALL__';
  final TextEditingController _sllCtrl = TextEditingController();

  static const List<String> _sllTemplates = [
    'Phụ huynh nhắc em hoàn thành đầy đủ bài tập về nhà và chuẩn bị bài trước khi đến lớp.',
    'Em có tiến bộ rõ rệt trong tiết kiểm tra vừa qua, mong gia đình tiếp tục động viên em.',
    'Em còn thiếu điểm kiểm tra thường xuyên, đề nghị em ôn tập để kiểm tra bổ sung trong tuần này.',
    'Em cần tập trung nghe giảng hơn trong giờ học và ghi chép bài đầy đủ.',
  ];

  void _hydrateFromStore(AppSharedDataStore st) {
    final res = st.gvbmAuditData;
    if (res.isEmpty || res['ok'] != true) return;
    final lops = _asMaps(res['lopMon']);
    _hasLoaded = true;
    _lopMon = lops;
    _thieuDiem = _asMaps(res['thieuDiemHs']);
    _gsDiemGv = _asMaps(res['gsDiemGv']);
    _hocBaMon = _asMaps(res['hocBaMonPhu']);
    _khcnRole = res['khcnRole'];
    if (_selectedLopId.isEmpty && lops.isNotEmpty) {
      _selectedLopId = (lops.first['lop_id'] ?? lops.first['id'] ?? '').toString();
    }
  }

  static const int _kTabIndex = 22;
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
      if (!_loadingAudit) _loadGradeAudit();
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    final ctxChanged = _lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _hocKy != st.hocKy;
    if (ctxChanged) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _hocKy = st.hocKy;
      _hasLoaded = false;
      _lopMon = [];
      _thieuDiem = [];
      _gsDiemGv = [];
      _hocBaMon = [];
      _selectedLopId = '';
      setState(() {});
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      if (!_loadingAudit && widget.openTrigger > 0) {
        _loadGradeAudit();
      }
      return;
    }
    if (!_hasLoaded && st.gvbmAuditData.isNotEmpty) {
      _hydrateFromStore(st);
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    final st = AppSharedDataStore.instance;
    _hocKy = st.hocKy;
    _lastStoreEpoch = st.sessionEpoch;
    _lastStoreNamHoc = st.namHoc;
    _hydrateFromStore(st);
    st.addTabListener(_onActiveTabChanged);
    st.ensurePrefsLoaded().then((_) {
      if (!mounted) return;
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      if (_hocKy != st.hocKy) {
        setState(() => _hocKy = st.hocKy);
      }
      if (!_storeListenerAttached) {
        st.addListener(_onSharedStoreChanged);
        _storeListenerAttached = true;
      }
    });
    _loadSavedSheets();
  }

  @override
  void didUpdateWidget(covariant GvbmHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      final ver = _currentDomainVer();
      final dirty = _seenDomainVer >= 0 && ver != _seenDomainVer;
      if ((_needsReload || _lopMon.isEmpty || dirty) && !_loadingAudit) {
        if (_needsReload) {
          _needsReload = false;
          _resetScrollToTop();
        }
        _seenDomainVer = ver;
        _loadGradeAudit();
      }
      _loadSavedSheets();
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    if (_storeListenerAttached) {
      AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    }
    _tabCtrl.dispose();
    _sllCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadGradeAudit({bool force = false}) async {
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loadingAudit = true;
      _auditError = null;
    });
    Map<String, dynamic> res;
    try {
      res = await VnEduV2ApiService.fetchGvbmGradeAudit(
        widget.getWebController(),
        hocKy: _hocKy,
        capHoc: AppSharedDataStore.instance.capHoc,
        force: force,
      );
    } catch (e) {
      if (mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch) {
        setState(() {
          _loadingAudit = false;
          _auditError = 'Lỗi tải dữ liệu sổ điểm: $e';
        });
      }
      return;
    } finally {
      if (mounted && AppSharedDataStore.instance.sessionEpoch != reqEpoch && _loadingAudit) {
        setState(() => _loadingAudit = false);
      }
    }
    if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
    if (res['ok'] != true) {
      setState(() {
        _loadingAudit = false;
        _auditError = (res['error'] ?? 'Không tải được dữ liệu sổ điểm.').toString();
      });
      return;
    }
    final lops = _asMaps(res['lopMon']);
    setState(() {
      _loadingAudit = false;
      _hasLoaded = true;
      _lopMon = lops;
      _thieuDiem = _asMaps(res['thieuDiemHs']);
      _gsDiemGv = _asMaps(res['gsDiemGv']);
      _hocBaMon = _asMaps(res['hocBaMonPhu']);
      _khcnRole = res['khcnRole'];
      if (_selectedLopId.isEmpty && lops.isNotEmpty) {
        _selectedLopId = (lops.first['lop_id'] ?? lops.first['id'] ?? '').toString();
      }
    });
    AppSharedDataStore.instance.ingestGvbmAudit(res);
  }

  Future<void> _copyMissingGrades() async {
    if (_thieuDiem.isEmpty) return;
    final lines = <String>['CẢNH BÁO THIẾU ĐIỂM HK $_hocKy (${_thieuDiem.length} mục):'];
    for (final item in _thieuDiem.take(40)) {
      final nameRaw = VnEduV2ApiService.cleanApiText(
        item['ho_ten'] ?? item['ten_hs'] ?? item['ten_lop'] ?? '',
        maxLen: 70,
      );
      final name = nameRaw.isNotEmpty ? nameRaw : 'Học sinh';
      final lop = VnEduV2ApiService.cleanApiText(item['ten_lop'] ?? item['ten_lop_hoc'] ?? '', maxLen: 36);
      final mon = VnEduV2ApiService.cleanApiText(item['ten_mon'] ?? item['ten_mon_hoc'] ?? '', maxLen: 44);
      final thieu = VnEduV2ApiService.cleanApiText(item['so_cot_thieu'] ?? item['chua_nhap'] ?? '', maxLen: 16);
      lines.add('- $name${lop.isNotEmpty && lop != name ? ' ($lop)' : ''}${mon.isNotEmpty ? ' • $mon' : ''}${thieu.isNotEmpty && thieu != '0' ? ' • thiếu $thieu cột' : ''}');
    }
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã copy danh sách thiếu điểm để dán vào Zalo!')),
    );
  }

  Future<void> _sendSll() async {
    final content = _sllCtrl.text.trim();
    if (content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hãy nhập nội dung tin nhắn SLL trước.')),
      );
      return;
    }
    if (_selectedLopId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có lớp giảng dạy. Hãy quét dữ liệu ở Tab 1 trước.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận gửi SLL GVBM'),
        content: Text('Gửi nội dung sau lên vnEdu cho lớp đã chọn?\n\n"$content"'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi ngay')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _sendingSll = true);
    final res = await VnEduV2ApiService.sendQuickSll(
      widget.getWebController(),
      mode: 'gvbm',
      lopId: _selectedLopId,
      content: content,
    );
    if (!mounted) return;
    setState(() => _sendingSll = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi yêu cầu SLL đột xuất GVBM lên vnEdu.'
              : 'Gửi SLL chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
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
              Tab(icon: Icon(Icons.fact_check_rounded, size: 17), text: 'Thiếu điểm'),
              Tab(icon: Icon(Icons.bar_chart_rounded, size: 17), text: 'Phổ điểm'),
              Tab(icon: Icon(Icons.sms_rounded, size: 17), text: 'SLL GVBM'),
              Tab(icon: Icon(Icons.verified_outlined, size: 17), text: 'HB & KHCN'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildAuditTab(cs, isDark, accent),
              _buildAnalyticsTab(cs, isDark, accent),
              _buildSllTab(cs, accent),
              _buildHocBaKhcnTab(cs, isDark, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAuditTab(ColorScheme cs, bool isDark, Color accent) {
    return RefreshIndicator(
      onRefresh: () => _loadGradeAudit(force: true),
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
                    Icon(Icons.auto_stories_rounded, color: accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Kiểm tra thiếu điểm & Phân công dạy',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                    ),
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
                          _loadGradeAudit(force: true);
                          _loadSavedSheets();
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
                        onPressed: _loadingAudit ? null : () => _loadGradeAudit(force: true),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loadingAudit
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loadingAudit ? 'Đang quét...' : 'Quét dữ liệu GVBM'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _thieuDiem.isNotEmpty ? _copyMissingGrades : widget.onOpenVnEduWeb,
                      child: Text(_thieuDiem.isNotEmpty ? 'Copy Zalo' : 'Mở vnEdu'),
                    ),
                  ],
                ),
                if (_auditError != null) ...[
                  const SizedBox(height: 10),
                  Text(_auditError!, style: TextStyle(color: cs.error, fontSize: 12.5)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _statPill('Lớp/môn', '${_lopMon.length}', accent, isDark),
            const SizedBox(width: 8),
            _statPill('Thiếu điểm', '${_thieuDiem.length}', Colors.orange, isDark),
            const SizedBox(width: 8),
            _statPill('GS điểm GV', '${_gsDiemGv.length}', Colors.teal, isDark),
          ],
        ),
        if (_lopMon.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Lớp & Môn đang phụ trách', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _lopMon.take(18).map((lm) {
              final label = [
                if (lm['ten_lop'] != null) '${lm['ten_lop']}',
                if (lm['ten_mon'] != null) '${lm['ten_mon']}',
                if (lm['ten'] != null && lm['ten_lop'] == null) '${lm['ten']}',
              ].join(' - ');
              return Chip(
                label: Text(label.isEmpty ? 'Lớp/Môn' : label, style: const TextStyle(fontSize: 11.5)),
                visualDensity: VisualDensity.compact,
                backgroundColor: accent.withOpacity(0.10),
                side: BorderSide(color: accent.withOpacity(0.25)),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 12),
        const Text('Cảnh báo học sinh thiếu cột điểm', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
        const SizedBox(height: 6),
        if (_thieuDiem.isEmpty && !_loadingAudit)
          _emptyHint(cs, _hasLoaded ? 'Đã quét HK $_hocKy — không có học sinh nào thiếu cột điểm.' : 'Chưa có cảnh báo thiếu điểm (bấm "Quét dữ liệu GVBM" sau khi đăng nhập vnEdu).')
        else
          ..._thieuDiem.map((item) {
            final title = (item['ho_ten'] ?? item['ten_hs'] ?? item['ten_lop'] ?? 'Bản ghi thiếu điểm').toString();
            final sub = [
              if (item['ten_lop'] != null) 'Lớp ${item['ten_lop']}',
              if (item['ten_mon'] != null) 'Môn ${item['ten_mon']}',
              if (item['so_cot_thieu'] != null) 'Thiếu ${item['so_cot_thieu']} cột',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x22F97316),
                  child: Icon(Icons.warning_amber_rounded, color: Colors.orange),
                ),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(sub.isEmpty ? VnEduV2ApiService.cleanApiText(item, maxLen: 120) : sub, maxLines: 2),
              ),
            );
          }),
      ],
      ),
    );
  }

  Widget _buildSllTab(ColorScheme cs, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gửi Sổ Liên Lạc đột xuất GVBM',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 8),
                if (_lopMon.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: _lopMon.any((e) => (e['lop_id'] ?? e['id'] ?? '').toString() == _selectedLopId)
                        ? _selectedLopId
                        : ( _lopMon.first['lop_id'] ?? _lopMon.first['id'] ?? '').toString(),
                    decoration: const InputDecoration(
                      labelText: 'Chọn lớp giảng dạy',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _lopMon.map((e) {
                      final id = (e['lop_id'] ?? e['id'] ?? '').toString();
                      final name = [
                        if (e['ten_lop'] != null) '${e['ten_lop']}',
                        if (e['ten_mon'] != null) '${e['ten_mon']}',
                        if (e['ten'] != null && e['ten_lop'] == null) '${e['ten']}',
                      ].join(' - ');
                      return DropdownMenuItem(value: id, child: Text(name.isEmpty ? 'Lớp $id' : name));
                    }).toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedLopId = v);
                    },
                  )
                else
                  Text(
                    'Chưa tải danh sách lớp. Bấm "Quét dữ liệu GVBM" ở Tab 1 để chọn lớp.',
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _sllTemplates.map((tpl) {
                    return ActionChip(
                      label: Text(
                        tpl.length > 36 ? '${tpl.substring(0, 36)}…' : tpl,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () => setState(() => _sllCtrl.text = tpl),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sllCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung tin nhắn SLL gửi phụ huynh',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _sendingSll ? null : _sendSll,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: _sendingSll
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(_sendingSll ? 'Đang gửi...' : 'Gửi SLL đột xuất'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHocBaKhcnTab(ColorScheme cs, bool isDark, Color accent) {
    final khcnClean = VnEduV2ApiService.cleanApiText(_khcnRole, maxLen: 120);
    final khcnText = _khcnRole == null ? 'Chưa kiểm tra' : (khcnClean.isEmpty ? 'Đã kích hoạt trên phiên vnEdu' : khcnClean);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.verified_user_rounded, color: accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Ký số Học bạ môn dạy & Cổng chuyên môn',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Trạng thái quyền KHCN: $khcnText',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModHocBaSo,
                        'Học bạ số điện tử',
                      ),
                      icon: const Icon(Icons.draw_rounded, size: 17),
                      label: const Text('Mở Học bạ số'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final r = await VnEduV2ApiService.fetchGradebookColumnLocks(
                          widget.getWebController(),
                          hocKy: _hocKy,
                          lopId: _selectedLopId,
                        );
                        if (!mounted) return;
                        final txt = VnEduV2ApiService.cleanApiText(r['data'], maxLen: 160);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Trạng thái khóa cột điểm: ${txt.isNotEmpty ? txt : "Đã kiểm tra (${(r['items'] is List ? (r['items'] as List).length : 0)} mục)"}'
                                  : 'Chưa kiểm tra được khóa cột điểm — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.lock_clock_rounded, size: 17),
                      label: const Text('Khóa cột điểm'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final r = await VnEduV2ApiService.checkKySoCredentials(
                          widget.getWebController(),
                          force: true,
                        );
                        if (!mounted) return;
                        final txt = VnEduV2ApiService.cleanApiText(r['credentials'] ?? r['license'], maxLen: 160);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Chứng thư số: ${txt.isNotEmpty ? txt : "Hợp lệ"}'
                                  : 'Chưa kiểm tra được chứng thư số SmartCA/VNPT.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.key_rounded, size: 17),
                      label: const Text('Kiểm tra Chữ ký số'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModKhcn,
                        'Kế hoạch cá nhân (KHCN)',
                      ),
                      icon: const Icon(Icons.assignment_rounded, size: 17),
                      label: const Text('Mở KHCN'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _statPill('HB môn chờ ký', '${_hocBaMon.length}', accent, isDark),
            const SizedBox(width: 8),
            _statPill('Lớp/môn dạy', '${_lopMon.length}', Colors.teal, isDark),
          ],
        ),
        const SizedBox(height: 10),
        if (_hocBaMon.isEmpty && !_loadingAudit)
          _emptyHint(cs, 'Chưa có danh sách ký Học bạ môn phụ (bấm "Quét dữ liệu GVBM" ở Tab 1).')
        else
          ..._hocBaMon.map((it) {
            final title = (it['ten_lop'] ?? it['ho_ten'] ?? it['ten_mon'] ?? 'Học bạ môn').toString();
            final sub = [
              if (it['ten_mon'] != null) 'Môn ${it['ten_mon']}',
              if (it['trang_thai_text'] != null) '${it['trang_thai_text']}',
              if (it['trang_thai'] != null && it['trang_thai_text'] == null) 'TT: ${it['trang_thai']}',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.workspace_premium_rounded, color: accent),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(sub.isEmpty ? it.toString() : sub, maxLines: 2),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _loadSavedSheets() async {
    if (_loadingSheets) return;
    setState(() => _loadingSheets = true);
    try {
      final sem = 'HK$_hocKy';
      final sheets = await TeacherGradebookService.instance
          .loadAllSavedSheets(semester: sem);
      if (!mounted) return;
      setState(() {
        _savedSheets = sheets;
        _loadingSheets = false;
        if (_selectedSheetKey != '__ALL__' &&
            !sheets.any((sh) => sh.storageKey == _selectedSheetKey)) {
          _selectedSheetKey = '__ALL__';
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingSheets = false);
    }
  }

  _GradeAnalytics _computeGradeAnalytics() {
    final targetSheets = _selectedSheetKey == '__ALL__'
        ? _savedSheets
        : _savedSheets.where((sh) => sh.storageKey == _selectedSheetKey).toList();

    int tot = 0, kha = 0, dat = 0, chuaDat = 0, noScore = 0;
    int commentDat = 0, commentCd = 0;
    double sumDtb = 0;
    int cntDtb = 0;
    final weakStudents = <_WeakStudentAlert>[];
    final dropStudents = <_DropStudentAlert>[];

    for (final sh in targetSheets) {
      for (final row in sh.rows) {
        final name = row.hoTen.trim();
        if (name.isEmpty) continue;
        if (sh.isCommentOnly) {
          final r = row.computeCommentRating();
          if (r == 'Đ') {
            commentDat++;
          } else if (r == 'CĐ') {
            commentCd++;
            weakStudents.add(_WeakStudentAlert(
              name: name,
              className: sh.className,
              subjectName: sh.subjectName,
              scoreLabel: 'CĐ',
              detail: 'Môn đánh giá bằng nhận xét chưa đạt',
              sortScore: 0.0,
            ));
          } else {
            noScore++;
          }
          continue;
        }

        final dtb = row.computeDtb();
        if (dtb == null) {
          noScore++;
          continue;
        }
        sumDtb += dtb;
        cntDtb++;
        if (dtb >= 8.0) {
          tot++;
        } else if (dtb >= 6.5) {
          kha++;
        } else if (dtb >= 5.0) {
          dat++;
        } else {
          chuaDat++;
          final parts = <String>[];
          final txScores = row.tx
              .map(GradeStudentRow.parseScore)
              .whereType<double>()
              .toList();
          if (txScores.isNotEmpty) {
            final txAvg = InputSanitizer.roundFixed(
              InputSanitizer.safeDivide(txScores.reduce((a, b) => a + b), txScores.length),
              decimals: 2,
            );
            parts.add('TX TB: ${txAvg.toStringAsFixed(1)}');
          }
          if (row.gk.trim().isNotEmpty) parts.add('GK: ${row.gk.trim()}');
          if (row.ck.trim().isNotEmpty) parts.add('CK: ${row.ck.trim()}');
          weakStudents.add(_WeakStudentAlert(
            name: name,
            className: sh.className,
            subjectName: sh.subjectName,
            scoreLabel: dtb.toStringAsFixed(1),
            detail: parts.join(' • '),
            sortScore: dtb,
          ));
        }

        // Cảnh báo tụt điểm sớm (>= 1.5 điểm giữa TX TB -> GK hoặc GK -> CK)
        final txVals = row.tx
            .map(GradeStudentRow.parseScore)
            .whereType<double>()
            .toList();
        final vGk = GradeStudentRow.parseScore(row.gk);
        final vCk = GradeStudentRow.parseScore(row.ck);
        double maxDrop = 0;
        String dropText = '';
        if (vGk != null && vCk != null) {
          final gkCkDrop = InputSanitizer.roundFixed(vGk - vCk, decimals: 2);
          if (gkCkDrop >= 1.5) {
            maxDrop = gkCkDrop;
            dropText =
                'GK ${vGk.toStringAsFixed(1)} → CK ${vCk.toStringAsFixed(1)} (-${maxDrop.toStringAsFixed(1)}đ)';
          }
        }
        if (txVals.isNotEmpty && vGk != null) {
          final txAvg = InputSanitizer.roundFixed(
            InputSanitizer.safeDivide(txVals.reduce((a, b) => a + b), txVals.length),
            decimals: 2,
          );
          final txGkDrop = InputSanitizer.roundFixed(txAvg - vGk, decimals: 2);
          if (txGkDrop >= 1.5 && txGkDrop > maxDrop) {
            maxDrop = txGkDrop;
            dropText =
                'TX TB ${txAvg.toStringAsFixed(1)} → GK ${vGk.toStringAsFixed(1)} (-${maxDrop.toStringAsFixed(1)}đ)';
          }
        }
        if (maxDrop >= 1.5) {
          dropStudents.add(_DropStudentAlert(
            name: name,
            className: sh.className,
            subjectName: sh.subjectName,
            dropAmount: maxDrop,
            detail: dropText,
          ));
        }
      }
    }

    weakStudents.sort((a, b) => a.sortScore.compareTo(b.sortScore));
    dropStudents.sort((a, b) => b.dropAmount.compareTo(a.dropAmount));

    return _GradeAnalytics(
      sheetCount: targetSheets.length,
      tot: tot,
      kha: kha,
      dat: dat,
      chuaDat: chuaDat,
      noScore: noScore,
      commentDat: commentDat,
      commentCd: commentCd,
      avgDtb: cntDtb > 0 ? sumDtb / cntDtb : null,
      scoredCount: cntDtb,
      weakStudents: weakStudents,
      dropStudents: dropStudents,
    );
  }

  Future<void> _copyAnalyticsZalo(_GradeAnalytics an) async {
    final scope = _selectedSheetKey == '__ALL__'
        ? 'Tất cả ${an.sheetCount} sổ điểm HK $_hocKy'
        : _savedSheets
            .where((sh) => sh.storageKey == _selectedSheetKey)
            .map((sh) => '${sh.className} - ${sh.subjectName} (HK $_hocKy)')
            .join();
    final buf = StringBuffer()
      ..writeln('PHỔ ĐIỂM & CẢNH BÁO HS YẾU — $scope:');
    if (an.scoredCount > 0) {
      String pct(int n) => '${((n * 100) / an.scoredCount).toStringAsFixed(1)}%';
      buf
        ..writeln('- ĐTB chung: ${an.avgDtb?.toStringAsFixed(2) ?? "-"} (${an.scoredCount} HS có điểm)')
        ..writeln('- Tốt (≥8.0): ${an.tot} (${pct(an.tot)}) • Khá: ${an.kha} (${pct(an.kha)})')
        ..writeln('- Đạt (5.0-6.4): ${an.dat} (${pct(an.dat)}) • Chưa đạt (<5.0): ${an.chuaDat} (${pct(an.chuaDat)})');
    }
    if (an.commentDat > 0 || an.commentCd > 0) {
      buf.writeln('- Môn nhận xét: Đạt ${an.commentDat} • Chưa đạt ${an.commentCd}');
    }
    if (an.weakStudents.isNotEmpty) {
      buf.writeln();
      buf.writeln('HS cần kèm ngay (${an.weakStudents.length} HS):');
      for (final w in an.weakStudents.take(20)) {
        buf.writeln('- ${w.name} (${w.className} • ${w.subjectName}): ${w.scoreLabel} [${w.detail}]');
      }
    }
    if (an.dropStudents.isNotEmpty) {
      buf.writeln();
      buf.writeln('Cảnh báo tụt điểm sớm ≥1.5đ (${an.dropStudents.length} HS):');
      for (final d in an.dropStudents.take(15)) {
        buf.writeln('- ${d.name} (${d.className} • ${d.subjectName}): ${d.detail}');
      }
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã copy báo cáo Phổ điểm & Cảnh báo HS yếu để gửi Zalo!'),
        backgroundColor: Color(0xFF059669),
      ),
    );
  }

  Widget _buildAnalyticsTab(ColorScheme cs, bool isDark, Color accent) {
    final an = _computeGradeAnalytics();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bar_chart_rounded, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Phổ điểm & Cảnh báo HS yếu (HK $_hocKy)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Làm mới từ Sổ điểm GV',
                      onPressed: _loadingSheets ? null : _loadSavedSheets,
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_savedSheets.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    value: (_selectedSheetKey == '__ALL__' ||
                            _savedSheets.any((sh) => sh.storageKey == _selectedSheetKey))
                        ? _selectedSheetKey
                        : '__ALL__',
                    decoration: const InputDecoration(
                      labelText: 'Phạm vi phân tích (từ Sổ điểm GV đã đồng bộ)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: '__ALL__',
                        child: Text('Tất cả lớp/môn đã tải (${_savedSheets.length} sổ)'),
                      ),
                      ..._savedSheets.map((sh) => DropdownMenuItem(
                            value: sh.storageKey,
                            child: Text('${sh.className} - ${sh.subjectName} (${sh.rows.length} HS)'),
                          )),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedSheetKey = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _copyAnalyticsZalo(an),
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copy Phổ điểm & HS cần kèm (Zalo)'),
                    ),
                  ),
                ] else
                  Text(
                    'Chưa có sổ điểm HK $_hocKy nào được tải về máy. Hãy mở tiện ích "Sổ điểm GV" và đồng bộ lớp/môn một lần — Phổ điểm & Cảnh báo HS tụt điểm sẽ tự động phân tích ngay tại đây.',
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ),
        if (_savedSheets.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              _statPill('ĐTB chung', an.avgDtb != null ? an.avgDtb!.toStringAsFixed(2) : '-', accent, isDark),
              const SizedBox(width: 6),
              _statPill('HS yếu', '${an.weakStudents.length}', Colors.red, isDark),
              const SizedBox(width: 6),
              _statPill('Tụt ≥1.5đ', '${an.dropStudents.length}', Colors.deepOrange, isDark),
            ],
          ),
          if (an.scoredCount > 0) ...[
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Phổ điểm chuẩn TT22 (${an.scoredCount} HS có điểm${an.noScore > 0 ? ' • ${an.noScore} chưa có điểm' : ''})',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                    const SizedBox(height: 10),
                    _distBar('Tốt (≥ 8.0)', an.tot, an.scoredCount, Colors.green),
                    const SizedBox(height: 7),
                    _distBar('Khá (6.5 – 7.9)', an.kha, an.scoredCount, Colors.blue),
                    const SizedBox(height: 7),
                    _distBar('Đạt (5.0 – 6.4)', an.dat, an.scoredCount, Colors.amber.shade800),
                    const SizedBox(height: 7),
                    _distBar('Chưa đạt (< 5.0)', an.chuaDat, an.scoredCount, Colors.red),
                  ],
                ),
              ),
            ),
          ],
          if (an.dropStudents.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Cảnh báo tụt điểm sớm ≥ 1.5 điểm (${an.dropStudents.length} HS)',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 6),
            ...an.dropStudents.take(25).map((d) => Card(
                  margin: const EdgeInsets.only(bottom: 7),
                  child: ListTile(
                    dense: true,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0x22EA580C),
                      child: Icon(Icons.trending_down_rounded, color: Colors.deepOrange, size: 19),
                    ),
                    title: Text(
                      '${d.name} (${d.className} • ${d.subjectName})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    subtitle: Text(d.detail, style: const TextStyle(fontSize: 12)),
                  ),
                )),
          ],
          const SizedBox(height: 12),
          Text(
            'Học sinh dưới trung bình / Chưa đạt (${an.weakStudents.length} HS)',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          const SizedBox(height: 6),
          if (an.weakStudents.isEmpty)
            _emptyHint(cs, 'Không có học sinh nào dưới 5.0 hoặc Chưa đạt trong phạm vi đã chọn.')
          else
            ...an.weakStudents.take(30).map((w) => Card(
                  margin: const EdgeInsets.only(bottom: 7),
                  child: ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      backgroundColor: Colors.red.withOpacity(0.14),
                      child: Text(
                        w.scoreLabel,
                        style: const TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    title: Text(
                      '${w.name} (${w.className} • ${w.subjectName})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    subtitle: w.detail.isEmpty
                        ? null
                        : Text(w.detail, style: const TextStyle(fontSize: 12)),
                  ),
                )),
        ],
      ],
    );
  }

  Widget _distBar(String label, int count, int total, Color color) {
    final ratio = total > 0 ? (count / total).clamp(0.0, 1.0) : 0.0;
    final pct = (ratio * 100).toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
            Text(
              '$count HS ($pct%)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            backgroundColor: color.withOpacity(0.14),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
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
            Text(val, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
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

class _WeakStudentAlert {
  final String name;
  final String className;
  final String subjectName;
  final String scoreLabel;
  final String detail;
  final double sortScore;

  const _WeakStudentAlert({
    required this.name,
    required this.className,
    required this.subjectName,
    required this.scoreLabel,
    required this.detail,
    required this.sortScore,
  });
}

class _DropStudentAlert {
  final String name;
  final String className;
  final String subjectName;
  final double dropAmount;
  final String detail;

  const _DropStudentAlert({
    required this.name,
    required this.className,
    required this.subjectName,
    required this.dropAmount,
    required this.detail,
  });
}

class _GradeAnalytics {
  final int sheetCount;
  final int tot;
  final int kha;
  final int dat;
  final int chuaDat;
  final int noScore;
  final int commentDat;
  final int commentCd;
  final double? avgDtb;
  final int scoredCount;
  final List<_WeakStudentAlert> weakStudents;
  final List<_DropStudentAlert> dropStudents;

  const _GradeAnalytics({
    required this.sheetCount,
    required this.tot,
    required this.kha,
    required this.dat,
    required this.chuaDat,
    required this.noScore,
    required this.commentDat,
    required this.commentCd,
    required this.avgDtb,
    required this.scoredCount,
    required this.weakStudents,
    required this.dropStudents,
  });
}
