import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/vnedu_v2_api_service.dart';

/// Trung tâm Thông tin nhà trường 2.1 (Gói FREE):
/// - Tab 1: Cổng mở nhanh 1 chạm các phân hệ ExtJS đã xác thực trên vnEdu (Lịch tuần, Công văn, Bảng tin, Hồ sơ)
/// - Tab 2: Hồ sơ nhân sự cá nhân (API chỉ-đọc `vnedu.giaovien.api.getHoSoGV` đã xác thực 100%)
class SchoolInfoHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;

  const SchoolInfoHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
    required this.onOpenVnEduModule,
  });

  @override
  State<SchoolInfoHubScreen> createState() => _SchoolInfoHubScreenState();
}

class _SchoolInfoHubScreenState extends State<SchoolInfoHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loadingProfile = false;
  bool _hasLoadedProfile = false;
  String? _error;
  Map<String, dynamic> _hoSoGv = {};

  static const List<Map<String, dynamic>> _quickModules = [
    {
      'title': 'Lịch công tác tuần (Giáo viên)',
      'subtitle': 'Xem lịch công tác tuần nhà trường trực tiếp trên cửa sổ vnEdu',
      'icon': Icons.calendar_month_rounded,
      'openClass': VnEduV2ApiService.kModLichCongTac,
      'tag': 'FREE',
    },
    {
      'title': 'Tra cứu Công văn – Văn bản',
      'subtitle': 'Tìm kiếm công văn đến/đi, thông báo và tài liệu hành chính',
      'icon': Icons.article_rounded,
      'openClass': VnEduV2ApiService.kModVanBanSearch,
      'tag': 'FREE',
    },
    {
      'title': 'Bảng tin & Thông báo trường',
      'subtitle': 'Xem danh sách thông báo nội bộ mới nhất từ Ban Giám hiệu',
      'icon': Icons.campaign_rounded,
      'openClass': VnEduV2ApiService.kModBangTin,
      'tag': 'FREE',
    },
    {
      'title': 'Hồ sơ nhân sự đầy đủ',
      'subtitle': 'Mở giao diện hồ sơ viên chức, quá trình công tác trên vnEdu',
      'icon': Icons.badge_rounded,
      'openClass': VnEduV2ApiService.kModHoSoNhanSu,
      'tag': 'FREE',
    },
    {
      'title': 'Lịch công tác tuần (Quản trị BGH)',
      'subtitle': 'Cập nhật và duyệt lịch công tác tuần (dành cho tài khoản có quyền)',
      'icon': Icons.edit_calendar_rounded,
      'openClass': VnEduV2ApiService.kModLichCongTacBgh,
      'tag': 'BGH',
    },
    {
      'title': 'Phát hành Văn bản / Công văn',
      'subtitle': 'Đăng tải, chuyển tiếp văn bản tới tổ chuyên môn & giáo viên',
      'icon': Icons.publish_rounded,
      'openClass': VnEduV2ApiService.kModVanBanPublish,
      'tag': 'BGH',
    },
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void didUpdateWidget(covariant SchoolInfoHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      if (_hoSoGv.isEmpty && !_loadingProfile) {
        _loadProfile();
      }
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProfile({bool force = false}) async {
    setState(() {
      _loadingProfile = true;
      _error = null;
    });
    final res = await VnEduV2ApiService.fetchTeacherProfile(widget.getWebController(), force: force);
    if (!mounted) return;
    if (res['ok'] != true) {
      setState(() {
        _loadingProfile = false;
        _error = (res['error'] ?? 'Không tải được hồ sơ giáo viên từ vnEdu.').toString();
      });
      return;
    }
    setState(() {
      _loadingProfile = false;
      _hasLoadedProfile = true;
      _hoSoGv = (res['hoSoGv'] is Map)
          ? Map<String, dynamic>.from(res['hoSoGv'] as Map)
          : {};
    });
  }

  Future<void> _copyProfileSummary() async {
    final entries = _profileEntries();
    if (entries.isEmpty) return;
    final lines = entries.map((e) => '- ${e.key}: ${e.value}').join('\n');
    await Clipboard.setData(ClipboardData(text: 'HỒ SƠ GIÁO VIÊN (vnEdu):\n$lines'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép thông tin hồ sơ vào bộ nhớ tạm.')),
    );
  }

  static const Map<String, String> _profileFieldLabels = {
    'ho_ten': 'Họ và tên',
    'full_name': 'Họ và tên',
    'ten_gv': 'Họ và tên',
    'ngay_sinh': 'Ngày sinh',
    'gioi_tinh': 'Giới tính',
    'dan_toc': 'Dân tộc',
    'ton_giao': 'Tôn giáo',
    'dien_thoai': 'Số điện thoại',
    'sdt': 'Số điện thoại',
    'so_dien_thoai': 'Số điện thoại',
    'email': 'Email',
    'chuc_vu': 'Chức vụ',
    'to_bo_mon': 'Tổ chuyên môn',
    'ten_to': 'Tổ chuyên môn',
    'trinh_do': 'Trình độ chuyên môn',
    'chuyen_nganh': 'Chuyên ngành',
    'dia_chi': 'Địa chỉ',
    'que_quan': 'Quê quán',
    'so_cmnd': 'CCCD / CMND',
    'cccd': 'CCCD / CMND',
    'ma_gv': 'Mã giáo viên',
    'ma_can_bo': 'Mã cán bộ',
    'ten_truong': 'Đơn vị công tác',
    'ngay_vao_nganh': 'Ngày vào ngành',
    'ngay_vao_dang': 'Ngày vào Đảng',
    'ngach_luong': 'Ngạch / Hạng',
    'bac_luong': 'Bậc lương',
    'he_so_luong': 'Hệ số lương',
  };

  static const Set<String> _hiddenProfileKeys = {
    'success', 'ok', 'status', 'code', 'msg', 'message', 'token', 'password', 'salt', 'avatar_url',
  };

  List<MapEntry<String, String>> _profileEntries() {
    final out = <MapEntry<String, String>>[];
    for (final e in _hoSoGv.entries) {
      final k = e.key.toLowerCase();
      if (_hiddenProfileKeys.contains(k)) continue;
      if (e.value == null || e.value is Map || e.value is List) continue;
      final cleanVal = VnEduV2ApiService.cleanApiText(e.value, maxLen: 160);
      if (cleanVal.isEmpty || cleanVal == 'null') continue;
      final label = _profileFieldLabels[k] ?? e.key;
      out.add(MapEntry(label, cleanVal));
      if (out.length >= 35) break;
    }
    return out;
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
              Tab(icon: Icon(Icons.apps_rounded, size: 18), text: 'Cổng nhanh vnEdu'),
              Tab(icon: Icon(Icons.badge_outlined, size: 18), text: 'Hồ sơ GV'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildQuickPortalTab(cs, accent),
              _buildHoSoTab(cs, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQuickPortalTab(ColorScheme cs, Color accent) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: accent.withOpacity(0.14),
                  child: Icon(Icons.campaign_rounded, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Mở nhanh phân hệ nhà trường',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Chạm 1 lần để bật thẳng cửa sổ tương ứng trên vnEdu Desktop (cần đăng nhập vnEdu trước).',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        ..._quickModules.map((m) {
          final title = m['title'] as String;
          final subtitle = m['subtitle'] as String;
          final icon = m['icon'] as IconData;
          final openClass = m['openClass'] as String;
          final tag = m['tag'] as String;
          return Card(
            margin: const EdgeInsets.only(bottom: 9),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: accent.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      tag,
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: accent),
                    ),
                  ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(subtitle, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
              trailing: Icon(Icons.open_in_new_rounded, size: 19, color: accent),
              onTap: () => widget.onOpenVnEduModule(openClass, title),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildHoSoTab(ColorScheme cs, Color accent) {
    final entries = _profileEntries();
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
                  'Hồ sơ nhân sự cá nhân',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loadingProfile ? null : () => _loadProfile(force: true),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        icon: _loadingProfile
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loadingProfile ? 'Đang tải...' : 'Tải hồ sơ từ vnEdu'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: entries.isNotEmpty ? _copyProfileSummary : widget.onOpenVnEduWeb,
                      child: Text(entries.isNotEmpty ? 'Sao chép' : 'Mở vnEdu'),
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
        if (entries.isEmpty && !_loadingProfile)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _hasLoadedProfile ? 'Không tìm thấy trường hồ sơ công khai nào từ tài khoản hiện tại.' : 'Bấm "Tải hồ sơ từ vnEdu" sau khi đăng nhập để xem nhanh thông tin hồ sơ viên chức / giáo viên.',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          )
        else
          Card(
            child: Column(
              children: entries
                  .map(
                    (e) => ListTile(
                      dense: true,
                      title: Text(e.key, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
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
