import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/app_shared_data_store.dart';
import '../services/vnedu_v2_api_service.dart';

/// Trung tâm Kho Dữ Liệu Chung & Thông tin Nhà trường (Gói FREE):
/// - Tab 1: Kho dữ liệu chung toàn app (Đồng bộ 1 chạm, chọn Cấp học / Học kỳ / Tuần dùng chung,
///          chỉnh thông tin hành chính cho Báo cáo & xem trạng thái dữ liệu RAM)
/// - Tab 2: Cổng mở nhanh 1 chạm các phân hệ ExtJS trên vnEdu (Lịch tuần, Công văn, Bảng tin, Hồ sơ)
/// - Tab 3: Hồ sơ nhân sự cá nhân chi tiết (đồng bộ từ Kho chung / `vnedu.giaovien.api.getHoSoGV`)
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
  final AppSharedDataStore _store = AppSharedDataStore.instance;

  bool _loadingProfile = false;
  bool _hasLoadedProfile = false;
  String? _error;

  final TextEditingController _schoolCtrl = TextEditingController();
  final TextEditingController _governingCtrl = TextEditingController();
  final TextEditingController _placeCtrl = TextEditingController();
  final TextEditingController _teacherCtrl = TextEditingController();
  final TextEditingController _deptCtrl = TextEditingController();
  final TextEditingController _principalCtrl = TextEditingController();
  final TextEditingController _deptHeadCtrl = TextEditingController();
  bool _adminFormInitialized = false;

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
    _tabCtrl = TabController(length: 3, vsync: this);
    _store.addListener(_onStoreChanged);
    _syncControllersFromStore();
  }

  void _onStoreChanged() {
    if (!mounted) return;
    if (!_adminFormInitialized) {
      _syncControllersFromStore();
    }
    setState(() {});
  }

  void _syncControllersFromStore() {
    _schoolCtrl.text = _store.customSchoolName;
    _governingCtrl.text = _store.governingBody;
    _placeCtrl.text = _store.placeName;
    _teacherCtrl.text = _store.customTeacherName;
    _deptCtrl.text = _store.customDepartment;
    _principalCtrl.text = _store.principalName;
    _deptHeadCtrl.text = _store.departmentHeadName;
    _adminFormInitialized = true;
  }

  @override
  void didUpdateWidget(covariant SchoolInfoHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      if (_store.hoSoGv.isEmpty && !_store.isSyncing && !_loadingProfile) {
        _syncSharedStore(force: false);
      }
    }
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _tabCtrl.dispose();
    _schoolCtrl.dispose();
    _governingCtrl.dispose();
    _placeCtrl.dispose();
    _teacherCtrl.dispose();
    _deptCtrl.dispose();
    _principalCtrl.dispose();
    _deptHeadCtrl.dispose();
    super.dispose();
  }

  Future<void> _syncSharedStore({bool force = true}) async {
    final ok = await _store.syncAllFromVnEdu(widget.getWebController(), force: force);
    if (ok && force) {
      await _store.runDailyMorningHeavySync(widget.getWebController(), force: true);
    }
    if (!mounted) return;
    setState(() {
      _hasLoadedProfile = true;
      _error = ok ? null : _store.lastSyncError;
    });
    if (force) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Đã đồng bộ Kho dữ liệu chung cho toàn bộ ứng dụng.'
                : (_store.lastSyncError ?? 'Chưa đồng bộ được — hãy mở tab vnEdu và đăng nhập trước.'),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }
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
    _store.ingestTeacherProfile(res);
    setState(() {
      _loadingProfile = false;
      _hasLoadedProfile = true;
    });
  }

  Future<void> _saveAdminForm() async {
    await _store.saveAdminOverrides(
      schoolName: _schoolCtrl.text,
      teacherName: _teacherCtrl.text,
      department: _deptCtrl.text,
      principal: _principalCtrl.text,
      deptHead: _deptHeadCtrl.text,
      place: _placeCtrl.text,
      governing: _governingCtrl.text,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã lưu thông tin hành chính dùng chung cho Báo cáo & Tiện ích.'),
        duration: Duration(seconds: 2),
      ),
    );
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
    for (final e in _store.hoSoGv.entries) {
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

  String _formatSyncTime(DateTime? dt) {
    if (dt == null) return 'Chưa đồng bộ phiên này';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return 'Đồng bộ lúc $hh:$mm:$ss (RAM)';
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
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.hub_rounded, size: 18), text: 'Kho chung'),
              Tab(icon: Icon(Icons.apps_rounded, size: 18), text: 'Cổng nhanh'),
              Tab(icon: Icon(Icons.badge_outlined, size: 18), text: 'Hồ sơ GV'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildSharedDataHubTab(cs, accent),
              _buildQuickPortalTab(cs, accent),
              _buildHoSoTab(cs, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSharedDataHubTab(ColorScheme cs, Color accent) {
    final syncBusy = _store.isSyncing;
    final rolesText = _store.shortRoles.isNotEmpty ? _store.shortRoles.join(' • ') : 'Chưa nhận diện';

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 1. Header đồng bộ 1 chạm
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: accent.withOpacity(0.14),
                      child: Icon(Icons.hub_rounded, color: accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Kho Dữ Liệu Chung Toàn App',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatSyncTime(_store.lastSyncAt),
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '• Tầng 1 (Mở app là tự nạp ngay cả 4G/5G): Vai trò, Hồ sơ GV, LBG/TKB, SĐB chưa ký, Ký số SĐB, Giáo án, Sơ kết GVCN.\n'
                  '• Tầng 2 (Tự nạp 1 lần/ngày vào sáng sớm): Danh sách HS, GVBM, GVCN, BGH, SĐB cá nhân.\n'
                  '• Tầng 3 (Chỉ Wi-Fi 1 lần/ngày): SĐB toàn trường & Ảnh khuôn mặt HS/GV.',
                  style: TextStyle(fontSize: 12.0, height: 1.38, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Chip(
                      avatar: Icon(
                        _store.lastLightSyncAt != null ? Icons.check_circle_rounded : Icons.schedule_rounded,
                        size: 15,
                        color: _store.lastLightSyncAt != null ? Colors.teal : cs.onSurfaceVariant,
                      ),
                      label: Text(
                        _store.lastLightSyncAt != null ? 'Tầng 1: Đã tự nạp' : 'Tầng 1: Chờ mở vnEdu',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    Chip(
                      avatar: Icon(
                        _store.isMorningSyncing
                            ? Icons.autorenew_rounded
                            : (_store.hasMorningSyncedToday ? Icons.wb_sunny_rounded : Icons.schedule_rounded),
                        size: 15,
                        color: _store.hasMorningSyncedToday ? Colors.amber.shade700 : cs.onSurfaceVariant,
                      ),
                      label: Text(
                        _store.isMorningSyncing
                            ? 'Tầng 2: Đang nạp...'
                            : (_store.hasMorningSyncedToday
                                ? 'Sáng sớm: ${_store.lastMorningSyncDate}'
                                : 'Sáng sớm: Chờ nạp'),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: syncBusy ? null : () => _syncSharedStore(force: true),
                        icon: syncBusy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(syncBusy ? 'Đang đồng bộ...' : 'Đồng bộ từ vnEdu'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: widget.onOpenVnEduWeb,
                      icon: const Icon(Icons.language_rounded, size: 17),
                      label: const Text('Mở vnEdu'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_store.lastSyncError != null) ...[
          const SizedBox(height: 10),
          Card(
            color: cs.errorContainer.withOpacity(0.4),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _store.lastSyncError!,
                style: TextStyle(fontSize: 12.5, color: cs.onErrorContainer),
              ),
            ),
          ),
        ],

        const SizedBox(height: 12),

        // 2. Ngữ cảnh dùng chung toàn app (HK, Cấp học, Tuần)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 18, color: accent),
                    const SizedBox(width: 8),
                    const Text(
                      'Ngữ cảnh dùng chung (BGH • GVBM • GVCN • Báo cáo)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Học kỳ mặc định',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _store.hocKy,
                            isExpanded: true,
                            isDense: true,
                            items: const [
                              DropdownMenuItem(value: 1, child: Text('Học kỳ I')),
                              DropdownMenuItem(value: 2, child: Text('Học kỳ II')),
                            ],
                            onChanged: (v) {
                              if (v != null) _store.setHocKy(v);
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Cấp học',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _store.capHoc,
                            isExpanded: true,
                            isDense: true,
                            items: const [
                              DropdownMenuItem(value: 1, child: Text('Tiểu học')),
                              DropdownMenuItem(value: 2, child: Text('THCS')),
                              DropdownMenuItem(value: 3, child: Text('THPT')),
                            ],
                            onChanged: (v) {
                              if (v != null) _store.setCapHoc(v);
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Từ tuần',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _store.tuTuan.clamp(1, 37),
                            isExpanded: true,
                            isDense: true,
                            items: List.generate(
                              37,
                              (i) => DropdownMenuItem(value: i + 1, child: Text('Tuần ${i + 1}')),
                            ),
                            onChanged: (v) {
                              if (v != null) {
                                final toW = _store.denTuan < v ? v : _store.denTuan;
                                _store.setWeekRange(v, toW);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Đến tuần',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: _store.denTuan.clamp(_store.tuTuan, 37),
                            isExpanded: true,
                            isDense: true,
                            items: List.generate(
                              37 - _store.tuTuan + 1,
                              (i) {
                                final w = _store.tuTuan + i;
                                return DropdownMenuItem(value: w, child: Text('Tuần $w'));
                              },
                            ),
                            onChanged: (v) {
                              if (v != null) _store.setWeekRange(_store.tuTuan, v);
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _infoRow('Đơn vị / Trường', _store.effectiveSchoolName.isEmpty ? 'Chưa đồng bộ' : _store.effectiveSchoolName, cs),
                _infoRow('Năm học', _store.effectiveSchoolYear, cs),
                _infoRow('Giáo viên', _store.effectiveTeacherName.isEmpty ? 'Chưa đồng bộ' : _store.effectiveTeacherName, cs),
                _infoRow('Tổ chuyên môn', _store.effectiveDepartment.isEmpty ? 'Chưa rõ' : _store.effectiveDepartment, cs),
                _infoRow('Vai trò vnEdu', rolesText, cs),
                if (_store.activeHomeroomLopName.isNotEmpty)
                  _infoRow('Lớp chủ nhiệm', _store.activeHomeroomLopName, cs),
                if (_store.lbgMaxApprovedWeek > 0 || _store.lbgMaxTcmWeek > 0)
                  _infoRow(
                    'Duyệt LBG',
                    'BGH: Tuần ${_store.lbgMaxApprovedWeek} • Tổ CM: Tuần ${_store.lbgMaxTcmWeek}',
                    cs,
                  ),
                if (_store.soKetMissingCount > 0)
                  _infoRow('Sơ kết GVCN', 'Còn thiếu ${_store.soKetMissingCount} tuần chưa chốt', cs),
                if (_store.diemTruongList.isNotEmpty)
                  _infoRow('Điểm trường', '${_store.diemTruongList.length} điểm trường đã nhận diện', cs),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // 3. Thống kê nhanh toàn bộ tiện ích đang chia sẻ sống trong Kho chung
        Row(
          children: [
            _statPill('Tiết LBG', '${_store.lessonsCount}', Colors.cyan.shade700),
            const SizedBox(width: 8),
            _statPill('SĐB chưa ký', '${_store.unsignedSdbCount}', _store.unsignedSdbCount > 0 ? Colors.red.shade600 : Colors.green.shade700),
            const SizedBox(width: 8),
            _statPill('Ký số SĐB', '${_store.kySoTotalPending}', _store.kySoTotalPending > 0 ? Colors.amber.shade800 : Colors.green.shade700),
            const SizedBox(width: 8),
            _statPill('Giáo án', '${_store.giaoAnTotalPending}', _store.giaoAnTotalPending > 0 ? Colors.purple.shade700 : Colors.green.shade700),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _statPill('Lớp CN', '${_store.lopCnList.length}', Colors.teal),
            const SizedBox(width: 8),
            _statPill('Lớp dạy', '${_store.lopMonDay.length}', Colors.indigo),
            const SizedBox(width: 8),
            _statPill('GV Tổ CM', '${_store.dsGvTbm.length}', Colors.deepOrange),
            const SizedBox(width: 8),
            _statPill('Học sinh', '${_store.cachedStudentTotal}', Colors.blue),
          ],
        ),

        const SizedBox(height: 12),

        // 4. Thông tin hành chính bổ sung cho Báo cáo & Biểu mẫu
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.edit_document, size: 18, color: accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Thông tin hành chính bổ sung (tự điền vào Báo cáo)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Để trống nếu muốn dùng tự động từ vnEdu. Điền vào đây nếu muốn cố định tên chuẩn trên mọi báo cáo & biểu mẫu.',
                  style: TextStyle(fontSize: 11.8, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _schoolCtrl,
                  decoration: InputDecoration(
                    labelText: 'Tên trường chuẩn',
                    hintText: _store.detectedSchoolName.isNotEmpty
                        ? _store.detectedSchoolName
                        : 'VD: Trường PTDTBT THCS Mường Bám',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _governingCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Cơ quan chủ quản (Quốc hiệu / Tiêu ngữ)',
                    hintText: 'VD: UBND XÃ MƯỜNG BÁM hoặc SỞ GD&ĐT SƠN LA',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _placeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Địa danh',
                          hintText: 'VD: Mường Bám',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _deptCtrl,
                        decoration: InputDecoration(
                          labelText: 'Tổ chuyên môn',
                          hintText: _store.detectedDepartment.isNotEmpty
                              ? _store.detectedDepartment
                              : 'VD: Tổ KHTN',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _teacherCtrl,
                  decoration: InputDecoration(
                    labelText: 'Họ tên giáo viên',
                    hintText: _store.detectedTeacherName.isNotEmpty
                        ? _store.detectedTeacherName
                        : 'VD: Dương Ngọc Tú',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _principalCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Hiệu trưởng / Thủ trưởng',
                          hintText: 'Họ tên Hiệu trưởng',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _deptHeadCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Tổ trưởng CM',
                          hintText: 'Họ tên Tổ trưởng',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saveAdminForm,
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: const Text('Lưu thông tin dùng chung'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statPill(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.28)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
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
        const SizedBox(height: 12),
        for (final m in _quickModules)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              leading: CircleAvatar(
                backgroundColor: accent.withOpacity(0.12),
                child: Icon(m['icon'] as IconData, color: accent, size: 22),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      m['title'] as String,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: (m['tag'] == 'BGH' ? Colors.deepOrange : Colors.teal).withOpacity(0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      m['tag'] as String,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: m['tag'] == 'BGH' ? Colors.deepOrange : Colors.teal,
                      ),
                    ),
                  ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  m['subtitle'] as String,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, size: 22),
              onTap: () => widget.onOpenVnEduModule(
                m['openClass'] as String,
                m['title'] as String,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildHoSoTab(ColorScheme cs, Color accent) {
    final entries = _profileEntries();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _loadingProfile ? null : () => _loadProfile(force: true),
                icon: _loadingProfile
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.sync_rounded, size: 18),
                label: Text(_loadingProfile ? 'Đang tải hồ sơ...' : 'Tải Hồ sơ GV từ vnEdu'),
              ),
            ),
            if (entries.isNotEmpty) ...[
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Sao chép hồ sơ',
                onPressed: _copyProfileSummary,
                icon: const Icon(Icons.copy_rounded, size: 19),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (_error != null)
          Card(
            color: cs.errorContainer.withOpacity(0.4),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _error!,
                    style: TextStyle(color: cs.onErrorContainer, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: widget.onOpenVnEduWeb,
                    icon: const Icon(Icons.language_rounded, size: 17),
                    label: const Text('Mở tab vnEdu để đăng nhập'),
                  ),
                ],
              ),
            ),
          ),
        if (!_loadingProfile && entries.isEmpty && _error == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(Icons.badge_outlined, size: 42, color: cs.outline),
                  const SizedBox(height: 8),
                  Text(
                    _hasLoadedProfile
                        ? 'vnEdu chưa trả về trường hồ sơ cá nhân cho tài khoản này. Bạn có thể mở giao diện Hồ sơ nhân sự ở tab Cổng nhanh.'
                        : 'Bấm "Tải Hồ sơ GV từ vnEdu" hoặc "Đồng bộ từ vnEdu" ở tab Kho chung.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        if (entries.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (int i = 0; i < entries.length; i++) ...[
                  ListTile(
                    dense: true,
                    title: Text(
                      entries[i].key,
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                    subtitle: Text(
                      entries[i].value,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (i < entries.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
