import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';

/// Lịch công tác tuần, Công văn/Bảng tin & Hồ sơ nhân sự (Gói FREE - 100% chỉ-đọc)
class SchoolInfoHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;

  const SchoolInfoHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
  });

  @override
  State<SchoolInfoHubScreen> createState() => _SchoolInfoHubScreenState();
}

class _SchoolInfoHubScreenState extends State<SchoolInfoHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = false;
  String? _error;

  List<Map<String, dynamic>> _lichTuan = [];
  List<Map<String, dynamic>> _vanBan = [];
  List<Map<String, dynamic>> _bangTin = [];
  Map<String, dynamic> _hoSoGv = {};

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void didUpdateWidget(covariant SchoolInfoHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      if (_lichTuan.isEmpty && _vanBan.isEmpty && !_loading) {
        _loadFeed();
      }
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _loadFeed() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await VnEduV2ApiService.fetchSchoolInfoFeed(widget.getWebController());
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _loading = false;
        _error = (res['error'] ?? 'Không tải được dữ liệu thông tin nhà trường.').toString();
      });
      return;
    }
    setState(() {
      _loading = false;
      _lichTuan = _asMaps(res['lichTuan']);
      _vanBan = _asMaps(res['vanBan']);
      _bangTin = _asMaps(res['bangTin']);
      _hoSoGv = (res['hoSoGv'] is Map)
          ? Map<String, dynamic>.from(res['hoSoGv'] as Map)
          : {};
    });
  }

  Future<void> _copyWeeklySchedule() async {
    if (_lichTuan.isEmpty) return;
    final lines = <String>['LỊCH CÔNG TÁC TUẦN NHÀ TRƯỜNG:'];
    for (final it in _lichTuan.take(25)) {
      final ngay = (it['ngay'] ?? it['thu'] ?? it['tu_ngay'] ?? '').toString();
      final nd = (it['noi_dung'] ?? it['tieu_de'] ?? it['ten'] ?? '').toString();
      lines.add('- ${ngay.isNotEmpty ? '[$ngay] ' : ''}$nd');
    }
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã copy Lịch công tác tuần để dán vào Zalo!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = Color(0xFF10B981);

    return Column(
      children: [
        Container(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          child: TabBar(
            controller: _tabCtrl,
            labelColor: accent,
            indicatorColor: accent,
            labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.calendar_month_rounded, size: 18), text: 'Lịch tuần'),
              Tab(icon: Icon(Icons.article_rounded, size: 18), text: 'Công văn'),
              Tab(icon: Icon(Icons.badge_outlined, size: 18), text: 'Hồ sơ GV'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildLichTuanTab(cs, accent),
              _buildVanBanTab(cs, accent),
              _buildHoSoTab(cs, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderCard(ColorScheme cs, Color accent, String title) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _loading ? null : _loadFeed,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: _loading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                    label: Text(_loading ? 'Đang tải...' : 'Tải từ vnEdu'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _lichTuan.isNotEmpty ? _copyWeeklySchedule : widget.onOpenVnEduWeb,
                  child: Text(_lichTuan.isNotEmpty ? 'Copy Zalo' : 'Mở vnEdu'),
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
    );
  }

  Widget _buildLichTuanTab(ColorScheme cs, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildHeaderCard(cs, accent, 'Lịch công tác tuần nhà trường (Chỉ đọc)'),
        const SizedBox(height: 10),
        if (_lichTuan.isEmpty && !_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Chưa có lịch công tác tuần (bấm "Tải từ vnEdu" sau khi đăng nhập).',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
        else
          ..._lichTuan.map((it) {
            final title = (it['tieu_de'] ?? it['noi_dung'] ?? it['ten'] ?? 'Lịch công tác').toString();
            final sub = [
              if (it['ngay'] != null) '${it['ngay']}',
              if (it['gio'] != null) '${it['gio']}',
              if (it['dia_diem'] != null) '${it['dia_diem']}',
              if (it['thanh_phan'] != null) '${it['thanh_phan']}',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.event_note_rounded, color: accent),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: sub.isEmpty ? null : Text(sub, maxLines: 3),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildVanBanTab(ColorScheme cs, Color accent) {
    final all = [..._vanBan, ..._bangTin];
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildHeaderCard(cs, accent, 'Công văn – Văn bản & Bảng tin trường'),
        const SizedBox(height: 10),
        if (all.isEmpty && !_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Chưa có công văn hoặc thông báo bảng tin nào.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
        else
          ...all.map((it) {
            final title = (it['tieu_de'] ?? it['trich_yeu'] ?? it['ten'] ?? 'Văn bản / Thông báo').toString();
            final sub = [
              if (it['so_hieu'] != null) 'Số: ${it['so_hieu']}',
              if (it['ngay_ban_hanh'] != null) '${it['ngay_ban_hanh']}',
              if (it['created_at'] != null) '${it['created_at']}',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.description_outlined, color: accent),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: sub.isEmpty ? null : Text(sub),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildHoSoTab(ColorScheme cs, Color accent) {
    final entries = _hoSoGv.entries
        .where((e) => e.value != null && e.value.toString().trim().isNotEmpty && e.value is! Map && e.value is! List)
        .take(30)
        .toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildHeaderCard(cs, accent, 'Hồ sơ nhân sự cá nhân trên vnEdu'),
        const SizedBox(height: 10),
        if (entries.isEmpty && !_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Bấm "Tải từ vnEdu" để xem nhanh thông tin hồ sơ viên chức / giáo viên.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 13),
            ),
          )
        else
          Card(
            child: Column(
              children: entries
                  .map(
                    (e) => ListTile(
                      dense: true,
                      title: Text(e.key, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      subtitle: Text(
                        e.value.toString(),
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
      ],
    );
  }
}
