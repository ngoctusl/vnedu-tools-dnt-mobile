import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';

/// Trung tâm GVBM 2.0 (Gói GVBM):
/// - Tab 1: Cảnh báo thiếu điểm & trạng thái khóa sổ theo học kỳ
/// - Tab 2: Kế hoạch cá nhân (KHCN - edu.khcn.*)
/// - Tab 3: Sổ Liên Lạc đột xuất GVBM (phpviet_truong.sll_gvbm_dot_xuat)
/// - Tab 4: Ký số Học bạ môn dạy, Phổ điểm & Miễn giảm môn học
class GvbmHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;

  const GvbmHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
  });

  @override
  State<GvbmHubScreen> createState() => _GvbmHubScreenState();
}

class _GvbmHubScreenState extends State<GvbmHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _hocKy = 1;
  bool _loadingAudit = false;
  bool _loadingKhcn = false;
  bool _loadingExt = false;
  bool _sendingSll = false;
  String? _auditError;
  String? _khcnError;

  List<Map<String, dynamic>> _lopMon = [];
  List<Map<String, dynamic>> _thieuDiem = [];
  List<Map<String, dynamic>> _khoaSo = [];
  List<Map<String, dynamic>> _khcnItems = [];
  List<Map<String, dynamic>> _hocBaMon = [];
  List<Map<String, dynamic>> _mienGiam = [];
  List<Map<String, dynamic>> _phoDiem = [];

  String _selectedLopId = '';
  final TextEditingController _sllCtrl = TextEditingController();

  static const List<String> _sllTemplates = [
    'Phụ huynh nhắc em hoàn thành đầy đủ bài tập về nhà và chuẩn bị bài trước khi đến lớp.',
    'Em có tiến bộ rõ rệt trong tiết kiểm tra vừa qua, mong gia đình tiếp tục động viên em.',
    'Em còn thiếu điểm kiểm tra thường xuyên, đề nghị em ôn tập để kiểm tra bổ sung trong tuần này.',
    'Em cần tập trung nghe giảng hơn trong giờ học và ghi chép bài đầy đủ.',
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
  }

  @override
  void didUpdateWidget(covariant GvbmHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      if (_lopMon.isEmpty && !_loadingAudit) {
        _loadGradeAudit();
      }
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _sllCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadGradeAudit() async {
    setState(() {
      _loadingAudit = true;
      _auditError = null;
    });
    final res = await VnEduV2ApiService.fetchGvbmGradeAudit(
      widget.getWebController(),
      hocKy: _hocKy,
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
      _lopMon = lops;
      _thieuDiem = _asMaps(res['thieuDiemHs']);
      _khoaSo = _asMaps(res['khoaSo']);
      if (_selectedLopId.isEmpty && lops.isNotEmpty) {
        _selectedLopId = (lops.first['lop_id'] ?? lops.first['id'] ?? '').toString();
      }
    });
  }

  Future<void> _loadKhcn() async {
    setState(() {
      _loadingKhcn = true;
      _khcnError = null;
    });
    final res = await VnEduV2ApiService.fetchKhcnList(widget.getWebController());
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _loadingKhcn = false;
        _khcnError = (res['error'] ?? 'Không tải được danh sách KHCN.').toString();
      });
      return;
    }
    setState(() {
      _loadingKhcn = false;
      _khcnItems = _asMaps(res['items']);
    });
  }

  Future<void> _loadExtended() async {
    setState(() => _loadingExt = true);
    final res = await VnEduV2ApiService.fetchGvbmExtended(
      widget.getWebController(),
      hocKy: _hocKy,
    );
    if (!mounted) return;
    setState(() {
      _loadingExt = false;
      _hocBaMon = _asMaps(res['hocBaMonPhu']);
      _mienGiam = _asMaps(res['mienGiam']);
      _phoDiem = _asMaps(res['phoDiem']);
    });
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
        const SnackBar(content: Text('Chưa có lớp giảng dạy. Hãy tải dữ liệu ở Tab 1 trước.')),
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
    const accent = Color(0xFF0284C7);

    return Column(
      children: [
        Container(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          child: TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: accent,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.fact_check_rounded, size: 17), text: 'Thiếu điểm'),
              Tab(icon: Icon(Icons.assignment_rounded, size: 17), text: 'KH cá nhân'),
              Tab(icon: Icon(Icons.sms_rounded, size: 17), text: 'SLL GVBM'),
              Tab(icon: Icon(Icons.bar_chart_rounded, size: 17), text: 'HB & Phổ điểm'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildAuditTab(cs, isDark, accent),
              _buildKhcnTab(cs, isDark, accent),
              _buildSllTab(cs, isDark, accent),
              _buildExtendedTab(cs, isDark, accent),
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_stories_rounded, color: Color(0xFF0284C7)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Kiểm tra thiếu điểm & Khóa sổ (Chỉ đọc)',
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
                          _loadGradeAudit();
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
                        onPressed: _loadingAudit ? null : _loadGradeAudit,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loadingAudit
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loadingAudit ? 'Đang quét...' : 'Quét thiếu điểm ngay'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(onPressed: widget.onOpenVnEduWeb, child: const Text('Mở vnEdu')),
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
            _statPill('Lớp/môn dạy', '${_lopMon.length}', accent, isDark),
            const SizedBox(width: 8),
            _statPill('Cảnh báo thiếu', '${_thieuDiem.length}', Colors.orange, isDark),
            const SizedBox(width: 8),
            _statPill('Mục khóa sổ', '${_khoaSo.length}', Colors.purple, isDark),
          ],
        ),
        const SizedBox(height: 12),
        if (_thieuDiem.isEmpty && !_loadingAudit)
          _emptyHint('Chưa có cảnh báo thiếu điểm (bấm "Quét thiếu điểm ngay" sau khi đăng nhập vnEdu).')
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
                subtitle: Text(sub.isEmpty ? item.toString() : sub, maxLines: 2),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildKhcnTab(ColorScheme cs, bool isDark, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Kế hoạch cá nhân (KHCN - edu.khcn.*)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'Theo dõi danh sách KHCN đã nộp và trạng thái duyệt của Tổ trưởng / BGH.',
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _loadingKhcn ? null : _loadKhcn,
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  icon: _loadingKhcn
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(_loadingKhcn ? 'Đang tải KHCN...' : 'Tải danh sách KHCN'),
                ),
                if (_khcnError != null) ...[
                  const SizedBox(height: 8),
                  Text(_khcnError!, style: TextStyle(color: cs.error, fontSize: 12.5)),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_khcnItems.isEmpty && !_loadingKhcn)
          _emptyHint('Chưa có dữ liệu KHCN. Bấm "Tải danh sách KHCN" khi đã đăng nhập vnEdu.')
        else
          ..._khcnItems.map((it) {
            final name = (it['ten'] ?? it['tieu_de'] ?? it['title'] ?? 'Kế hoạch cá nhân').toString();
            final status = (it['trang_thai_text'] ?? it['status'] ?? it['trang_thai'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.assignment_turned_in_rounded, color: accent),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(status.isEmpty ? 'Đã đồng bộ từ vnEdu' : 'Trạng thái: $status'),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSllTab(ColorScheme cs, bool isDark, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gửi Sổ Liên Lạc đột xuất GVBM',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 10),
                if (_lopMon.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: _lopMon.any((l) => (l['lop_id'] ?? l['id'] ?? '').toString() == _selectedLopId)
                        ? _selectedLopId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Chọn lớp giảng dạy',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _lopMon.map((l) {
                      final id = (l['lop_id'] ?? l['id'] ?? '').toString();
                      final label = (l['ten_lop'] ?? l['ten'] ?? 'Lớp $id').toString();
                      return DropdownMenuItem(value: id, child: Text(label));
                    }).toList(),
                    onChanged: (v) => setState(() => _selectedLopId = v ?? ''),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _loadGradeAudit,
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text('Tải danh sách lớp đang dạy'),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _sllTemplates.map((tpl) {
                    return ActionChip(
                      label: Text(
                        tpl.length > 34 ? '${tpl.substring(0, 34)}...' : tpl,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () => setState(() => _sllCtrl.text = tpl),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sllCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung gửi phụ huynh',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _sendingSll ? null : _sendSll,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: const Icon(Icons.send_rounded, size: 18),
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

  Widget _buildExtendedTab(ColorScheme cs, bool isDark, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Ký số Học bạ môn dạy, Phổ điểm & Miễn giảm',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _loadingExt ? null : _loadExtended,
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  icon: _loadingExt
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.sync_rounded, size: 18),
                  label: Text(_loadingExt ? 'Đang tải...' : 'Tải Học bạ số & Phổ điểm'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _statPill('HB chờ ký', '${_hocBaMon.length}', accent, isDark),
            const SizedBox(width: 8),
            _statPill('Phổ điểm', '${_phoDiem.length}', Colors.teal, isDark),
            const SizedBox(width: 8),
            _statPill('Miễn giảm', '${_mienGiam.length}', Colors.deepPurple, isDark),
          ],
        ),
        const SizedBox(height: 10),
        if (_hocBaMon.isEmpty && _mienGiam.isEmpty && _phoDiem.isEmpty && !_loadingExt)
          _emptyHint('Bấm "Tải Học bạ số & Phổ điểm" để xem danh sách ký Học bạ môn phụ, miễn giảm môn học và phổ điểm.')
        else ...[
          for (final hb in _hocBaMon.take(25))
            Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                leading: Icon(Icons.verified_outlined, color: accent),
                title: Text((hb['ten_lop'] ?? hb['ho_ten'] ?? 'Học bạ môn dạy').toString()),
                subtitle: Text((hb['ten_mon'] ?? hb['trang_thai'] ?? 'Chờ ký số SmartCA').toString()),
              ),
            ),
          for (final mg in _mienGiam.take(15))
            Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                leading: const Icon(Icons.rule_rounded, color: Colors.deepPurple),
                title: Text((mg['ho_ten'] ?? mg['ten_hs'] ?? 'HS miễn giảm môn').toString()),
                subtitle: Text((mg['ten_mon'] ?? mg['ly_do'] ?? '').toString()),
              ),
            ),
        ],
      ],
    );
  }

  Widget _statPill(String label, String value, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Colors.grey)),
    );
  }
}
