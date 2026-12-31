import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';
import '../services/app_shared_data_store.dart';

/// Trợ lý GVCN 2.1 (Gói GVCN — 100% API xác thực + mở nhanh phân hệ vnEdu):
/// - Tab 1: Chốt Rèn luyện / Hạnh kiểm & Nhận xét Học bạ chuẩn TT 22 (gom nhận xét GVBM)
/// - Tab 2: Khen thưởng – Kỷ luật lớp chủ nhiệm + mở nhanh Sổ Nề nếp
/// - Tab 3: Sổ Liên Lạc đột xuất lớp chủ nhiệm + mở nhanh Ủy quyền / Quản lý SMS
/// - Tab 4: Danh sách Bán trú (copy báo ăn Zalo), Sức khỏe Y tế & Cổng mở nhanh Biến động lớp / Xét TN THCS
class GvcnHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;
  final VoidCallback? onOpenHocBaSllHub;

  const GvcnHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
    required this.onOpenVnEduModule,
    this.onOpenHocBaSllHub,
  });

  @override
  State<GvcnHubScreen> createState() => _GvcnHubScreenState();
}

class _GvcnHubScreenState extends State<GvcnHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _hocKy = 1;
  int _seenDomainVer = -1;
  int _currentDomainVer() {
    final s = AppSharedDataStore.instance;
    return s.domainVersion(SharedDataDomain.gvcn) +
        s.domainVersion(SharedDataDomain.students) +
        s.domainVersion(SharedDataDomain.soKet);
  }
  bool _loading = false;
  bool _hasLoaded = false;
  bool _saving = false;
  List<Map<String, dynamic>> _lopCnList = [];
  String? _error;

  String _activeLopId = '';
  String _activeLopName = '';
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _nxGvbm = [];
  List<Map<String, dynamic>> _khenThuong = [];
  List<Map<String, dynamic>> _kyLuat = [];
  List<Map<String, dynamic>> _banTru = [];
  List<Map<String, dynamic>> _sucKhoe = [];

  final TextEditingController _sllCtrl = TextEditingController();

  static const Map<String, String> _tt22Suggestions = {
    'Tốt':
        'Chăm ngoan, lễ phép, chấp hành tốt nội quy nhà trường; tích cực tham gia hoạt động tập thể và đạt kết quả học tập tốt.',
    'Khá':
        'Có ý thức kỷ luật tốt, hòa đồng với bạn bè; cần phát huy tính tự giác hơn trong học tập để đạt kết quả cao hơn.',
    'Đạt':
        'Chấp hành cơ bản nội quy lớp học; cần rèn luyện thêm sự tập trung, đi học chuyên cần và tích cực tham gia hoạt động lớp.',
    'Chưa đạt':
        'Cần nghiêm túc rút kinh nghiệm trong việc chấp hành nội quy, chuyên cần và phối hợp chặt chẽ hơn với gia đình để tiến bộ.',
  };

  static const List<String> _gvcnSllTemplates = [
    'Thông báo: Hôm nay em nghỉ học chưa có phép. Đề nghị gia đình phối hợp kiểm tra và báo lại cho GVCN.',
    'Kính mời quý phụ huynh tham dự buổi họp phụ huynh sơ kết cuối kỳ của lớp đúng giờ.',
    'Tuần này em thực hiện tốt nề nếp và tích cực phát biểu xây dựng bài. Gia đình tiếp tục động viên em.',
  ];

  void _hydrateFromStore(AppSharedDataStore st) {
    final res = st.gvcnHomeroomData;
    if (res.isEmpty || res['ok'] != true) return;
    _hasLoaded = true;
    _lopCnList = _asMaps(res['lopCnList']);
    _activeLopId = (res['activeLopId'] ?? _activeLopId).toString();
    _activeLopName = (res['activeLopName'] ?? _activeLopName).toString();
    _students = _asMaps(res['students']);
    _nxGvbm = _asMaps(res['nxGvbm']);
    _khenThuong = _asMaps(res['khenThuong']);
    _kyLuat = _asMaps(res['kyLuat']);
    _banTru = _asMaps(res['banTru']);
    _sucKhoe = _asMaps(res['sucKhoe']);
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    bool changed = false;
    if (_hocKy != st.hocKy) {
      _hocKy = st.hocKy;
      changed = true;
    }
    if (!_hasLoaded && st.gvcnHomeroomData.isNotEmpty) {
      _hydrateFromStore(st);
      changed = true;
    }
    if (changed) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    final st = AppSharedDataStore.instance;
    _hocKy = st.hocKy;
    if (st.activeHomeroomLopId.isNotEmpty) {
      _activeLopId = st.activeHomeroomLopId;
      _activeLopName = st.activeHomeroomLopName;
    }
    _hydrateFromStore(st);
    st.addListener(_onSharedStoreChanged);
  }

  @override
  void didUpdateWidget(covariant GvcnHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      final ver = _currentDomainVer();
      final dirty = _seenDomainVer >= 0 && ver != _seenDomainVer;
      if ((_students.isEmpty || dirty) && !_loading) {
        _seenDomainVer = ver;
        _loadHomeroom();
      }
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _tabCtrl.dispose();
    _sllCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadHomeroom({bool force = false, String? lopId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await VnEduV2ApiService.fetchGvcnHomeroomData(
      widget.getWebController(),
      hocKy: _hocKy,
      selectedLopId: lopId ?? (_activeLopId.isNotEmpty ? _activeLopId : null),
      force: force,
    );
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _loading = false;
        _error = (res['error'] ?? 'Không tải được dữ liệu lớp chủ nhiệm.').toString();
      });
      return;
    }
    setState(() {
      _loading = false;
      _hasLoaded = true;
      _lopCnList = _asMaps(res['lopCnList']);
      _activeLopId = (res['activeLopId'] ?? '').toString();
      _activeLopName = (res['activeLopName'] ?? '').toString();
      _students = _asMaps(res['students']);
      _nxGvbm = _asMaps(res['nxGvbm']);
      _khenThuong = _asMaps(res['khenThuong']);
      _kyLuat = _asMaps(res['kyLuat']);
      _banTru = _asMaps(res['banTru']);
      _sucKhoe = _asMaps(res['sucKhoe']);
    });
    AppSharedDataStore.instance.ingestGvcnHomeroom(res);
  }

  Future<void> _copyMealReport() async {
    final today = DateTime.now();
    final d =
        '${today.day.toString().padLeft(2, '0')}/${today.month.toString().padLeft(2, '0')}/${today.year}';
    final msg = 'BÁO ĂN BÁN TRÚ LỚP $_activeLopName ($d):\n'
        '- Tổng HS bán trú: ${_banTru.length}\n'
        '- Sĩ số lớp: ${_students.length}';
    await Clipboard.setData(ClipboardData(text: msg));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã copy báo ăn bán trú để dán vào nhóm Zalo bếp!')),
    );
  }

  Future<void> _openRemarkDialog(Map<String, dynamic> hs) async {
    final hsId = (hs['id'] ?? hs['hoc_sinh_id'] ?? '').toString();
    final hsName = (hs['ho_ten'] ?? hs['ten'] ?? 'Học sinh').toString();
    String selectedHk = 'Tốt';
    bool ghiHocBa = true;
    final ctrl = TextEditingController(text: _tt22Suggestions['Tốt']);

    final gvbmMatch = _nxGvbm
        .where((n) => (n['hoc_sinh_id'] ?? n['id'] ?? '').toString() == hsId)
        .toList();
    final gvbmPreview = gvbmMatch.isNotEmpty
        ? VnEduV2ApiService.cleanApiText(gvbmMatch.first['nhan_xet'] ?? gvbmMatch.first['nx'] ?? '')
        : '';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) => AlertDialog(
          title: Text('Chốt Rèn luyện & Học bạ\n$hsName', style: const TextStyle(fontSize: 15.5)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (gvbmPreview.isNotEmpty) ...[
                  Text(
                    'Gom nhận xét GVBM: $gvbmPreview',
                    style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
                  ),
                  const SizedBox(height: 8),
                ],
                Wrap(
                  spacing: 6,
                  children: _tt22Suggestions.keys.map((lvl) {
                    return ChoiceChip(
                      label: Text(lvl),
                      selected: selectedHk == lvl,
                      onSelected: (_) {
                        setDState(() {
                          selectedHk = lvl;
                          ctrl.text = _tt22Suggestions[lvl] ?? '';
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Nhận xét GVCN (chuẩn Thông tư 22)',
                    border: OutlineInputBorder(),
                  ),
                ),
                CheckboxListTile(
                  value: ghiHocBa,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ghi đồng bộ thẳng vào Học bạ', style: TextStyle(fontSize: 13)),
                  onChanged: (v) => setDState(() => ghiHocBa = v ?? true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu lên vnEdu')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    final res = await VnEduV2ApiService.saveGvcnConductAndRemark(
      widget.getWebController(),
      lopId: _activeLopId,
      hocSinhId: hsId,
      hocKy: _hocKy,
      hanhKiem: selectedHk,
      nhanXet: ctrl.text.trim(),
      ghiHocBa: ghiHocBa,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['ok'] == true) {
      AppSharedDataStore.instance.markDirty(SharedDataDomain.gvcn);
      AppSharedDataStore.instance.markDirty(SharedDataDomain.bgh);
      _seenDomainVer = _currentDomainVer();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã lưu Rèn luyện ($selectedHk) & Nhận xét cho $hsName.'
              : 'Lưu chưa thành công. Hãy kiểm tra phiên vnEdu.',
        ),
      ),
    );
  }

  Future<void> _sendGvcnSll() async {
    final text = _sllCtrl.text.trim();
    if (text.isEmpty || _activeLopId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hãy tải lớp chủ nhiệm và nhập nội dung SLL trước.')),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Gửi SLL lớp $_activeLopName'),
        content: Text('Xác nhận gửi thông báo sau lên vnEdu?\n\n"$text"'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi ngay')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    final res = await VnEduV2ApiService.sendQuickSll(
      widget.getWebController(),
      mode: 'gvcn',
      lopId: _activeLopId,
      content: text,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['ok'] == true) {
      AppSharedDataStore.instance.markDirty(SharedDataDomain.gvcn);
      _seenDomainVer = _currentDomainVer();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi SLL GVCN lớp $_activeLopName.'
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
              Tab(icon: Icon(Icons.menu_book_rounded, size: 17), text: 'Hạnh kiểm & HB'),
              Tab(icon: Icon(Icons.military_tech_rounded, size: 17), text: 'KT – Kỷ luật'),
              Tab(icon: Icon(Icons.mark_chat_unread_rounded, size: 17), text: 'SLL & SMS'),
              Tab(icon: Icon(Icons.restaurant_rounded, size: 17), text: 'Bán trú & Y tế'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildConductTab(cs, accent),
              _buildDisciplineTab(cs, isDark, accent),
              _buildSllTab(cs, accent),
              _buildBoardingHealthTab(cs, isDark, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConductTab(ColorScheme cs, Color accent) {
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
                    Icon(Icons.school_rounded, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _activeLopName.isEmpty
                            ? 'Lớp chủ nhiệm (Chốt Hạnh kiểm & Học bạ)'
                            : 'Lớp chủ nhiệm: $_activeLopName (${_students.length} HS)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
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
                          _loadHomeroom(force: true);
                        }
                      },
                    ),
                  ],
                ),
                if (_lopCnList.length > 1) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _lopCnList.any((l) => (l['id'] ?? l['lop_id'] ?? l['lop_hoc_id'] ?? '').toString() == _activeLopId)
                        ? _activeLopId
                        : (_lopCnList.first['id'] ?? _lopCnList.first['lop_id'] ?? _lopCnList.first['lop_hoc_id'] ?? '').toString(),
                    decoration: const InputDecoration(
                      labelText: 'Chọn lớp chủ nhiệm',
                      isDense: true,
                    ),
                    items: _lopCnList.map((l) {
                      final id = (l['id'] ?? l['lop_id'] ?? l['lop_hoc_id'] ?? '').toString();
                      final name = (l['ten'] ?? l['ten_lop'] ?? l['name'] ?? 'Lớp $id').toString();
                      return DropdownMenuItem(value: id, child: Text(name));
                    }).toList(),
                    onChanged: (v) {
                      if (v != null && v != _activeLopId) {
                        setState(() => _activeLopId = v);
                        final matched = _lopCnList.where((l) => (l['lop_id'] ?? l['id'] ?? '').toString() == v).toList();
                        final lname = matched.isNotEmpty ? (matched.first['ten_lop'] ?? matched.first['name'] ?? '').toString() : '';
                        AppSharedDataStore.instance.setActiveHomeroomClass(v, lname);
                        _loadHomeroom(force: true, lopId: v);
                      }
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loading ? null : () => _loadHomeroom(force: true),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loading ? 'Đang tải...' : 'Tải lớp chủ nhiệm'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(onPressed: widget.onOpenVnEduWeb, child: const Text('Mở vnEdu')),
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
        if (_students.isEmpty && !_loading)
          _emptyHint(cs, _hasLoaded ? 'Tài khoản hiện tại chưa được phân công chủ nhiệm lớp nào trong năm học này.' : 'Chưa tải danh sách học sinh lớp chủ nhiệm. Bấm "Tải lớp chủ nhiệm" sau khi đăng nhập vnEdu.')
        else
          ..._students.asMap().entries.map((entry) {
            final idx = entry.key + 1;
            final hs = entry.value;
            final name = (hs['ho_ten'] ?? hs['ten'] ?? 'Học sinh #$idx').toString();
            final dob = (hs['ngay_sinh'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: accent.withOpacity(0.14),
                  child: Text('$idx', style: TextStyle(color: accent, fontWeight: FontWeight.w800)),
                ),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: dob.isEmpty ? null : Text('NS: $dob', style: const TextStyle(fontSize: 12)),
                trailing: FilledButton.tonal(
                  onPressed: _saving ? null : () => _openRemarkDialog(hs),
                  child: const Text('Chốt RL', style: TextStyle(fontSize: 12)),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildDisciplineTab(ColorScheme cs, bool isDark, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            _statPill('Khen thưởng', '${_khenThuong.length}', Colors.green, isDark),
            const SizedBox(width: 8),
            _statPill('Kỷ luật', '${_kyLuat.length}', Colors.redAccent, isDark),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            leading: Icon(Icons.fact_check_rounded, color: accent),
            title: const Text('Mở Sổ Nề nếp trên vnEdu', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Cập nhật điểm thi đua, vi phạm nề nếp trực tiếp'),
            trailing: Icon(Icons.open_in_new_rounded, color: accent),
            onTap: () => widget.onOpenVnEduModule(VnEduV2ApiService.kModNeNep, 'Sổ Nề nếp'),
          ),
        ),
        const SizedBox(height: 10),
        if (_khenThuong.isEmpty && _kyLuat.isEmpty)
          _emptyHint(cs, 'Chưa có bản ghi Khen thưởng / Kỷ luật (bấm "Tải lớp chủ nhiệm" ở Tab 1).')
        else ...[
          if (_khenThuong.isNotEmpty) ...[
            const Text('Khen thưởng', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            ..._khenThuong.map((it) => Card(
                  margin: const EdgeInsets.only(bottom: 7),
                  child: ListTile(
                    leading: const Icon(Icons.emoji_events_rounded, color: Colors.green),
                    title: Text((it['ho_ten'] ?? it['ten_lop'] ?? it['ten'] ?? 'Khen thưởng').toString()),
                    subtitle: Text((it['noi_dung'] ?? it['ly_do'] ?? '').toString()),
                  ),
                )),
          ],
          if (_kyLuat.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Kỷ luật / Nhắc nhở', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            ..._kyLuat.map((it) => Card(
                  margin: const EdgeInsets.only(bottom: 7),
                  child: ListTile(
                    leading: const Icon(Icons.report_problem_rounded, color: Colors.redAccent),
                    title: Text((it['ho_ten'] ?? it['ten_lop'] ?? it['ten'] ?? 'Kỷ luật').toString()),
                    subtitle: Text((it['noi_dung'] ?? it['ly_do'] ?? '').toString()),
                  ),
                )),
          ],
        ],
      ],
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
                Text(
                  _activeLopName.isEmpty
                      ? 'Sổ Liên Lạc đột xuất GVCN'
                      : 'SLL đột xuất lớp $_activeLopName',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _gvcnSllTemplates.map((tpl) {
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
                    labelText: 'Nội dung tin nhắn gửi phụ huynh cả lớp',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _sendGvcnSll,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: const Text('Gửi SLL lớp'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: widget.onOpenHocBaSllHub ??
                          () => widget.onOpenVnEduModule(
                                VnEduV2ApiService.kModUyQuyenSms,
                                'Ủy quyền / Quản lý SMS',
                              ),
                      icon: const Icon(Icons.verified_user_rounded, size: 18),
                      label: Text(widget.onOpenHocBaSllHub != null
                          ? 'Mở Học bạ–SLL'
                          : 'Quản lý SMS'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBoardingHealthTab(ColorScheme cs, bool isDark, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            _statPill('HS Bán trú', '${_banTru.length}', accent, isDark),
            const SizedBox(width: 8),
            _statPill('Hồ sơ Y tế', '${_sucKhoe.length}', Colors.teal, isDark),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tác vụ nhanh GVCN (Bán trú, Y tế, Biến động, Tốt nghiệp)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _copyMealReport,
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copy báo ăn Zalo'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModBaoAnBanTru,
                        'Quản lý bữa ăn bán trú',
                      ),
                      icon: const Icon(Icons.restaurant_menu_rounded, size: 17),
                      label: const Text('Báo ăn vnEdu'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModYTe,
                        'Y tế học đường',
                      ),
                      icon: const Icon(Icons.medical_services_outlined, size: 17),
                      label: const Text('Y tế'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModChuyenLop,
                        'Chuyển lớp',
                      ),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                      label: const Text('Chuyển lớp'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModNghiHoc,
                        'Học sinh nghỉ học',
                      ),
                      icon: const Icon(Icons.person_off_outlined, size: 17),
                      label: const Text('Nghỉ học'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModXetTnThcs,
                        'Xét tốt nghiệp THCS',
                      ),
                      icon: const Icon(Icons.workspace_premium_outlined, size: 17),
                      label: const Text('Xét TN THCS'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final callName = AppSharedDataStore.instance.capHoc == 1
                            ? 'app.sochunhiemTH.serv.exportExcelTH.exportExcelTH'
                            : 'app.sochunhiem.serv.exportExcelSoChuNhiem.exportExcel';
                        final r = await VnEduV2ApiService.triggerVnEduExport(
                          widget.getWebController(),
                          callName: callName,
                          extraParams: {'lop_id': _activeLopId, 'hoc_ky': _hocKy},
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Đang tải Excel Sổ chủ nhiệm từ vnEdu...'
                                  : 'Chưa xuất được Excel — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.table_view_rounded, size: 17),
                      label: const Text('Xuất Excel Sổ CN'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModLyDoNghi,
                        'Thống kê lý do nghỉ học',
                      ),
                      icon: const Icon(Icons.fact_check_outlined, size: 17),
                      label: const Text('Lý do nghỉ học'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final r = await VnEduV2ApiService.triggerVnEduExport(
                          widget.getWebController(),
                          callName: 'app.diemdanh.ly_so_nghi_excel',
                          extraParams: {'lop_id': _activeLopId},
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Đang tải Excel Lý do nghỉ học từ vnEdu...'
                                  : 'Chưa xuất được Excel — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: const Text('Excel Lý do nghỉ'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_banTru.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Danh sách học sinh bán trú (${_banTru.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 6),
          ..._banTru.take(30).map((hs) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.lunch_dining_rounded, color: accent),
                  title: Text((hs['ho_ten'] ?? hs['ten'] ?? 'Học sinh bán trú').toString(),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              )),
        ],
        if (_sucKhoe.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Chỉ số sức khỏe gần nhất (${_sucKhoe.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 6),
          ..._sucKhoe.take(25).map((sk) {
            final name = (sk['ho_ten'] ?? sk['ten'] ?? 'Học sinh').toString();
            final detail = [
              if (sk['chieu_cao'] != null) 'Cao: ${sk['chieu_cao']}cm',
              if (sk['can_nang'] != null) 'Nặng: ${sk['can_nang']}kg',
              if (sk['bmi'] != null) 'BMI: ${sk['bmi']}',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.monitor_heart_outlined, color: Colors.teal),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: detail.isEmpty ? null : Text(detail),
              ),
            );
          }),
        ],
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
            Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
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
