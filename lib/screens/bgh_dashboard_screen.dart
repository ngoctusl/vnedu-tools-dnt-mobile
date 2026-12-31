import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';

/// Trung tâm Điều hành BGH & Quản trị 2.0 (Gói BGH):
/// - Tab 1: Giám sát tiến độ nhập điểm & duyệt giáo án toàn trường
/// - Tab 2: Phê duyệt nhanh Sổ chủ nhiệm & Đổi tên học sinh
/// - Tab 3: Công tắc Khóa/Mở sổ nhanh, Nhật ký hệ thống & Khôi phục HS lỡ xóa
class BghDashboardScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;

  const BghDashboardScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
  });

  @override
  State<BghDashboardScreen> createState() => _BghDashboardScreenState();
}

class _BghDashboardScreenState extends State<BghDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _hocKy = 1;
  bool _loading = false;
  bool _busyAction = false;
  String? _error;

  List<Map<String, dynamic>> _tkNhapDiem = [];
  List<Map<String, dynamic>> _gsDiemGv = [];
  List<Map<String, dynamic>> _pheDuyetScn = [];
  List<Map<String, dynamic>> _doiTenHs = [];
  List<Map<String, dynamic>> _activityLogs = [];

  final TextEditingController _logSearchCtrl = TextEditingController();
  final TextEditingController _restoreHsIdCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void didUpdateWidget(covariant BghDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      if (_tkNhapDiem.isEmpty && !_loading) {
        _loadDashboard();
      }
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _logSearchCtrl.dispose();
    _restoreHsIdCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await VnEduV2ApiService.fetchBghSchoolDashboard(
      widget.getWebController(),
      hocKy: _hocKy,
    );
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _loading = false;
        _error = (res['error'] ?? 'Không tải được dữ liệu giám sát toàn trường.').toString();
      });
      return;
    }
    setState(() {
      _loading = false;
      _tkNhapDiem = _asMaps(res['tkNhapDiem']);
      _gsDiemGv = _asMaps(res['gsDiemGv']);
      _pheDuyetScn = _asMaps(res['pheDuyetScn']);
      _doiTenHs = _asMaps(res['doiTenHs']);
    });
  }

  Future<void> _copyMissingSummary() async {
    final lines = <String>[
      'BÁO CÁO GIÁM SÁT NHẬP ĐIỂM HK$_hocKy (${_gsDiemGv.length} mục):',
    ];
    for (final row in _gsDiemGv.take(30)) {
      final gv = (row['ho_ten'] ?? row['ten_gv'] ?? row['ten_lop'] ?? 'GV').toString();
      final detail = (row['ten_mon'] ?? row['ty_le'] ?? row['ghi_chu'] ?? '').toString();
      lines.add('- $gv${detail.isNotEmpty ? ': $detail' : ''}');
    }
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã copy danh sách nhắc nhập điểm để dán vào Zalo!')),
    );
  }

  Future<void> _approveItem(String type, String id, String label) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận phê duyệt BGH'),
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

  Future<void> _confirmToggleLock(String target, String label, bool lock) async {
    final actionText = lock ? 'KHÓA' : 'MỞ KHÓA';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xác nhận $actionText $label'),
        content: Text(
          'Bạn chắc chắn muốn $actionText $label (HK $_hocKy) cho toàn trường trên vnEdu?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: lock ? Colors.red : Colors.green,
            ),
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

  Future<void> _restoreStudent() async {
    final id = _restoreHsIdCtrl.text.trim();
    if (id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập mã/ID học sinh cần khôi phục.')),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Khôi phục học sinh đã xóa'),
        content: Text('Gửi lệnh khôi phục học sinh ID "$id" trên vnEdu?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Khôi phục')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busyAction = true);
    final res = await VnEduV2ApiService.restoreDeletedStudent(
      widget.getWebController(),
      hocSinhId: id,
    );
    if (!mounted) return;
    setState(() => _busyAction = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi lệnh khôi phục học sinh ID $id.'
              : 'Khôi phục chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = Color(0xFFD97706);

    return Column(
      children: [
        Container(
          color: isDark ? const Color(0xFF1F1A10) : Colors.white,
          child: TabBar(
            controller: _tabCtrl,
            labelColor: accent,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.dashboard_rounded, size: 18), text: 'Giám sát'),
              Tab(icon: Icon(Icons.verified_rounded, size: 18), text: 'Phê duyệt'),
              Tab(icon: Icon(Icons.admin_panel_settings_rounded, size: 18), text: 'Khóa sổ & Log'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildMonitorTab(cs, isDark, accent),
              _buildApprovalTab(cs, isDark, accent),
              _buildAdminControlTab(cs, isDark, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMonitorTab(ColorScheme cs, bool isDark, Color accent) {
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
                    Icon(Icons.workspace_premium_rounded, color: accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Giám sát toàn trường (Chỉ đọc)',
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
                          _loadDashboard();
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
                        onPressed: _loading ? null : _loadDashboard,
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loading ? 'Đang tổng hợp...' : 'Tải báo cáo trường'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _gsDiemGv.isEmpty ? widget.onOpenVnEduWeb : _copyMissingSummary,
                      icon: Icon(
                        _gsDiemGv.isEmpty ? Icons.public_rounded : Icons.copy_rounded,
                        size: 16,
                      ),
                      label: Text(_gsDiemGv.isEmpty ? 'vnEdu' : 'Copy Zalo'),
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
        Row(
          children: [
            _pill('Thống kê lớp', '${_tkNhapDiem.length}', accent, isDark),
            const SizedBox(width: 8),
            _pill('GS điểm GV', '${_gsDiemGv.length}', Colors.blue, isDark),
            const SizedBox(width: 8),
            _pill('Chờ duyệt', '${_pheDuyetScn.length + _doiTenHs.length}', Colors.deepOrange, isDark),
          ],
        ),
        const SizedBox(height: 12),
        if (_tkNhapDiem.isEmpty && _gsDiemGv.isEmpty && !_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Bấm "Tải báo cáo trường" khi đăng nhập bằng tài khoản BGH / Admin trường để xem tiến độ nhập điểm toàn trường.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
        else
          ..._gsDiemGv.map((row) {
            final name = (row['ho_ten'] ?? row['ten_gv'] ?? row['ten_lop'] ?? 'Giáo viên').toString();
            final sub = (row['ten_mon'] ?? row['ty_le'] ?? row['trang_thai'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 7),
              child: ListTile(
                leading: Icon(Icons.person_outline_rounded, color: accent),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: sub.isEmpty ? null : Text(sub),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildApprovalTab(ColorScheme cs, bool isDark, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_pheDuyetScn.isEmpty && _doiTenHs.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Không có Sổ chủ nhiệm hoặc yêu cầu đổi tên HS nào đang chờ duyệt (bấm "Tải báo cáo trường" ở Tab 1 để làm mới).',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ),
        for (final scn in _pheDuyetScn)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(Icons.menu_book_rounded, color: accent),
              title: Text((scn['ten_lop'] ?? scn['gvcn'] ?? 'Sổ chủ nhiệm').toString()),
              subtitle: const Text('Chờ BGH phê duyệt Sổ chủ nhiệm'),
              trailing: FilledButton.tonal(
                onPressed: _busyAction
                    ? null
                    : () => _approveItem(
                          'scn',
                          (scn['id'] ?? '').toString(),
                          (scn['ten_lop'] ?? 'Sổ chủ nhiệm').toString(),
                        ),
                child: const Text('Duyệt'),
              ),
            ),
          ),
        for (final dt in _doiTenHs)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.badge_rounded, color: Colors.blue),
              title: Text((dt['ho_ten_moi'] ?? dt['ho_ten'] ?? 'Đổi tên học sinh').toString()),
              subtitle: Text('Tên cũ: ${(dt['ho_ten_cu'] ?? '').toString()}'),
              trailing: FilledButton.tonal(
                onPressed: _busyAction
                    ? null
                    : () => _approveItem(
                          'doi_ten',
                          (dt['id'] ?? '').toString(),
                          (dt['ho_ten_moi'] ?? 'Đổi tên HS').toString(),
                        ),
                child: const Text('Duyệt'),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAdminControlTab(ColorScheme cs, bool isDark, Color accent) {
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
                  'Công tắc Khóa / Mở sổ nhanh (Admin / BGH)',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 10),
                _lockRow('Sổ điểm (HK $_hocKy)', 'so_diem'),
                const SizedBox(height: 8),
                _lockRow('Sổ điểm danh (hôm nay)', 'diem_danh'),
                const SizedBox(height: 8),
                _lockRow('Sổ hạnh kiểm (HK $_hocKy)', 'hanh_kiem'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nhật ký thao tác & Khôi phục HS lỡ xóa',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _logSearchCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Từ khóa tra nhật ký (tên GV/lớp...)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _busyAction ? null : _loadLogs,
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      child: const Text('Tra log'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _restoreHsIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ID học sinh cần khôi phục',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _busyAction ? null : _restoreStudent,
                      child: const Text('Khôi phục'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_activityLogs.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final log in _activityLogs.take(20))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.history_rounded, size: 18),
                title: Text(
                  (log['action'] ?? log['noi_dung'] ?? log['mo_ta'] ?? 'Thao tác').toString(),
                  maxLines: 2,
                ),
                subtitle: Text(
                  '${log['username'] ?? log['nguoi_thuc_hien'] ?? ''} • ${log['created_at'] ?? log['ngay'] ?? ''}',
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _lockRow(String title, String target) {
    return Row(
      children: [
        Expanded(
          child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        OutlinedButton(
          onPressed: _busyAction ? null : () => _confirmToggleLock(target, title, false),
          child: const Text('Mở khóa'),
        ),
        const SizedBox(width: 6),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: _busyAction ? null : () => _confirmToggleLock(target, title, true),
          child: const Text('Khóa'),
        ),
      ],
    );
  }

  Widget _pill(String label, String val, Color color, bool isDark) {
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
            Text(val, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
            Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
