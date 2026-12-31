import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';
import '../services/app_shared_data_store.dart';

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
  int _hocKy = 1;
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

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    bool changed = false;
    if (_hocKy != st.hocKy) {
      _hocKy = st.hocKy;
      changed = true;
    }
    if (!_hasLoaded && st.gvbmAuditData.isNotEmpty) {
      _hydrateFromStore(st);
      changed = true;
    }
    if (changed) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    final st = AppSharedDataStore.instance;
    _hocKy = st.hocKy;
    _hydrateFromStore(st);
    st.addListener(_onSharedStoreChanged);
  }

  @override
  void didUpdateWidget(covariant GvbmHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      final ver = _currentDomainVer();
      final dirty = _seenDomainVer >= 0 && ver != _seenDomainVer;
      if ((_lopMon.isEmpty || dirty) && !_loadingAudit) {
        _seenDomainVer = ver;
        _loadGradeAudit();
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

  Future<void> _loadGradeAudit({bool force = false}) async {
    setState(() {
      _loadingAudit = true;
      _auditError = null;
    });
    final res = await VnEduV2ApiService.fetchGvbmGradeAudit(
      widget.getWebController(),
      hocKy: _hocKy,
      capHoc: AppSharedDataStore.instance.capHoc,
      force: force,
    );
    if (!mounted) return;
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
      final name = (item['ho_ten'] ?? item['ten_hs'] ?? item['ten_lop'] ?? 'Học sinh').toString();
      final lop = (item['ten_lop'] ?? '').toString();
      final mon = (item['ten_mon'] ?? '').toString();
      final thieu = (item['so_cot_thieu'] ?? '').toString();
      lines.add('- $name${lop.isNotEmpty ? ' ($lop)' : ''}${mon.isNotEmpty ? ' • $mon' : ''}${thieu.isNotEmpty ? ' • thiếu $thieu cột' : ''}');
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
            labelColor: accent,
            unselectedLabelColor: cs.onSurfaceVariant,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.fact_check_rounded, size: 18), text: 'Thiếu điểm'),
              Tab(icon: Icon(Icons.sms_rounded, size: 18), text: 'SLL GVBM'),
              Tab(icon: Icon(Icons.verified_outlined, size: 18), text: 'HB & KHCN'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildAuditTab(cs, isDark, accent),
              _buildSllTab(cs, accent),
              _buildHocBaKhcnTab(cs, isDark, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAuditTab(ColorScheme cs, bool isDark, Color accent) {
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
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModMienGiamHs,
                        'Miễn giảm môn học',
                      ),
                      icon: const Icon(Icons.rule_rounded, size: 17),
                      label: const Text('Miễn giảm HS'),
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
