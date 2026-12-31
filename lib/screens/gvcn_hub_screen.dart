import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';

/// Trợ lý GVCN 2.0 (Gói GVCN):
/// - Tab 1: Chốt Rèn luyện / Hạnh kiểm & Nhận xét Học bạ 1 chạm (chuẩn TT 22)
/// - Tab 2: Sổ Nề nếp – Khen thưởng – Kỷ luật lớp chủ nhiệm
/// - Tab 3: Sổ Liên Lạc, Báo vắng nhanh & Gửi lại SMS thất bại
/// - Tab 4: Chốt suất ăn bán trú, Sức khỏe Y tế, Biến động lớp & Xét tốt nghiệp THCS
class GvcnHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;

  const GvcnHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
  });

  @override
  State<GvcnHubScreen> createState() => _GvcnHubScreenState();
}

class _GvcnHubScreenState extends State<GvcnHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _hocKy = 1;
  bool _loading = false;
  bool _loadingExt = false;
  bool _saving = false;
  String? _error;

  String _activeLopId = '';
  String _activeLopName = '';
  List<Map<String, dynamic>> _students = [];
  List<Map<String, dynamic>> _nxGvbm = [];
  List<Map<String, dynamic>> _neNep = [];
  List<Map<String, dynamic>> _khenThuong = [];
  List<Map<String, dynamic>> _kyLuat = [];

  List<Map<String, dynamic>> _banTru = [];
  List<Map<String, dynamic>> _sucKhoe = [];
  List<Map<String, dynamic>> _chuyenLop = [];
  List<Map<String, dynamic>> _nghiHoc = [];
  List<Map<String, dynamic>> _smsHistory = [];
  List<Map<String, dynamic>> _xetTn = [];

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

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
  }

  @override
  void didUpdateWidget(covariant GvcnHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      if (_students.isEmpty && !_loading) {
        _loadHomeroom();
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

  Future<void> _loadHomeroom() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await VnEduV2ApiService.fetchGvcnHomeroomData(
      widget.getWebController(),
      hocKy: _hocKy,
    );
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _loading = false;
        _error = (res['error'] ?? 'Không tải được dữ liệu lớp chủ nhiệm.').toString();
      });
      return;
    }
    final lopId = (res['activeLopId'] ?? '').toString();
    setState(() {
      _loading = false;
      _activeLopId = lopId;
      _activeLopName = (res['activeLopName'] ?? '').toString();
      _students = _asMaps(res['students']);
      _nxGvbm = _asMaps(res['nxGvbm']);
      _neNep = _asMaps(res['neNep']);
      _khenThuong = _asMaps(res['khenThuong']);
      _kyLuat = _asMaps(res['kyLuat']);
    });
    if (lopId.isNotEmpty) {
      _loadExtended(lopId);
    }
  }

  Future<void> _loadExtended(String lopId) async {
    setState(() => _loadingExt = true);
    final res = await VnEduV2ApiService.fetchGvcnExtended(
      widget.getWebController(),
      lopId: lopId,
      hocKy: _hocKy,
    );
    if (!mounted) return;
    setState(() {
      _loadingExt = false;
      _banTru = _asMaps(res['banTru']);
      _sucKhoe = _asMaps(res['sucKhoe']);
      _chuyenLop = _asMaps(res['chuyenLop']);
      _nghiHoc = _asMaps(res['nghiHoc']);
      _smsHistory = _asMaps(res['smsHistory']);
      _xetTn = _asMaps(res['xetTotNghiep']);
    });
  }

  Future<void> _copyMealReport() async {
    final today = DateTime.now();
    final d = '${today.day.toString().padLeft(2, '0')}/${today.month.toString().padLeft(2, '0')}/${today.year}';
    final msg = 'BÁO ĂN BÁN TRÚ LỚP $_activeLopName ($d):\n'
        '- Tổng HS bán trú: ${_banTru.length}\n'
        '- Sĩ số lớp: ${_students.length}';
    await Clipboard.setData(ClipboardData(text: msg));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã copy báo ăn bán trú để dán vào nhóm Zalo bếp!')),
    );
  }

  Future<void> _retryFailedSms() async {
    if (_activeLopId.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gửi lại tin SMS thất bại'),
        content: Text('Gửi lại các tin nhắn SLL bị lỗi cho lớp $_activeLopName trên vnEdu?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi lại')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    final res = await VnEduV2ApiService.retryFailedSms(
      widget.getWebController(),
      lopId: _activeLopId,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi yêu cầu gửi lại SMS thất bại.'
              : 'Thao tác chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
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
        ? (gvbmMatch.first['nhan_xet'] ?? gvbmMatch.first['nx'] ?? '').toString()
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
                  Text('Gom nhận xét GVBM: $gvbmPreview',
                      style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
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
    const accent = Color(0xFFEA580C);

    return Column(
      children: [
        Container(
          color: isDark ? const Color(0xFF1A0E08) : Colors.white,
          child: TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: accent,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.menu_book_rounded, size: 17), text: 'Hạnh kiểm & HB'),
              Tab(icon: Icon(Icons.military_tech_rounded, size: 17), text: 'Nề nếp & KT'),
              Tab(icon: Icon(Icons.mark_chat_unread_rounded, size: 17), text: 'SLL & SMS'),
              Tab(icon: Icon(Icons.restaurant_rounded, size: 17), text: 'Bán trú & Y tế'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildConductTab(cs, isDark, accent),
              _buildDisciplineTab(cs, isDark, accent),
              _buildSllTab(cs, isDark, accent),
              _buildBoardingHealthTab(cs, isDark, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConductTab(ColorScheme cs, bool isDark, Color accent) {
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
                          _loadHomeroom();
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
                        onPressed: _loading ? null : _loadHomeroom,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loading ? 'Đang tải...' : 'Tải lớp & gom NX GVBM'),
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
          const Padding(
            padding: EdgeInsets.all(28),
            child: Text(
              'Bấm "Tải lớp & gom NX GVBM" sau khi đăng nhập vnEdu để chốt Rèn luyện & Nhận xét Học bạ 1 chạm.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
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
                  backgroundColor: accent.withValues(alpha: 0.14),
                  child: Text('$idx', style: TextStyle(color: accent, fontWeight: FontWeight.w800)),
                ),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: dob.isEmpty ? null : Text('NS: $dob'),
                trailing: FilledButton.tonal(
                  onPressed: _saving ? null : () => _openRemarkDialog(hs),
                  child: const Text('Chốt NX'),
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
            _pill('Nề nếp', '${_neNep.length}', Colors.indigo, isDark),
            const SizedBox(width: 8),
            _pill('Khen thưởng', '${_khenThuong.length}', Colors.green, isDark),
            const SizedBox(width: 8),
            _pill('Kỷ luật', '${_kyLuat.length}', Colors.red, isDark),
          ],
        ),
        const SizedBox(height: 12),
        if (_neNep.isEmpty && _khenThuong.isEmpty && _kyLuat.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Chưa có bản ghi Nề nếp / Khen thưởng / Kỷ luật (bấm tải dữ liệu ở Tab 1 để đồng bộ).',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
        else ...[
          for (final item in _neNep)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.fact_check_outlined, color: Colors.indigo),
                title: Text((item['ho_ten'] ?? item['noi_dung'] ?? 'Ghi nhận nề nếp').toString()),
                subtitle: Text((item['ngay'] ?? item['ly_do'] ?? '').toString()),
              ),
            ),
        ],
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
                Text(
                  _activeLopName.isEmpty ? 'SLL & Báo vắng nhanh GVCN' : 'SLL & Báo vắng lớp $_activeLopName',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _gvcnSllTemplates.map((tpl) {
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
                    labelText: 'Nội dung gửi phụ huynh lớp chủ nhiệm',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _sendGvcnSll,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: const Icon(Icons.send_rounded, size: 17),
                        label: Text(_saving ? 'Đang gửi...' : 'Gửi SLL lớp'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _saving || _activeLopId.isEmpty ? null : _retryFailedSms,
                      icon: const Icon(Icons.replay_rounded, size: 17),
                      label: const Text('Gửi lại lỗi'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_smsHistory.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Lịch sử gửi SLL gần đây (${_smsHistory.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 6),
          for (final s in _smsHistory.take(15))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: Icon(Icons.sms_outlined, size: 18, color: accent),
                title: Text((s['noi_dung'] ?? s['content'] ?? 'Tin nhắn SLL').toString(), maxLines: 2),
                subtitle: Text((s['ngay_gui'] ?? s['trang_thai'] ?? '').toString()),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildBoardingHealthTab(ColorScheme cs, bool isDark, Color accent) {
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
                  'Báo ăn bán trú, Sức khỏe Y tế & Biến động lớp',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loadingExt || _activeLopId.isEmpty
                            ? _loadHomeroom
                            : () => _loadExtended(_activeLopId),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: const Icon(Icons.sync_rounded, size: 17),
                        label: Text(_loadingExt ? 'Đang tải...' : 'Đồng bộ bán trú & y tế'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _banTru.isEmpty ? null : _copyMealReport,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Báo bếp'),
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
            _pill('Bán trú', '${_banTru.length}', Colors.teal, isDark),
            const SizedBox(width: 6),
            _pill('Y tế', '${_sucKhoe.length}', Colors.blue, isDark),
            const SizedBox(width: 6),
            _pill('Biến động', '${_chuyenLop.length + _nghiHoc.length}', Colors.orange, isDark),
            const SizedBox(width: 6),
            _pill('Xét TN', '${_xetTn.length}', Colors.purple, isDark),
          ],
        ),
        const SizedBox(height: 10),
        if (_banTru.isEmpty && _sucKhoe.isEmpty && _chuyenLop.isEmpty && _nghiHoc.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Bấm "Đồng bộ bán trú & y tế" sau khi tải lớp chủ nhiệm để chốt suất ăn, xem sức khỏe HS, biến động chuyển lớp/bảo lưu và xét tốt nghiệp.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
        else ...[
          for (final hs in _banTru.take(20))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.restaurant_menu_rounded, color: Colors.teal),
                title: Text((hs['ho_ten'] ?? hs['ten'] ?? 'HS bán trú').toString()),
                subtitle: Text((hs['che_do'] ?? hs['ghi_chu'] ?? 'Học sinh bán trú').toString()),
              ),
            ),
        ],
      ],
    );
  }

  Widget _pill(String label, String val, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
            Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
