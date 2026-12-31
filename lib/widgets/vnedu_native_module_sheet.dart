import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/app_shared_data_store.dart';
import '../services/vnedu_v2_api_service.dart';

/// Giao diện hiển thị NATIVE riêng cho mọi phân hệ vnEdu (hạn chế tối đa mở tab WebView).
/// - Tự động tải dữ liệu JSON sống từ vnEdu ngay trên nền (không chuyển sang tab Web).
/// - Tự nhận diện & Việt hóa các trường thông tin quan trọng, hiển thị thẻ chi tiết rõ ràng.
/// - Có sẵn tìm kiếm nhanh, lọc, thẻ tổng hợp KPI, sao chép/chia sẻ Zalo, xuất Excel (.csv)
///   và các nút hành động nghiệp vụ trực tiếp theo từng phân hệ (Duyệt, Xuất Excel vnEdu, Gửi SLL, Ký số...).
class VnEduNativeModuleSheet extends StatefulWidget {
  final String openClass;
  final String title;
  final InAppWebViewController? Function() getWebController;
  final VoidCallback onFallbackOpenWeb;

  const VnEduNativeModuleSheet({
    super.key,
    required this.openClass,
    required this.title,
    required this.getWebController,
    required this.onFallbackOpenWeb,
  });

  static Future<void> show(
    BuildContext context, {
    required String openClass,
    required String title,
    required InAppWebViewController? Function() getWebController,
    required VoidCallback onFallbackOpenWeb,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VnEduNativeModuleSheet(
        openClass: openClass,
        title: title,
        getWebController: getWebController,
        onFallbackOpenWeb: onFallbackOpenWeb,
      ),
    );
  }

  @override
  State<VnEduNativeModuleSheet> createState() => _VnEduNativeModuleSheetState();
}

class _VnEduNativeModuleSheetState extends State<VnEduNativeModuleSheet> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _search = '';
  String _sourceHint = '';
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _summary = {};

  static const Map<String, String> _viFieldLabels = {
    'ho_ten': 'Họ và tên',
    'ten_hs': 'Học sinh',
    'ten_gv': 'Giáo viên',
    'ten': 'Tên',
    'title': 'Tiêu đề',
    'tieu_de': 'Tiêu đề',
    'trich_yeu': 'Trích yếu',
    'noi_dung': 'Nội dung',
    'ten_lop': 'Lớp',
    'lop': 'Lớp',
    'ten_mon': 'Môn học',
    'mon': 'Môn học',
    'trang_thai': 'Trạng thái',
    'status': 'Trạng thái',
    'so_hieu': 'Số hiệu',
    'so_ky_hieu': 'Số ký hiệu',
    'ngay_ban_hanh': 'Ngày ban hành',
    'ngay_tao': 'Ngày tạo',
    'ngay': 'Ngày',
    'thoi_gian': 'Thời gian',
    'tu_ngay': 'Từ ngày',
    'den_ngay': 'Đến ngày',
    'nguoi_gui': 'Người gửi',
    'nguoi_tao': 'Người tạo',
    'nguoi_ky': 'Người ký',
    'co_quan': 'Cơ quan',
    'don_vi': 'Đơn vị',
    'to_cm': 'Tổ chuyên môn',
    'bo_mon': 'Bộ môn',
    'chuc_vu': 'Chức vụ',
    'ly_do': 'Lý do',
    'ghi_chu': 'Ghi chú',
    'dia_diem': 'Địa điểm',
    'so_luong': 'Số lượng',
    'tong': 'Tổng số',
    'da_nhap': 'Đã nhập',
    'chua_nhap': 'Còn thiếu',
    'ty_le': 'Tỷ lệ',
    'gia_tri': 'Giá trị',
    'loai': 'Phân loại',
    'hinh_thuc': 'Hình thức',
    'sdt': 'Số điện thoại',
    'dien_thoai': 'Số điện thoại',
    'email': 'Email',
    'ma_hs': 'Mã HS',
    'ma_so': 'Mã số',
    'hanh_kiem': 'Hạnh kiểm / RL',
    'hoc_luc': 'Học lực',
    'diem': 'Điểm',
    'ket_qua': 'Kết quả',
  };

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final store = AppSharedDataStore.instance;
    try {
      final res = await VnEduV2ApiService.fetchNativeModuleData(
        widget.getWebController(),
        openClass: widget.openClass,
        hocKy: store.hocKy,
        capHoc: store.capHoc,
        lopId: store.activeHomeroomLopId,
        force: force,
      );
      if (!mounted) return;
      final rawItems = (res['items'] is List)
          ? (res['items'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];

      // Fallback sang kho RAM AppSharedDataStore nếu API trả rỗng mà máy đã có sẵn dữ liệu
      final fallbackItems =
          rawItems.isNotEmpty ? rawItems : _fallbackFromStore(store);

      setState(() {
        _items = fallbackItems;
        _summary = (res['summary'] is Map)
            ? Map<String, dynamic>.from(res['summary'] as Map)
            : <String, dynamic>{};
        _sourceHint = (res['source'] ?? '').toString();
        if (fallbackItems.isEmpty) {
          final reason = (res['emptyReason'] ?? res['error'] ?? '').toString().trim();
          if (reason.isNotEmpty) {
            _error = reason;
          } else if (res['ok'] != true) {
            _error = 'Phân hệ này chưa có dữ liệu hoặc cần đăng nhập vnEdu trước.';
          }
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      final fallbackItems = _fallbackFromStore(store);
      setState(() {
        _items = fallbackItems;
        if (fallbackItems.isEmpty) {
          _error = 'Không tải được dữ liệu trực tiếp: $e';
        }
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> _fallbackFromStore(AppSharedDataStore store) {
    final c = widget.openClass;
    final gvcn = store.gvcnHomeroomData;
    final bgh = store.bghDashboardData;

    if (c == VnEduV2ApiService.kModBaoAnBanTru && gvcn['banTru'] is List) {
      return (gvcn['banTru'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (c == VnEduV2ApiService.kModYTe && gvcn['sucKhoe'] is List) {
      return (gvcn['sucKhoe'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (c == VnEduV2ApiService.kModNeNep) {
      final out = <Map<String, dynamic>>[];
      if (gvcn['khenThuong'] is List) {
        for (final e in (gvcn['khenThuong'] as List).whereType<Map>()) {
          out.add({'loai': 'Khen thưởng', ...Map<String, dynamic>.from(e)});
        }
      }
      if (gvcn['kyLuat'] is List) {
        for (final e in (gvcn['kyLuat'] as List).whereType<Map>()) {
          out.add({'loai': 'Kỷ luật / Nề nếp', ...Map<String, dynamic>.from(e)});
        }
      }
      if (out.isNotEmpty) return out;
    }
    if (c == VnEduV2ApiService.kModKhcn && bgh['giaoAnChoDuyet'] is List) {
      return (bgh['giaoAnChoDuyet'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (c == VnEduV2ApiService.kModHoSoNhanSu && store.hoSoGv.isNotEmpty) {
      return [
        for (final entry in store.hoSoGv.entries)
          if (entry.value != null &&
              entry.value.toString().trim().isNotEmpty &&
              entry.value is! Map &&
              entry.value is! List)
            {'ten': _labelForKey(entry.key), 'noi_dung': entry.value.toString()},
      ];
    }
    if (c == VnEduV2ApiService.kModSoToChuyenMon && store.dsGvTbm.isNotEmpty) {
      return store.dsGvTbm;
    }
    return const [];
  }

  String _labelForKey(String rawKey) {
    final k = rawKey.trim().toLowerCase();
    if (_viFieldLabels.containsKey(k)) return _viFieldLabels[k]!;
    final cleaned = rawKey.replaceAll('_', ' ').trim();
    if (cleaned.isEmpty) return rawKey;
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }

  String _itemTitle(Map<String, dynamic> it, int idx) {
    for (final k in const [
      'tieu_de',
      'title',
      'trich_yeu',
      'ho_ten',
      'ten_hs',
      'ten_gv',
      'ten',
      'name',
      'ten_lop',
      'ten_mon',
      'noi_dung',
    ]) {
      final v = VnEduV2ApiService.cleanApiText(it[k], maxLen: 120);
      if (v.isNotEmpty) return v;
    }
    return 'Mục #${idx + 1}';
  }

  String _itemStatus(Map<String, dynamic> it) {
    for (final k in const ['trang_thai_text', 'trang_thai', 'status', 'loai', 'ket_qua']) {
      final v = VnEduV2ApiService.cleanApiText(it[k], maxLen: 40);
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  List<MapEntry<String, String>> _visibleFields(Map<String, dynamic> it) {
    final out = <MapEntry<String, String>>[];
    const skip = {
      'id',
      'uid',
      'hoc_sinh_id',
      'lop_id',
      'truong_id',
      'giao_vien_id',
      'nam_hoc',
      '__v',
    };
    for (final e in it.entries) {
      final kl = e.key.toLowerCase();
      if (skip.contains(kl) || kl.endsWith('_id')) continue;
      if (e.value == null || e.value is Map || e.value is List) continue;
      final val = VnEduV2ApiService.cleanApiText(e.value, maxLen: 160);
      if (val.isEmpty || val == 'null') continue;
      out.add(MapEntry(_labelForKey(e.key), val));
      if (out.length >= 8) break;
    }
    return out;
  }

  List<Map<String, dynamic>> get _filteredItems {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _items;
    return _items.where((it) {
      return it.values.any(
        (v) => v != null && v.toString().toLowerCase().contains(q),
      );
    }).toList();
  }

  String _buildPlainExportText() {
    final store = AppSharedDataStore.instance;
    final list = _filteredItems;
    final sb = StringBuffer()
      ..writeln('📌 ${widget.title.toUpperCase()}')
      ..writeln(
          '🏫 ${store.effectiveSchoolName.isNotEmpty ? store.effectiveSchoolName : 'Nhà trường'} • ${store.hocKyLabel} (${store.effectiveSchoolYear})')
      ..writeln('📊 Tổng số mục: ${list.length}')
      ..writeln('────────────────────');
    for (int i = 0; i < list.length && i < 30; i++) {
      final it = list[i];
      final title = _itemTitle(it, i);
      final st = _itemStatus(it);
      sb.writeln('${i + 1}. $title${st.isNotEmpty ? " [$st]" : ""}');
      final fields = _visibleFields(it).take(3);
      for (final f in fields) {
        if (f.value == title || f.value == st) continue;
        sb.writeln('   • ${f.key}: ${f.value}');
      }
    }
    if (list.length > 30) {
      sb.writeln('... và ${list.length - 30} mục khác.');
    }
    return sb.toString().trim();
  }

  Future<void> _exportCsv() async {
    final list = _filteredItems;
    if (list.isEmpty) {
      _toast('Chưa có dữ liệu để xuất Excel.');
      return;
    }
    setState(() => _busy = true);
    try {
      final keys = <String>[];
      for (final it in list.take(10)) {
        for (final k in it.keys) {
          if (!keys.contains(k) &&
              it[k] is! Map &&
              it[k] is! List &&
              !k.toLowerCase().endsWith('_id')) {
            keys.add(k);
          }
        }
      }
      String esc(String v) {
        final s = v.replaceAll('\r', ' ').replaceAll('\n', ' ');
        return (s.contains(',') || s.contains('"'))
            ? '"${s.replaceAll('"', '""')}"'
            : s;
      }

      final sb = StringBuffer();
      sb.writeln(keys.map((k) => esc(_labelForKey(k))).join(','));
      for (final it in list) {
        sb.writeln(keys
            .map((k) => esc(VnEduV2ApiService.cleanApiText(it[k], maxLen: 200)))
            .join(','));
      }
      final dir = await getTemporaryDirectory();
      final safe = widget.title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
      final path =
          '${dir.path}/${safe}_${DateTime.now().millisecondsSinceEpoch}.csv';
      final file = File(path);
      await file.writeAsBytes(
        <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(sb.toString())],
        flush: true,
      );
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv')],
        subject: widget.title,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runVnEduExcelExport(String callName, String label) async {
    setState(() => _busy = true);
    try {
      final store = AppSharedDataStore.instance;
      final res = await VnEduV2ApiService.triggerVnEduExport(
        widget.getWebController(),
        callName: callName,
        extraParams: {
          if (store.activeHomeroomLopId.isNotEmpty)
            'lop_id': store.activeHomeroomLopId,
          'hoc_ky': store.hocKy,
          'cap_hoc': store.capHoc,
        },
      );
      _toast(res['ok'] == true
          ? 'Đã tạo yêu cầu xuất $label từ vnEdu!'
          : (res['error'] ?? 'Chưa xuất được $label.').toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _quickApproveItem(Map<String, dynamic> it, bool approve) async {
    final id = (it['id'] ?? it['uid'] ?? '').toString().trim();
    if (id.isEmpty) {
      _toast('Mục này chưa có mã hồ sơ để duyệt trực tiếp.');
      return;
    }
    setState(() => _busy = true);
    try {
      final type = widget.openClass == VnEduV2ApiService.kModKhcn
          ? 'khcn'
          : 'gadt';
      final res = await VnEduV2ApiService.reviewGadtOrKhcn(
        widget.getWebController(),
        kind: type,
        id: id,
        approve: approve,
      );
      if (res['ok'] == true) {
        AppSharedDataStore.instance.markDirty(SharedDataDomain.bgh);
        AppSharedDataStore.instance.markDirty(SharedDataDomain.giaoAn);
        _toast(approve ? 'Đã phê duyệt thành công!' : 'Đã gửi yêu cầu trả lại!');
        await _loadData(force: true);
      } else {
        _toast((res['error'] ?? 'Thao tác duyệt chưa thành công.').toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openQuickSllDialog() async {
    final store = AppSharedDataStore.instance;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Gửi SLL nhanh (${store.activeHomeroomLopName.isNotEmpty ? store.activeHomeroomLopName : 'Lớp phụ trách'})'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'Nhập nội dung thông báo gửi phụ huynh...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Gửi ngay')),
        ],
      ),
    );
    final text = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true || text.isEmpty) return;
    setState(() => _busy = true);
    try {
      final res = await VnEduV2ApiService.sendQuickSll(
        widget.getWebController(),
        mode: store.isGvcn ? 'gvcn' : 'gvbm',
        lopId: store.activeHomeroomLopId,
        content: text,
      );
      _toast(res['ok'] == true
          ? 'Đã gửi thông báo SLL thành công!'
          : (res['error'] ?? 'Gửi SLL chưa thành công.').toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showItemDetailDialog(Map<String, dynamic> it, int idx) {
    final fields = <MapEntry<String, String>>[];
    for (final e in it.entries) {
      if (e.value == null || e.value is Map || e.value is List) continue;
      final v = VnEduV2ApiService.cleanApiText(e.value, maxLen: 400);
      if (v.isEmpty || v == 'null') continue;
      fields.add(MapEntry(_labelForKey(e.key), v));
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          _itemTitle(it, idx),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: fields.length,
            separatorBuilder: (_, __) => const Divider(height: 10),
            itemBuilder: (_, i) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fields[i].key,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(ctx).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 2),
                SelectableText(
                  fields[i].value,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              final text = fields.map((f) => '${f.key}: ${f.value}').join('\n');
              Clipboard.setData(ClipboardData(text: text));
              Navigator.pop(ctx);
              _toast('Đã sao chép chi tiết!');
            },
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: const Text('Sao chép'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  List<Widget> _buildContextActionButtons(ColorScheme cs) {
    final c = widget.openClass;
    final buttons = <Widget>[
      FilledButton.tonalIcon(
        onPressed: _busy || _items.isEmpty
            ? null
            : () => Share.share(_buildPlainExportText(), subject: widget.title),
        icon: const Icon(Icons.share_rounded, size: 16),
        label: const Text('Gửi Zalo', style: TextStyle(fontSize: 12)),
      ),
      FilledButton.tonalIcon(
        onPressed: _busy || _items.isEmpty ? null : _exportCsv,
        icon: const Icon(Icons.table_chart_rounded, size: 16),
        label: const Text('Xuất Excel', style: TextStyle(fontSize: 12)),
      ),
      OutlinedButton.icon(
        onPressed: _busy || _items.isEmpty
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: _buildPlainExportText()));
                _toast('Đã sao chép danh sách!');
              },
        icon: const Icon(Icons.copy_rounded, size: 16),
        label: const Text('Sao chép', style: TextStyle(fontSize: 12)),
      ),
    ];

    if (c == VnEduV2ApiService.kModLyDoNghi) {
      buttons.insert(
        0,
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _runVnEduExcelExport('app.edu.diem_danh.ly_do_nghi.exportExcel', 'Excel Lý do nghỉ'),
          icon: const Icon(Icons.download_rounded, size: 16),
          label: const Text('Excel Lý do nghỉ', style: TextStyle(fontSize: 12)),
        ),
      );
    } else if (c == VnEduV2ApiService.kModBaoAnBanTru) {
      buttons.insert(
        0,
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    final now = DateTime.now();
                    final res = await VnEduV2ApiService.exportBanTruPackage(
                      widget.getWebController(),
                      thang: '${now.month}',
                    );
                    _toast(res['ok'] == true
                        ? 'Đã khởi tạo gói ZIP Báo ăn Bán trú!'
                        : (res['error'] ?? 'Chưa xuất được ZIP báo ăn.').toString());
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          icon: const Icon(Icons.archive_rounded, size: 16),
          label: const Text('Xuất ZIP Báo ăn', style: TextStyle(fontSize: 12)),
        ),
      );
    } else if (c == VnEduV2ApiService.kModUyQuyenSms ||
        c == VnEduV2ApiService.kModBaoCaoSll) {
      buttons.insert(
        0,
        FilledButton.icon(
          onPressed: _busy ? null : _openQuickSllDialog,
          icon: const Icon(Icons.sms_rounded, size: 16),
          label: const Text('Gửi SLL nhanh', style: TextStyle(fontSize: 12)),
        ),
      );
    }

    return buttons;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final list = _filteredItems;
    final isApprovable = widget.openClass == VnEduV2ApiService.kModKhcn &&
        (AppSharedDataStore.instance.isBgh ||
            AppSharedDataStore.instance.isToTruong ||
            AppSharedDataStore.instance.isAdmin);

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: cs.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.dashboard_customize_rounded,
                        color: cs.primary, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _loading
                              ? 'Đang tải trực tiếp từ vnEdu...'
                              : '${list.length} bản ghi${_sourceHint.isNotEmpty ? " • $_sourceHint" : ""}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tải lại từ vnEdu',
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    onPressed: _loading ? null : () => _loadData(force: true),
                  ),
                  IconButton(
                    tooltip: 'Mở bản web gốc vnEdu (nâng cao)',
                    icon: const Icon(Icons.public_rounded, size: 20),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onFallbackOpenWeb();
                    },
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Thanh tìm kiếm nhanh + nút thao tác nghiệp vụ
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    onChanged: (v) => setState(() => _search = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: 'Tìm nhanh theo tên, lớp, nội dung, trạng thái...',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final btn in _buildContextActionButtons(cs)) ...[
                          btn,
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (_summary.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _summary.entries.take(5).map((e) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_labelForKey(e.key)}: ${VnEduV2ApiService.cleanApiText(e.value, maxLen: 40)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

            if (_loading || _busy) const LinearProgressIndicator(minHeight: 2),

            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : list.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.inbox_outlined,
                                    size: 46, color: cs.onSurfaceVariant),
                                const SizedBox(height: 10),
                                Text(
                                  _error ??
                                      'Hiện chưa có bản ghi nào trong "${widget.title}" cho kỳ học hiện tại.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    FilledButton.tonalIcon(
                                      onPressed: () => _loadData(force: true),
                                      icon: const Icon(Icons.refresh_rounded,
                                          size: 17),
                                      label: const Text('Thử tải lại'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        Navigator.pop(context);
                                        widget.onFallbackOpenWeb();
                                      },
                                      icon: const Icon(Icons.public_rounded,
                                          size: 17),
                                      label: const Text('Mở web gốc vnEdu'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                          itemCount: list.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final it = list[idx];
                            final title = _itemTitle(it, idx);
                            final status = _itemStatus(it);
                            final fields = _visibleFields(it)
                                .where((f) =>
                                    f.value != title && f.value != status)
                                .take(5)
                                .toList();

                            return Card(
                              margin: EdgeInsets.zero,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _showItemDetailDialog(it, idx),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${idx + 1}. $title',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                          ),
                                          if (status.isNotEmpty)
                                            Container(
                                              margin: const EdgeInsets.only(
                                                  left: 8),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: cs.primary
                                                    .withValues(alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                status,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: cs.primary,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (fields.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        for (final f in fields)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 2),
                                            child: RichText(
                                              text: TextSpan(
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: cs.onSurface,
                                                ),
                                                children: [
                                                  TextSpan(
                                                    text: '${f.key}: ',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                  TextSpan(text: f.value),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                      if (isApprovable) ...[
                                        const SizedBox(height: 8),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          children: [
                                            OutlinedButton.icon(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _quickApproveItem(
                                                      it, false),
                                              icon: const Icon(
                                                  Icons.undo_rounded,
                                                  size: 15),
                                              label: const Text('Trả lại',
                                                  style:
                                                      TextStyle(fontSize: 12)),
                                            ),
                                            const SizedBox(width: 8),
                                            FilledButton.icon(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _quickApproveItem(
                                                      it, true),
                                              icon: const Icon(
                                                  Icons.check_rounded,
                                                  size: 15),
                                              label: const Text('Phê duyệt',
                                                  style:
                                                      TextStyle(fontSize: 12)),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
