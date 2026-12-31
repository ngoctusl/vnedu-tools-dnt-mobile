import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../services/app_shared_data_store.dart';
import '../services/vnedu_v2_api_service.dart';

/// Trung tâm Học bạ số, SLL Thông minh & Nề nếp – Bán trú (Gói GVCN / BGH):
/// - Tab 1: Học bạ số, Kết chuyển & Kiểm tra chứng thư số SmartCA/VNPT
/// - Tab 2: Trợ lý Sổ liên lạc (SLL) thông minh theo mẫu + báo vắng 1 chạm
/// - Tab 3: Ghi nhận Nề nếp / Khen thưởng / Kỷ luật di động, Log thẻ/vân tay & Xuất gói Báo ăn ZIP
class HocBaSllHubScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onOpenVnEduWeb;
  final Future<void> Function(String openClass, String title) onOpenVnEduModule;

  const HocBaSllHubScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onOpenVnEduWeb,
    required this.onOpenVnEduModule,
  });

  @override
  State<HocBaSllHubScreen> createState() => _HocBaSllHubScreenState();
}

class _HocBaSllHubScreenState extends State<HocBaSllHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final AppSharedDataStore _store = AppSharedDataStore.instance;

  bool _loading = false;
  int _seenDomainVer = -1;
  int _currentDomainVer() {
    return _store.domainVersion(SharedDataDomain.gvcn) +
        _store.domainVersion(SharedDataDomain.kySo) +
        _store.domainVersion(SharedDataDomain.gvbm);
  }
  bool _busy = false;
  String? _error;

  // Tab 1: Học bạ số & Chứng thư số
  Map<String, dynamic> _certInfo = const {};
  List<Map<String, dynamic>> _monPhuList = const [];
  dynamic _ketChuyenStatus;
  final TextEditingController _viewFileIdCtrl = TextEditingController();

  // Tab 2: SLL thông minh
  final TextEditingController _sllCtrl = TextEditingController(
    text: 'Thông báo: Em vắng học hôm nay không phép. Kính đề nghị gia đình phối hợp nhắc nhở và thông tin lại cho GVCN.',
  );
  final Set<String> _selectedHsIds = {};
  String _sllScope = 'gvcn';

  static const Map<String, String> _sllTemplates = {
    'Báo vắng không phép':
        'Thông báo: Em vắng học hôm nay không có phép. Kính đề nghị gia đình kiểm tra và phối hợp với GVCN.',
    'Nhắc thiếu điểm':
        'Thông báo: Em còn thiếu cột điểm kiểm tra thường xuyên/giữa kỳ. Đề nghị gia đình đôn đốc em hoàn thành bổ sung đúng hạn.',
    'Khen ngợi tuần':
        'Khen ngợi: Tuần qua em đi học chuyên cần, tích cực phát biểu và chấp hành tốt nội quy lớp học. Rất mong em tiếp tục phát huy!',
    'Mời họp phụ huynh':
        'Kính mời Quý phụ huynh tham dự buổi họp phụ huynh lớp vào cuối tuần này để trao đổi tình hình học tập và rèn luyện của các em.',
  };

  // Tab 3: Nề nếp / KT-KL / Quẹt thẻ
  String _recordKind = 'ne_nep'; // ne_nep | khen_thuong | ky_luat
  String _selectedRecordHsId = '';
  final TextEditingController _recordContentCtrl = TextEditingController();
  final TextEditingController _recordPointCtrl = TextEditingController(text: '2');
  List<Map<String, dynamic>> _cardLogs = const [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _store.addListener(_onStoreChanged);
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant HocBaSllHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && widget.openTrigger > 0) {
      final ver = _currentDomainVer();
      final dirty = _seenDomainVer >= 0 && ver != _seenDomainVer;
      if (((_monPhuList.isEmpty && _certInfo.isEmpty) || dirty) && !_loading) {
        _seenDomainVer = ver;
        _loadHocBaAndCert(force: dirty);
      }
    }
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _tabCtrl.dispose();
    _viewFileIdCtrl.dispose();
    _sllCtrl.dispose();
    _recordContentCtrl.dispose();
    _recordPointCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _asMaps(dynamic raw) {
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  Future<void> _loadHocBaAndCert({bool force = true}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final results = await Future.wait([
      VnEduV2ApiService.fetchHocBaSoStatus(
        widget.getWebController(),
        hocKy: _store.hocKy,
        capHoc: _store.capHoc,
        lopId: _store.activeHomeroomLopId,
        force: force,
      ),
      VnEduV2ApiService.checkKySoCredentials(widget.getWebController(), force: force),
    ]);
    if (!mounted) return;
    final hb = results[0];
    final cert = results[1];
    setState(() {
      _loading = false;
      if (hb['ok'] == true) {
        _monPhuList = _asMaps(hb['monPhu']);
        _ketChuyenStatus = hb['ketChuyen'];
      } else {
        _error = (hb['error'] ?? 'Chưa tải được dữ liệu Học bạ số — hãy mở tab vnEdu trước.').toString();
      }
      if (cert['ok'] == true) {
        _certInfo = cert;
      }
    });
  }

  Future<void> _loadCardLogs() async {
    setState(() => _busy = true);
    final res = await VnEduV2ApiService.fetchAttendanceCardLogs(
      widget.getWebController(),
      lopId: _store.activeHomeroomLopId,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _cardLogs = _asMaps(res['items']);
    });
    if (res['ok'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Chưa tải được log thẻ/vân tay: ${res['error'] ?? ''}')),
      );
    }
  }

  Future<void> _sendSll() async {
    final text = _sllCtrl.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập nội dung tin nhắn SLL.')),
      );
      return;
    }
    final targetDesc = _selectedHsIds.isEmpty
        ? 'cả lớp ${_store.activeHomeroomLopName.isEmpty ? "đang chọn" : _store.activeHomeroomLopName}'
        : '${_selectedHsIds.length} học sinh đã chọn';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận gửi Sổ liên lạc'),
        content: Text('Gửi tin nhắn SLL ($_sllScope) tới $targetDesc?\n\n"$text"'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Gửi ngay')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final res = await VnEduV2ApiService.sendSllQuickSms(
      widget.getWebController(),
      scope: _sllScope,
      studentIds: _selectedHsIds.toList(),
      content: text,
      lopId: _store.activeHomeroomLopId,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã gửi yêu cầu Sổ liên lạc lên vnEdu!'
              : 'Gửi SLL chưa thành công: ${res['error'] ?? res['status']}',
        ),
      ),
    );
  }

  Future<void> _saveDisciplineRecord() async {
    final content = _recordContentCtrl.text.trim();
    if (content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập nội dung ghi nhận.')),
      );
      return;
    }
    setState(() => _busy = true);
    final res = await VnEduV2ApiService.saveQuickDisciplineOrAward(
      widget.getWebController(),
      kind: _recordKind,
      lopId: _store.activeHomeroomLopId,
      hocSinhId: _selectedRecordHsId,
      content: content,
      diem: int.tryParse(_recordPointCtrl.text.trim()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (res['ok'] == true) {
      _recordContentCtrl.clear();
      _store.markDirty(SharedDataDomain.gvcn);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['ok'] == true
              ? 'Đã lưu ghi nhận lên vnEdu thành công!'
              : 'Lưu chưa thành công: ${res['error'] ?? res['status']}',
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
            labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: const [
              Tab(icon: Icon(Icons.verified_user_rounded, size: 18), text: 'Học bạ số'),
              Tab(icon: Icon(Icons.sms_rounded, size: 18), text: 'SLL Thông minh'),
              Tab(icon: Icon(Icons.fact_check_rounded, size: 18), text: 'Nề nếp & Bán trú'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildHocBaTab(cs, accent),
              _buildSllTab(cs, accent),
              _buildNeNepBanTruTab(cs, accent),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHocBaTab(ColorScheme cs, Color accent) {
    final certTxt = VnEduV2ApiService.cleanApiText(_certInfo['credentials'] ?? _certInfo['license'], maxLen: 180);
    final kcTxt = VnEduV2ApiService.cleanApiText(_ketChuyenStatus, maxLen: 180);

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
                    Expanded(
                      child: Text(
                        'Học bạ số & Ký số (${_store.capHocLabel} • ${_store.hocKyLabel})',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loading ? null : () => _loadHocBaAndCert(force: true),
                        icon: _loading
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(_loading ? 'Đang kiểm tra...' : 'Kiểm tra Học bạ & Chữ ký số'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: widget.onOpenVnEduWeb,
                      child: const Text('vnEdu'),
                    ),
                  ],
                ),
                if (certTxt.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Chứng thư số SmartCA/VNPT: $certTxt', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
                if (kcTxt.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('Trạng thái kết chuyển: $kcTxt', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ],
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Card(
            color: cs.errorContainer.withOpacity(0.45),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: TextStyle(color: cs.onErrorContainer, fontSize: 12.5)),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Cổng thao tác nhanh Học bạ số', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(VnEduV2ApiService.kModHocBaSo, 'Học bạ điện tử'),
                      icon: const Icon(Icons.menu_book_rounded, size: 17),
                      label: const Text('Học bạ điện tử'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(VnEduV2ApiService.kModDashboardHocBa, 'Dashboard Sổ điểm TH'),
                      icon: const Icon(Icons.dashboard_rounded, size: 17),
                      label: const Text('Dashboard SĐTH'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(VnEduV2ApiService.kModKetChuyenHocBa, 'Kết chuyển Học bạ'),
                      icon: const Icon(Icons.move_up_rounded, size: 17),
                      label: const Text('Kết chuyển file'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(VnEduV2ApiService.kModSoHoaHocBa, 'Số hóa Học bạ'),
                      icon: const Icon(Icons.document_scanner_rounded, size: 17),
                      label: const Text('Số hóa HB'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(VnEduV2ApiService.kModDashboardGcntn, 'GCN Tốt nghiệp'),
                      icon: const Icon(Icons.workspace_premium_rounded, size: 17),
                      label: const Text('GCN Tốt nghiệp'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _viewFileIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ID tệp ký số / Học bạ cần xem PDF',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () async {
                        final fid = _viewFileIdCtrl.text.trim();
                        if (fid.isEmpty) return;
                        await VnEduV2ApiService.openSignedFileViewer(
                          widget.getWebController(),
                          fileId: fid,
                          isHocBa: true,
                        );
                        if (!mounted) return;
                        widget.onOpenVnEduWeb();
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                      label: const Text('Xem file'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_monPhuList.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Danh sách ký Học bạ môn phụ (${_monPhuList.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 6),
          ..._monPhuList.take(30).map((it) {
            final title = (it['ten_lop'] ?? it['lop'] ?? it['ten_mon'] ?? 'Bản ghi ký').toString();
            final sub = [
              if (it['ten_mon'] != null) 'Môn: ${it['ten_mon']}',
              if (it['trang_thai'] != null) 'Trạng thái: ${it['trang_thai']}',
            ].join(' • ');
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: Icon(Icons.edit_document, color: accent),
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: sub.isEmpty ? null : Text(sub),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSllTab(ColorScheme cs, Color accent) {
    final students = _store.homeroomStudents;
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
                    Icon(Icons.sms_rounded, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Trợ lý Sổ liên lạc (${_store.activeHomeroomLopName.isEmpty ? "Chưa chọn lớp CN" : _store.activeHomeroomLopName})',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                    DropdownButton<String>(
                      value: _sllScope,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'gvcn', child: Text('GVCN')),
                        DropdownMenuItem(value: 'gvbm', child: Text('GVBM')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _sllScope = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _sllTemplates.entries.map((e) {
                    return ActionChip(
                      label: Text(e.key, style: const TextStyle(fontSize: 11.5)),
                      onPressed: () => setState(() => _sllCtrl.text = e.value),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sllCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung tin nhắn Sổ liên lạc / Zalo phụ huynh',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _sendSll,
                        icon: const Icon(Icons.send_rounded, size: 17),
                        label: Text(
                          _selectedHsIds.isEmpty
                              ? 'Gửi SLL cả lớp'
                              : 'Gửi SLL (${_selectedHsIds.length} HS)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: _sllCtrl.text.trim()));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Đã copy nội dung để dán sang nhóm Zalo!')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copy Zalo'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          students.isEmpty
              ? 'Mở Trợ lý GVCN hoặc đồng bộ sáng sớm để nạp danh sách HS chọn gửi riêng lẻ.'
              : 'Chọn học sinh nhận tin (${_selectedHsIds.length}/${students.length} — bỏ trống để gửi cả lớp):',
          style: TextStyle(fontSize: 12.2, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        ...students.take(50).map((hs) {
          final id = (hs['id'] ?? hs['hoc_sinh_id'] ?? '').toString();
          final name = (hs['ho_ten'] ?? hs['ten'] ?? 'Học sinh').toString();
          final checked = id.isNotEmpty && _selectedHsIds.contains(id);
          return CheckboxListTile(
            dense: true,
            value: checked,
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            onChanged: id.isEmpty
                ? null
                : (v) {
                    setState(() {
                      if (v == true) {
                        _selectedHsIds.add(id);
                      } else {
                        _selectedHsIds.remove(id);
                      }
                    });
                  },
          );
        }),
      ],
    );
  }

  Widget _buildNeNepBanTruTab(ColorScheme cs, Color accent) {
    final students = _store.homeroomStudents;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Ghi nhận nhanh Nề nếp / Khen thưởng / Kỷ luật',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'ne_nep', label: Text('Nề nếp')),
                    ButtonSegment(value: 'khen_thuong', label: Text('Khen thưởng')),
                    ButtonSegment(value: 'ky_luat', label: Text('Kỷ luật')),
                  ],
                  selected: {_recordKind},
                  onSelectionChanged: (s) => setState(() => _recordKind = s.first),
                ),
                const SizedBox(height: 10),
                if (students.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: _selectedRecordHsId.isEmpty ? null : _selectedRecordHsId,
                    decoration: const InputDecoration(
                      labelText: 'Chọn học sinh (để trống nếu ghi chung lớp)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: students.map((hs) {
                      final id = (hs['id'] ?? hs['hoc_sinh_id'] ?? '').toString();
                      final name = (hs['ho_ten'] ?? hs['ten'] ?? 'HS').toString();
                      return DropdownMenuItem(value: id, child: Text(name));
                    }).toList(),
                    onChanged: (v) => setState(() => _selectedRecordHsId = v ?? ''),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _recordContentCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nội dung ghi nhận',
                          hintText: 'VD: Đi học đúng giờ, tích cực trực nhật...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _recordPointCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Điểm',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _saveDisciplineRecord,
                    icon: const Icon(Icons.save_rounded, size: 17),
                    label: const Text('Lưu ghi nhận lên vnEdu'),
                  ),
                ),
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
                const Text('Bán trú, Quẹt thẻ & Phòng chống bạo lực học đường',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _busy ? null : _loadCardLogs,
                      icon: const Icon(Icons.fingerprint_rounded, size: 17),
                      label: const Text('Xem log thẻ / vân tay'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final r = await VnEduV2ApiService.exportBanTruPackage(widget.getWebController());
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r['ok'] == true
                                  ? 'Đang tải gói Báo ăn Bán trú (ZIP) từ vnEdu...'
                                  : 'Chưa tải được — hãy mở tab vnEdu trước.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.folder_zip_rounded, size: 17),
                      label: const Text('Xuất ZIP Báo ăn'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(VnEduV2ApiService.kModNeNep, 'Quản lý Nề nếp'),
                      icon: const Icon(Icons.rule_rounded, size: 17),
                      label: const Text('Mở Nề nếp'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onOpenVnEduModule(
                        VnEduV2ApiService.kModBaoLucHocDuong,
                        'Phòng chống bạo lực học đường',
                      ),
                      icon: const Icon(Icons.shield_outlined, size: 17),
                      label: const Text('An toàn trường học'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_cardLogs.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Lịch sử điểm danh thẻ từ / vân tay (${_cardLogs.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 6),
          ..._cardLogs.take(30).map((it) {
            final name = (it['ho_ten'] ?? it['ten_hs'] ?? 'Học sinh').toString();
            final time = (it['thoi_gian'] ?? it['gio_vao'] ?? it['ngay'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.badge_outlined, color: Colors.teal),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: time.isEmpty ? null : Text(time),
              ),
            );
          }),
        ],
      ],
    );
  }
}
