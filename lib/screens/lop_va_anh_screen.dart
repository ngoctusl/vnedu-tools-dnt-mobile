import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/background_permission_service.dart';
import '../services/face_recognition_service.dart';
import '../services/student_avatar_cache.dart';

class _HsClassItem {
  final String id;
  final String ten;
  final String khoi;
  final int sySo;
  final String gvcn;
  final bool isChuNhiem;
  final bool canEdit;

  const _HsClassItem({
    required this.id,
    required this.ten,
    required this.khoi,
    required this.sySo,
    required this.gvcn,
    required this.isChuNhiem,
    required this.canEdit,
  });
}

class _HsStudentItem {
  final String id;
  final int stt;
  final String maHs;
  final String moetId;
  final String hoTen;
  final String ngaySinh;
  final String gioiTinh; // "1" = Nam, "0" = Nữ
  final String danToc;
  final String maDinhDanh;
  final String sllMobile;
  final String diaChi;
  final String diaChi2;
  final String loaiCuTru;
  final String loaiCuTruText;
  final String imageId;
  final bool hasPhoto;
  final String thumbUrl;
  final String fullPhotoUrl;
  final Map<String, dynamic> raw;

  const _HsStudentItem({
    required this.id,
    required this.stt,
    required this.maHs,
    required this.moetId,
    required this.hoTen,
    required this.ngaySinh,
    required this.gioiTinh,
    required this.danToc,
    required this.maDinhDanh,
    required this.sllMobile,
    required this.diaChi,
    required this.diaChi2,
    required this.loaiCuTru,
    required this.loaiCuTruText,
    required this.imageId,
    required this.hasPhoto,
    required this.thumbUrl,
    required this.fullPhotoUrl,
    required this.raw,
  });

  bool get isNam => gioiTinh == '1';
  bool get isBanTru =>
      loaiCuTru == '1' || loaiCuTruText.toLowerCase().contains('bán trú');

  factory _HsStudentItem.fromMap(Map<String, dynamic> m) {
    final rawMap = m['raw'] is Map
        ? Map<String, dynamic>.from(m['raw'] as Map)
        : <String, dynamic>{};
    return _HsStudentItem(
      id: '${m['id'] ?? ''}',
      stt: int.tryParse('${m['stt'] ?? 0}') ?? 0,
      maHs: '${m['ma_hs'] ?? ''}',
      moetId: '${m['moet_id'] ?? ''}',
      hoTen: '${m['ho_ten'] ?? ''}',
      ngaySinh: '${m['ngay_sinh'] ?? ''}',
      gioiTinh: '${m['gioi_tinh'] ?? '1'}',
      danToc: '${m['dan_toc'] ?? ''}',
      maDinhDanh: '${m['ma_dinh_danh'] ?? ''}',
      sllMobile: '${m['sll_mobile'] ?? ''}',
      diaChi: '${m['dia_chi'] ?? ''}',
      diaChi2: '${m['dia_chi2'] ?? ''}',
      loaiCuTru: '${m['loai_cu_tru'] ?? ''}',
      loaiCuTruText: '${m['loai_cu_tru_text'] ?? ''}',
      imageId: '${m['image_id'] ?? ''}',
      hasPhoto: m['hasPhoto'] == true,
      thumbUrl: '${m['thumbUrl'] ?? ''}',
      fullPhotoUrl: '${m['fullPhotoUrl'] ?? ''}',
      raw: rawMap,
    );
  }
}

class LopVaAnhScreen extends StatefulWidget {
  final int openTrigger;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;

  const LopVaAnhScreen({
    super.key,
    required this.openTrigger,
    required this.onBridgeCall,
    required this.onOpenVnEduWeb,
  });

  @override
  State<LopVaAnhScreen> createState() => _LopVaAnhScreenState();
}

class _LopVaAnhScreenState extends State<LopVaAnhScreen> {
  bool _loadingClasses = false;
  bool _loadingStudents = false;
  String? _errorMsg;
  String _year = '';

  List<_HsClassItem> _classes = [];
  String _selectedLopId = '';
  List<_HsStudentItem> _students = [];

  // studentId -> decoded photo bytes (cached in memory for crisp rendering)
  final Map<String, Uint8List> _photoCache = {};
  final Set<String> _uploadingIds = {};

  String _searchQuery = '';
  String _filterMode = 'all'; // all | missing_photo | has_photo | ban_tru
  bool _gridView = false;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    StudentAvatarCache.instance.ensureLoaded();
    _initLoad();
  }

  @override
  void didUpdateWidget(covariant LopVaAnhScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger) {
      if (_classes.isEmpty || _students.isEmpty) {
        _initLoad();
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  _HsClassItem? get _currentClass {
    for (final c in _classes) {
      if (c.id == _selectedLopId) return c;
    }
    return _classes.isNotEmpty ? _classes.first : null;
  }

  Future<void> _initLoad() async {
    setState(() {
      _loadingClasses = true;
      _errorMsg = null;
    });
    try {
      final res = await widget.onBridgeCall('MOBILE_HS_GET_CLASSES', {});
      if (!mounted) return;
      if (res['ok'] != true) {
        setState(() {
          _loadingClasses = false;
          _errorMsg =
              '${res['error'] ?? 'Chưa kết nối được phiên đăng nhập vnEdu.'}';
        });
        return;
      }
      final rawClasses = (res['classes'] as List?) ?? [];
      final parsed = <_HsClassItem>[];
      for (final item in rawClasses) {
        if (item is Map) {
          parsed.add(
            _HsClassItem(
              id: '${item['id'] ?? ''}',
              ten: '${item['ten'] ?? ''}',
              khoi: '${item['khoi'] ?? ''}',
              sySo: int.tryParse('${item['sy_so'] ?? 0}') ?? 0,
              gvcn: '${item['hotengv'] ?? ''}',
              isChuNhiem: item['is_chunhiem'] == true,
              canEdit: item['gvcn_sua'] == true || item['is_chunhiem'] == true,
            ),
          );
        }
      }
      final defaultId = '${res['defaultLopId'] ?? ''}';
      final nextLopId = _selectedLopId.isNotEmpty &&
              parsed.any((c) => c.id == _selectedLopId)
          ? _selectedLopId
          : (defaultId.isNotEmpty
              ? defaultId
              : (parsed.isNotEmpty ? parsed.first.id : ''));

      setState(() {
        _classes = parsed;
        _year = '${res['year'] ?? ''}';
        _selectedLopId = nextLopId;
        _loadingClasses = false;
      });
      if (nextLopId.isNotEmpty) {
        await _loadStudents(nextLopId);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingClasses = false;
        _errorMsg = 'Lỗi tải danh sách lớp: $e';
      });
    }
  }

  Future<void> _loadStudents(String lopId) async {
    setState(() {
      _loadingStudents = true;
      _errorMsg = null;
    });
    try {
      final res = await widget.onBridgeCall('MOBILE_HS_LIST', {'lopId': lopId});
      if (!mounted) return;
      if (res['ok'] != true) {
        setState(() {
          _loadingStudents = false;
          _errorMsg = '${res['error'] ?? 'Không tải được danh sách học sinh.'}';
        });
        return;
      }
      final rows = (res['students'] as List?) ?? [];
      final list = <_HsStudentItem>[];
      for (final r in rows) {
        if (r is Map) {
          list.add(_HsStudentItem.fromMap(Map<String, dynamic>.from(r)));
        }
      }
      // Giải phóng bộ đệm RAM của lớp cũ (ảnh đã lưu trên đĩa ở StudentAvatarCache)
      if (_photoCache.length > 60) {
        _photoCache.clear();
      }
      setState(() {
        _students = list;
        _loadingStudents = false;
      });
      _prefetchThumbnails(list);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingStudents = false;
        _errorMsg = 'Lỗi tải học sinh: $e';
      });
    }
  }

  Future<void> _prefetchThumbnails(List<_HsStudentItem> list) async {
    final clsName = _currentClass?.ten ?? '';
    final byId = <String, _HsStudentItem>{for (final s in list) s.id: s};
    final toIndexFaces = <Map<String, dynamic>>[];

    final pending = <Map<String, String>>[];
    for (final s in list) {
      if (s.hasPhoto &&
          s.thumbUrl.isNotEmpty &&
          !_photoCache.containsKey(s.id)) {
        pending.add({'id': s.id, 'url': s.thumbUrl});
      }
    }
    for (var i = 0; i < pending.length; i += 12) {
      if (!mounted) return;
      final batch = pending.sublist(
        i,
        i + 12 > pending.length ? pending.length : i + 12,
      );
      try {
        final res = await widget.onBridgeCall(
          'MOBILE_HS_FETCH_THUMBS',
          {'items': batch},
        );
        if (!mounted) return;
        if (res['ok'] == true && res['thumbs'] is Map) {
          final thumbs = Map<String, dynamic>.from(res['thumbs'] as Map);
          bool updated = false;
          for (final entry in thumbs.entries) {
            final id = entry.key;
            final bytes = _decodeDataUrl('${entry.value}');
            if (bytes != null && bytes.isNotEmpty) {
              _photoCache[id] = bytes;
              updated = true;
              final st = byId[id];
              if (st != null && clsName.isNotEmpty) {
                StudentAvatarCache.instance.saveAvatarBytes(
                  hoTen: st.hoTen,
                  lop: clsName,
                  bytes: bytes,
                  notify: false,
                );
                toIndexFaces.add({
                  'hoTen': st.hoTen,
                  'lop': clsName,
                  'bytes': bytes,
                });
              }
            }
          }
          if (updated) {
            StudentAvatarCache.instance.notifyChanged();
            if (mounted) setState(() {});
          }
        }
      } catch (_) {}
    }

    // Tự động trích xuất bổ sung vector khuôn mặt ngầm theo lô (chỉ ghi JSON 1 lần, trễ 1.2s để không lag lúc mở lớp)
    if (toIndexFaces.isNotEmpty) {
      Future<void>.delayed(const Duration(milliseconds: 1200), () {
        FaceRecognitionService.instance
            .indexBatchFromBytesIfMissing(toIndexFaces);
      });
    }
  }

  Uint8List? _decodeDataUrl(String dataUrl) {
    try {
      final cleaned =
          dataUrl.contains(',') ? dataUrl.split(',').last : dataUrl;
      if (cleaned.trim().isEmpty) return null;
      return base64Decode(cleaned.trim());
    } catch (_) {
      return null;
    }
  }

  List<_HsStudentItem> get _filteredStudents {
    final q = _searchQuery.trim().toLowerCase();
    return _students.where((s) {
      if (_filterMode == 'missing_photo' && s.hasPhoto) return false;
      if (_filterMode == 'has_photo' && !s.hasPhoto) return false;
      if (_filterMode == 'ban_tru' && !s.isBanTru) return false;
      if (q.isNotEmpty) {
        final hay =
            '${s.stt} ${s.hoTen} ${s.maHs} ${s.maDinhDanh} ${s.sllMobile} ${s.diaChi}'
                .toLowerCase();
        return hay.contains(q);
      }
      return true;
    }).toList();
  }

  Future<void> _quickPhotoAction(
    _HsStudentItem student,
    String startMode,
  ) async {
    final clsName = _currentClass?.ten ?? '';
    final studioRes =
        await BackgroundPermissionService.instance.openIdPhotoStudio(
      studentName: student.hoTen,
      className: clsName,
      startMode: startMode,
    );
    if (!mounted || studioRes == null) return;
    final b64 = '${studioRes['base64'] ?? ''}'.trim();
    if (b64.isEmpty) return;

    setState(() => _uploadingIds.add(student.id));
    try {
      final upRes = await widget.onBridgeCall('MOBILE_HS_QUICK_UPDATE_PHOTO', {
        'hsId': student.id,
        'raw': student.raw,
        'base64': b64,
      });
      if (!mounted) return;
      setState(() => _uploadingIds.remove(student.id));
      if (upRes['ok'] == true) {
        final bytes = _decodeDataUrl(b64);
        if (bytes != null) {
          _photoCache[student.id] = bytes;
          StudentAvatarCache.instance.saveAvatarBytes(
            hoTen: student.hoTen,
            lop: clsName,
            bytes: bytes,
          );
          FaceRecognitionService.instance.indexSingleFromBytesIfMissing(
            hoTen: student.hoTen,
            lop: clsName,
            photoBytes: bytes,
            forceReplace: true,
          );
        }
        _showSnack(
          'Đã cập nhật ảnh thẻ cho ${student.hoTen} lên vnEdu!',
          isError: false,
        );
        await _loadStudents(_selectedLopId);
      } else {
        _showSnack(
          '${upRes['error'] ?? 'Không tải được ảnh lên vnEdu.'}',
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingIds.remove(student.id));
      _showSnack('Lỗi tải ảnh: $e', isError: true);
    }
  }

  void _showPhotoPickerSheet(_HsStudentItem student) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withOpacity(0.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Sửa nhanh ảnh thẻ • ${student.hoTen}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tự động căn khuôn mặt 3×4, chỉnh sáng, tách nền AI & ghép trang phục học sinh (tuỳ chọn).',
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _quickPhotoAction(student, 'camera');
                      },
                      icon: const Icon(Icons.camera_alt_rounded, size: 19),
                      label: const Text('Chụp ảnh thẻ AI'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _quickPhotoAction(student, 'gallery');
                      },
                      icon: const Icon(Icons.photo_library_rounded, size: 19),
                      label: const Text('Chọn file lưu'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                  ),
                ],
              ),
              if (student.hasPhoto || _photoCache.containsKey(student.id)) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _confirmAndDeleteStudentPhoto(student);
                  },
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Xoá ảnh thẻ trên vnEdu'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFEF4444)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openEditStudentSheet(student);
                },
                icon: const Icon(Icons.edit_note_rounded, size: 19),
                label: const Text('Xem & sửa toàn bộ thông tin học sinh'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmAndDeleteStudentPhoto(_HsStudentItem student) async {
    final clsName = _currentClass?.ten ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (cCtx) => AlertDialog(
        title: const Text('Xoá ảnh thẻ trên vnEdu?'),
        content: Text(
          'Bạn chắc chắn muốn xoá ảnh thẻ của ${student.hoTen} trên hệ thống vnEdu và trên máy?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(cCtx, false),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(cCtx, true),
            child: const Text('Xoá ảnh'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _uploadingIds.add(student.id));
    try {
      final res = await widget.onBridgeCall('MOBILE_HS_DELETE_PHOTO', {
        'hsId': student.id,
        'raw': student.raw,
      });
      if (!mounted) return;
      setState(() => _uploadingIds.remove(student.id));
      if (res['ok'] == true) {
        _photoCache.remove(student.id);
        await FaceRecognitionService.instance
            .deleteStudentFace(student.hoTen, clsName);
        _showSnack(
          'Đã xoá ảnh thẻ của ${student.hoTen} trên vnEdu & máy!',
          isError: false,
        );
        await _loadStudents(_selectedLopId);
      } else {
        _showSnack(
          '${res['error'] ?? 'Không xoá được ảnh trên vnEdu.'}',
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploadingIds.remove(student.id));
      _showSnack('Lỗi xoá ảnh: $e', isError: true);
    }
  }

  Future<void> _openEditStudentSheet(_HsStudentItem student) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _StudentEditSheet(
        student: student,
        className: _currentClass?.ten ?? '',
        initialPhotoBytes: _photoCache[student.id],
        onBridgeCall: widget.onBridgeCall,
        onPhotoUpdated: (bytes) {
          if (bytes != null) {
            _photoCache[student.id] = bytes;
          }
        },
      ),
    );
    if (saved == true && mounted) {
      _showSnack('Đã lưu thông tin ${student.hoTen} lên vnEdu!', isError: false);
      await _loadStudents(_selectedLopId);
    }
  }

  void _showSnack(String msg, {required bool isError}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFDC2626) : const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bg = theme.scaffoldBackgroundColor;
    final cardBg = theme.cardTheme.color ?? cs.surface;
    final borderCol = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);

    final total = _students.length;
    final withPhoto = _students.where((s) => s.hasPhoto).length;
    final missingPhoto = total - withPhoto;
    final namCount = _students.where((s) => s.isNam).length;
    final nuCount = total - namCount;
    final filtered = _filteredStudents;

    return Container(
      color: bg,
      child: Column(
        children: [
          // Top control header
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(bottom: BorderSide(color: borderCol)),
            ),
            child: Column(
              children: [
                // Class selector row
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderCol),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _classes.any((c) => c.id == _selectedLopId)
                                ? _selectedLopId
                                : null,
                            isExpanded: true,
                            hint: const Text('Chọn lớp học'),
                            items: _classes.map((c) {
                              final cnTag = c.isChuNhiem ? ' • CN' : '';
                              return DropdownMenuItem<String>(
                                value: c.id,
                                child: Text(
                                  'Lớp ${c.ten}$cnTag (${c.sySo} HS)',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: c.isChuNhiem
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: c.isChuNhiem
                                        ? const Color(0xFF0EA5E9)
                                        : null,
                                  ),
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null && val != _selectedLopId) {
                                setState(() => _selectedLopId = val);
                                _loadStudents(val);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      onPressed: () => setState(() => _gridView = !_gridView),
                      tooltip: _gridView ? 'Xem danh sách' : 'Xem lưới ảnh thẻ',
                      icon: Icon(
                        _gridView
                            ? Icons.view_list_rounded
                            : Icons.grid_view_rounded,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filledTonal(
                      onPressed: _loadingClasses || _loadingStudents
                          ? null
                          : () {
                              if (_selectedLopId.isNotEmpty) {
                                _loadStudents(_selectedLopId);
                              } else {
                                _initLoad();
                              }
                            },
                      tooltip: 'Tải lại',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // Compact KPI strip
                Row(
                  children: [
                    _buildKpiChip(
                      label: 'Sĩ số',
                      value: '$total',
                      color: const Color(0xFF38BDF8),
                      active: _filterMode == 'all',
                      onTap: () => setState(() => _filterMode = 'all'),
                    ),
                    const SizedBox(width: 6),
                    _buildKpiChip(
                      label: 'Có ảnh',
                      value: '$withPhoto',
                      color: const Color(0xFF10B981),
                      active: _filterMode == 'has_photo',
                      onTap: () => setState(() => _filterMode = 'has_photo'),
                    ),
                    const SizedBox(width: 6),
                    _buildKpiChip(
                      label: 'Thiếu ảnh',
                      value: '$missingPhoto',
                      color: missingPhoto > 0
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF64748B),
                      active: _filterMode == 'missing_photo',
                      onTap: () =>
                          setState(() => _filterMode = 'missing_photo'),
                    ),
                    const SizedBox(width: 6),
                    _buildKpiChip(
                      label: 'Nam/Nữ',
                      value: '$namCount/$nuCount',
                      color: const Color(0xFF8B5CF6),
                      active: _filterMode == 'ban_tru',
                      onTap: () => setState(
                        () => _filterMode =
                            _filterMode == 'ban_tru' ? 'all' : 'ban_tru',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // Search bar
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Tìm tên HS, mã HS, CCCD, SĐT phụ huynh...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    filled: true,
                    fillColor: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderCol),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderCol),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Body
          Expanded(
            child: _loadingClasses || _loadingStudents
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Đang tải danh sách lớp & ảnh học sinh...'),
                      ],
                    ),
                  )
                : _errorMsg != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cloud_off_rounded,
                                size: 42,
                                color: Color(0xFFF59E0B),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _errorMsg!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 14),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    onPressed: _initLoad,
                                    icon: const Icon(Icons.refresh_rounded,
                                        size: 18),
                                    label: const Text('Thử lại'),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: widget.onOpenVnEduWeb,
                                    child: const Text('Mở tab vnEdu'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              _students.isEmpty
                                  ? 'Chưa có học sinh nào trong lớp này.'
                                  : 'Không tìm thấy học sinh khớp bộ lọc.',
                              style: TextStyle(
                                color:
                                    isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          )
                        : _gridView
                            ? _buildPhotoGrid(filtered, isDark, cardBg, borderCol)
                            : _buildStudentList(
                                filtered,
                                isDark,
                                cardBg,
                                borderCol,
                              ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiChip({
    required String label,
    required String value,
    required Color color,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            color: color.withOpacity(active ? 0.22 : 0.09),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: color.withOpacity(active ? 0.85 : 0.30),
              width: active ? 1.4 : 1,
            ),
          ),
          child: Column(
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatar(_HsStudentItem s, {double width = 50, double height = 66}) {
    final cached = _photoCache[s.id];
    final diskFile = (cached == null && s.hasPhoto)
        ? StudentAvatarCache.instance
            .getCachedFile(s.hoTen, _currentClass?.ten ?? '')
        : null;
    final uploading = _uploadingIds.contains(s.id);
    return Stack(
      children: [
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: s.hasPhoto
                ? const Color(0xFF1E3A8A).withOpacity(0.25)
                : const Color(0xFF334155).withOpacity(0.35),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: s.hasPhoto
                  ? const Color(0xFF10B981).withOpacity(0.65)
                  : const Color(0xFFF59E0B).withOpacity(0.65),
              width: 1.2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: cached != null
              ? Image.memory(
                  cached,
                  fit: BoxFit.cover,
                  cacheWidth: 160,
                  gaplessPlayback: true,
                )
              : (diskFile != null
                  ? Image.file(
                      diskFile,
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      gaplessPlayback: true,
                    )
                  : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      s.hasPhoto
                          ? Icons.person_rounded
                          : Icons.add_a_photo_rounded,
                      size: width * 0.42,
                      color: s.hasPhoto
                          ? const Color(0xFF38BDF8)
                          : const Color(0xFFF59E0B),
                    ),
                    if (!s.hasPhoto)
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Text(
                          'Chưa ảnh',
                          style: TextStyle(
                            fontSize: 8.5,
                            color: Color(0xFFF59E0B),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                )),
        ),
        if (uploading)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildStudentList(
    List<_HsStudentItem> items,
    bool isDark,
    Color cardBg,
    Color borderCol,
  ) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        final s = items[i];
        return Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderCol),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openEditStudentSheet(s),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => _showPhotoPickerSheet(s),
                    child: _buildAvatar(s),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0284C7).withOpacity(0.18),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '#${s.stt}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF38BDF8),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                s.hoTen,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${s.ngaySinh} • ${s.isNam ? "Nam" : "Nữ"}${s.danToc.isNotEmpty ? " • ${s.danToc}" : ""}${s.isBanTru ? " • Bán trú" : ""}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white70 : Colors.black54,
                          ),
                        ),
                        if (s.sllMobile.isNotEmpty || s.maDinhDanh.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              [
                                if (s.sllMobile.isNotEmpty) 'SĐT: ${s.sllMobile}',
                                if (s.maDinhDanh.isNotEmpty)
                                  'CCCD: ${s.maDinhDanh}',
                              ].join('  •  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? Colors.white54 : Colors.black45,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: _uploadingIds.contains(s.id)
                            ? null
                            : () => _quickPhotoAction(s, 'camera'),
                        tooltip: 'Chụp ảnh thẻ AI',
                        icon: const Icon(
                          Icons.camera_alt_rounded,
                          color: Color(0xFF0EA5E9),
                          size: 21,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        onPressed: _uploadingIds.contains(s.id)
                            ? null
                            : () => _quickPhotoAction(s, 'gallery'),
                        tooltip: 'Chọn ảnh từ máy',
                        icon: const Icon(
                          Icons.photo_library_rounded,
                          color: Color(0xFF10B981),
                          size: 20,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPhotoGrid(
    List<_HsStudentItem> items,
    bool isDark,
    Color cardBg,
    Color borderCol,
  ) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.64,
      ),
      itemCount: items.length,
      itemBuilder: (ctx, i) {
        final s = items[i];
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _showPhotoPickerSheet(s),
          onLongPress: () => _openEditStudentSheet(s),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) => _buildAvatar(
                      s,
                      width: box.maxWidth,
                      height: box.maxHeight,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${s.stt}. ${s.hoTen}',
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StudentEditSheet extends StatefulWidget {
  final _HsStudentItem student;
  final String className;
  final Uint8List? initialPhotoBytes;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final void Function(Uint8List? bytes) onPhotoUpdated;

  const _StudentEditSheet({
    required this.student,
    required this.className,
    required this.initialPhotoBytes,
    required this.onBridgeCall,
    required this.onPhotoUpdated,
  });

  @override
  State<_StudentEditSheet> createState() => _StudentEditSheetState();
}

class _StudentEditSheetState extends State<_StudentEditSheet> {
  bool _loadingExtra = true;
  bool _saving = false;
  bool _uploadingPhoto = false;

  Map<String, dynamic> _health = {};
  Map<String, dynamic> _catalogs = {};
  Uint8List? _photoBytes;
  String? _newUploadedImageId;

  // Controllers
  late final TextEditingController _hoTenCtrl;
  late final TextEditingController _ngaySinhCtrl;
  late final TextEditingController _cccdCtrl;
  late final TextEditingController _danTocCtrl;
  late final TextEditingController _tonGiaoCtrl;
  late final TextEditingController _sllMobileCtrl;
  late final TextEditingController _sllPhoneCtrl;
  late final TextEditingController _sllEmailCtrl;
  late final TextEditingController _diaChiCtrl;
  late final TextEditingController _hoKhauCtrl;
  late final TextEditingController _noiSinhCtrl;
  late final TextEditingController _ghiChuCtrl;

  late final TextEditingController _tenChaCtrl;
  late final TextEditingController _namSinhChaCtrl;
  late final TextEditingController _ngheChaCtrl;
  late final TextEditingController _dtBoCtrl;
  late final TextEditingController _cccdBoCtrl;

  late final TextEditingController _tenMeCtrl;
  late final TextEditingController _namSinhMeCtrl;
  late final TextEditingController _ngheMeCtrl;
  late final TextEditingController _dtMeCtrl;
  late final TextEditingController _cccdMeCtrl;

  late final TextEditingController _chieuCaoCtrl;
  late final TextEditingController _canNangCtrl;

  String _gioiTinh = '1';
  String _loaiCuTru = '0';
  String _dienChinhSachId = '0';
  bool _doiVien = false;
  bool _doanVien = false;
  bool _mienHocPhi = false;
  bool _hoTroChiPhi = false;
  bool _capGao = false;
  bool _capTien = false;
  bool _banTruCddt = false;
  bool _bietBoi = false;
  bool _canNgheo = false;

  int _tabIdx = 0;

  String _rawStr(String k, [String fb = '']) {
    final v = widget.student.raw[k];
    if (v == null) return fb;
    final s = '$v'.trim();
    return s == '-1' ? '' : s;
  }

  bool _rawBool(String k) => _rawStr(k, '0') == '1';

  @override
  void initState() {
    super.initState();
    _photoBytes = widget.initialPhotoBytes;
    _hoTenCtrl = TextEditingController(text: widget.student.hoTen);
    _ngaySinhCtrl = TextEditingController(text: widget.student.ngaySinh);
    _cccdCtrl = TextEditingController(text: widget.student.maDinhDanh);
    _danTocCtrl = TextEditingController(text: widget.student.danToc);
    _tonGiaoCtrl = TextEditingController(text: _rawStr('ton_giao', 'Không'));
    _sllMobileCtrl = TextEditingController(text: widget.student.sllMobile);
    _sllPhoneCtrl = TextEditingController(text: _rawStr('sll_phone'));
    _sllEmailCtrl = TextEditingController(text: _rawStr('sll_email'));
    _diaChiCtrl = TextEditingController(text: widget.student.diaChi);
    _hoKhauCtrl = TextEditingController(text: _rawStr('ho_khau'));
    _noiSinhCtrl = TextEditingController(text: _rawStr('noi_sinh'));
    _ghiChuCtrl = TextEditingController(text: _rawStr('ghi_chu'));

    _tenChaCtrl = TextEditingController(text: _rawStr('ten_cha'));
    _namSinhChaCtrl = TextEditingController(text: _rawStr('nam_sinh_cha'));
    _ngheChaCtrl = TextEditingController(text: _rawStr('nghe_nghiep_cha'));
    _dtBoCtrl = TextEditingController(text: _rawStr('dt_bo'));
    _cccdBoCtrl = TextEditingController(text: _rawStr('cccd_bo'));

    _tenMeCtrl = TextEditingController(text: _rawStr('ten_me'));
    _namSinhMeCtrl = TextEditingController(text: _rawStr('nam_sinh_me'));
    _ngheMeCtrl = TextEditingController(text: _rawStr('nghe_nghiep_me'));
    _dtMeCtrl = TextEditingController(text: _rawStr('dt_me'));
    _cccdMeCtrl = TextEditingController(text: _rawStr('cccd_me'));

    _chieuCaoCtrl = TextEditingController();
    _canNangCtrl = TextEditingController();

    _gioiTinh = widget.student.gioiTinh == '0' ? '0' : '1';
    _loaiCuTru = _rawStr('loai_cu_tru', '0');
    _dienChinhSachId = _rawStr('dien_chinh_sach_id', '0');
    _doiVien = _rawBool('doi_vien');
    _doanVien = _rawBool('doan_vien');
    _mienHocPhi = _rawBool('mien_hoc_phi');
    _hoTroChiPhi = _rawBool('ho_tro_chi_phi_hoc_tap');
    _capGao = _rawBool('cap_gao');
    _capTien = _rawBool('cap_tien_hang_thang');
    _banTruCddt = _rawBool('huong_cddt_ban_tru');
    _bietBoi = _rawBool('hoc_sinh_biet_boi');
    _canNgheo = _rawBool('can_ngheo');

    _loadExtra();
  }

  @override
  void dispose() {
    _hoTenCtrl.dispose();
    _ngaySinhCtrl.dispose();
    _cccdCtrl.dispose();
    _danTocCtrl.dispose();
    _tonGiaoCtrl.dispose();
    _sllMobileCtrl.dispose();
    _sllPhoneCtrl.dispose();
    _sllEmailCtrl.dispose();
    _diaChiCtrl.dispose();
    _hoKhauCtrl.dispose();
    _noiSinhCtrl.dispose();
    _ghiChuCtrl.dispose();
    _tenChaCtrl.dispose();
    _namSinhChaCtrl.dispose();
    _ngheChaCtrl.dispose();
    _dtBoCtrl.dispose();
    _cccdBoCtrl.dispose();
    _tenMeCtrl.dispose();
    _namSinhMeCtrl.dispose();
    _ngheMeCtrl.dispose();
    _dtMeCtrl.dispose();
    _cccdMeCtrl.dispose();
    _chieuCaoCtrl.dispose();
    _canNangCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExtra() async {
    try {
      final res = await widget.onBridgeCall('MOBILE_HS_GET_EXTRA', {
        'hsId': widget.student.id,
        'fullPhotoUrl': widget.student.fullPhotoUrl,
        'thumbUrl': widget.student.thumbUrl,
      });
      if (!mounted) return;
      if (res['ok'] == true) {
        final h = res['health'] is Map
            ? Map<String, dynamic>.from(res['health'] as Map)
            : <String, dynamic>{};
        final c = res['catalogs'] is Map
            ? Map<String, dynamic>.from(res['catalogs'] as Map)
            : <String, dynamic>{};
        final dataUrl = '${res['photoDataUrl'] ?? ''}';
        Uint8List? bytes;
        if (dataUrl.isNotEmpty) {
          try {
            final clean =
                dataUrl.contains(',') ? dataUrl.split(',').last : dataUrl;
            bytes = base64Decode(clean.trim());
          } catch (_) {}
        }
        setState(() {
          _health = h;
          _catalogs = c;
          _chieuCaoCtrl.text = '${h['chieu_cao'] ?? ''}';
          _canNangCtrl.text = '${h['can_nang'] ?? ''}';
          if (bytes != null && bytes.isNotEmpty) {
            _photoBytes = bytes;
          }
          _loadingExtra = false;
        });
      } else {
        setState(() => _loadingExtra = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingExtra = false);
    }
  }

  Future<void> _pickOrCapturePhoto(String startMode) async {
    final studioRes =
        await BackgroundPermissionService.instance.openIdPhotoStudio(
      studentName: _hoTenCtrl.text.trim().isEmpty
          ? widget.student.hoTen
          : _hoTenCtrl.text.trim(),
      className: widget.className,
      startMode: startMode,
    );
    if (!mounted || studioRes == null) return;
    final b64 = '${studioRes['base64'] ?? ''}'.trim();
    if (b64.isEmpty) return;

    setState(() => _uploadingPhoto = true);
    try {
      final up = await widget.onBridgeCall('MOBILE_HS_UPLOAD_PHOTO', {
        'hsId': widget.student.id,
        'base64': b64,
      });
      if (!mounted) return;
      if (up['ok'] == true && '${up['file_id'] ?? ''}'.isNotEmpty) {
        final bytes = base64Decode(b64);
        widget.onPhotoUpdated(bytes);
        final targetName = _hoTenCtrl.text.trim().isEmpty
            ? widget.student.hoTen
            : _hoTenCtrl.text.trim();
        StudentAvatarCache.instance.saveAvatarBytes(
          hoTen: targetName,
          lop: widget.className,
          bytes: bytes,
        );
        FaceRecognitionService.instance.indexSingleFromBytesIfMissing(
          hoTen: targetName,
          lop: widget.className,
          photoBytes: bytes,
          forceReplace: true,
        );
        setState(() {
          _photoBytes = bytes;
          _newUploadedImageId = '${up['file_id']}';
          _uploadingPhoto = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã tải ảnh thẻ lên vnEdu! Bấm "Lưu lên vnEdu" để hoàn tất.'),
            backgroundColor: Color(0xFF0284C7),
          ),
        );
      } else {
        setState(() => _uploadingPhoto = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${up['error'] ?? 'Lỗi tải ảnh lên vnEdu.'}'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingPhoto = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi tải ảnh: $e')),
        );
      }
    }
  }

  Future<void> _saveStudent() async {
    if (_hoTenCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Họ tên học sinh không được để trống.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final edits = <String, dynamic>{
        'ho_ten': _hoTenCtrl.text.trim(),
        'ngay_sinh': _ngaySinhCtrl.text.trim(),
        'gioi_tinh': _gioiTinh,
        'ma_dinh_danh': _cccdCtrl.text.trim(),
        'dan_toc': _danTocCtrl.text.trim(),
        'dan_toc_tren_giay_ks': _danTocCtrl.text.trim(),
        'ton_giao': _tonGiaoCtrl.text.trim(),
        'sll_mobile': _sllMobileCtrl.text.trim(),
        'sll_phone': _sllPhoneCtrl.text.trim(),
        'sll_email': _sllEmailCtrl.text.trim(),
        'dia_chi': _diaChiCtrl.text.trim(),
        'ho_khau': _hoKhauCtrl.text.trim(),
        'noi_sinh': _noiSinhCtrl.text.trim(),
        'ghi_chu': _ghiChuCtrl.text.trim(),
        'loai_cu_tru': _loaiCuTru,
        'dien_chinh_sach_id': _dienChinhSachId,
        'ten_cha': _tenChaCtrl.text.trim(),
        'nam_sinh_cha': _namSinhChaCtrl.text.trim(),
        'nghe_nghiep_cha': _ngheChaCtrl.text.trim(),
        'dt_bo': _dtBoCtrl.text.trim(),
        'cccd_bo': _cccdBoCtrl.text.trim(),
        'ten_me': _tenMeCtrl.text.trim(),
        'nam_sinh_me': _namSinhMeCtrl.text.trim(),
        'nghe_nghiep_me': _ngheMeCtrl.text.trim(),
        'dt_me': _dtMeCtrl.text.trim(),
        'cccd_me': _cccdMeCtrl.text.trim(),
        'chieu_cao': _chieuCaoCtrl.text.trim(),
        'can_nang': _canNangCtrl.text.trim(),
        'doi_vien': _doiVien ? '1' : '0',
        'doan_vien': _doanVien ? '1' : '0',
        'mien_hoc_phi': _mienHocPhi ? '1' : '0',
        'ho_tro_chi_phi_hoc_tap': _hoTroChiPhi ? '1' : '0',
        'cap_gao': _capGao ? '1' : '0',
        'cap_tien_hang_thang': _capTien ? '1' : '0',
        'huong_cddt_ban_tru': _banTruCddt ? '1' : '0',
        'hoc_sinh_biet_boi': _bietBoi ? '1' : '0',
        'can_ngheo': _canNgheo ? '1' : '0',
      };

      final res = await widget.onBridgeCall('MOBILE_HS_SAVE_STUDENT', {
        'raw': widget.student.raw,
        'health': _health,
        'edits': edits,
        if (_newUploadedImageId != null) 'newImageId': _newUploadedImageId,
      });
      if (!mounted) return;
      if (res['ok'] == true) {
        Navigator.pop(context, true);
      } else {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${res['error'] ?? 'Lưu học sinh thất bại.'}'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi lưu học sinh: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bg = theme.scaffoldBackgroundColor;
    final cardBg = theme.cardTheme.color ?? cs.surface;

    return Container(
      height: MediaQuery.of(context).size.height * 0.92,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.student.hoTen,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Mã HS: ${widget.student.maHs}  •  Lớp ${widget.className}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),

          // Photo Banner
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 66,
                  height: 88,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E3A8A).withOpacity(0.25),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF38BDF8).withOpacity(0.55),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _uploadingPhoto
                      ? const Center(child: CircularProgressIndicator())
                      : (_photoBytes != null
                          ? Image.memory(_photoBytes!, fit: BoxFit.cover, cacheWidth: 320, gaplessPlayback: true)
                          : const Icon(
                              Icons.person_rounded,
                              size: 36,
                              color: Color(0xFF64748B),
                            )),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Ảnh thẻ học sinh (3×4)',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _uploadingPhoto
                                  ? null
                                  : () => _pickOrCapturePhoto('camera'),
                              icon: const Icon(Icons.camera_alt_rounded,
                                  size: 16),
                              label: const Text(
                                'Chụp AI',
                                style: TextStyle(fontSize: 12.5),
                              ),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _uploadingPhoto
                                  ? null
                                  : () => _pickOrCapturePhoto('gallery'),
                              icon: const Icon(Icons.photo_library_rounded,
                                  size: 16),
                              label: const Text(
                                'Thư viện',
                                style: TextStyle(fontSize: 12.5),
                              ),
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Section Tabs
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                _tabPill(0, 'Cơ bản'),
                const SizedBox(width: 6),
                _tabPill(1, 'Liên hệ & Địa chỉ'),
                const SizedBox(width: 6),
                _tabPill(2, 'Gia đình'),
                const SizedBox(width: 6),
                _tabPill(3, 'Chính sách & SK'),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Form content
          Expanded(
            child: _loadingExtra
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    child: _buildTabContent(),
                  ),
          ),

          // Bottom Save Bar
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: cardBg,
                border: Border(
                  top: BorderSide(
                    color: isDark ? Colors.white12 : Colors.black12,
                  ),
                ),
              ),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.pop(context, false),
                    child: const Text('Hủy'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _saveStudent,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.save_rounded, size: 19),
                      label: Text(_saving ? 'Đang lưu...' : 'Lưu lên vnEdu'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabPill(int idx, String label) {
    final active = _tabIdx == idx;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      selected: active,
      onSelected: (_) => setState(() => _tabIdx = idx),
    );
  }

  Widget _field(
    String label,
    TextEditingController ctrl, {
    TextInputType? keyboardType,
    int maxLines = 1,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: TextField(
        controller: ctrl,
        keyboardType: keyboardType,
        maxLines: maxLines,
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
        ),
      ),
    );
  }

  Widget _buildTabContent() {
    if (_tabIdx == 0) {
      return Column(
        children: [
          _field('Họ và tên', _hoTenCtrl),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Ngày sinh (DD/MM/YYYY)',
                  _ngaySinhCtrl,
                  hint: '16/01/2013',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 11),
                  child: DropdownButtonFormField<String>(
                    value: _gioiTinh,
                    decoration: InputDecoration(
                      labelText: 'Giới tính',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(value: '1', child: Text('Nam')),
                      DropdownMenuItem(value: '0', child: Text('Nữ')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _gioiTinh = v);
                    },
                  ),
                ),
              ),
            ],
          ),
          _field(
            'Mã định danh / CCCD',
            _cccdCtrl,
            keyboardType: TextInputType.number,
          ),
          Row(
            children: [
              Expanded(child: _field('Dân tộc', _danTocCtrl)),
              const SizedBox(width: 10),
              Expanded(child: _field('Tôn giáo', _tonGiaoCtrl)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 11),
            child: DropdownButtonFormField<String>(
              value: ['0', '1', '2'].contains(_loaiCuTru) ? _loaiCuTru : '0',
              decoration: InputDecoration(
                labelText: 'Loại cư trú',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              items: const [
                DropdownMenuItem(value: '0', child: Text('Ngoại trú / Khác')),
                DropdownMenuItem(value: '1', child: Text('Bán trú')),
                DropdownMenuItem(value: '2', child: Text('Nội trú')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _loaiCuTru = v);
              },
            ),
          ),
          if (widget.student.moetId.isNotEmpty)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Mã định danh Bộ GD (MOET ID)',
                  style: TextStyle(fontSize: 12)),
              subtitle: Text(widget.student.moetId,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: IconButton(
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () {
                  Clipboard.setData(
                      ClipboardData(text: widget.student.moetId));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Đã sao chép MOET ID')),
                  );
                },
              ),
            ),
        ],
      );
    }

    if (_tabIdx == 1) {
      return Column(
        children: [
          _field(
            'SĐT Sổ liên lạc (chính)',
            _sllMobileCtrl,
            keyboardType: TextInputType.phone,
          ),
          _field(
            'SĐT liên hệ khác',
            _sllPhoneCtrl,
            keyboardType: TextInputType.phone,
          ),
          _field('Email SLL', _sllEmailCtrl,
              keyboardType: TextInputType.emailAddress),
          _field('Địa chỉ hiện nay (Bản/Thôn/Tổ)', _diaChiCtrl),
          _field('Hộ khẩu thường trú', _hoKhauCtrl),
          _field('Nơi sinh', _noiSinhCtrl, maxLines: 2),
          _field('Ghi chú học sinh', _ghiChuCtrl, maxLines: 2),
        ],
      );
    }

    if (_tabIdx == 2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Thông tin Cha',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF38BDF8),
              ),
            ),
          ),
          _field('Họ tên Cha', _tenChaCtrl),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Năm sinh Cha',
                  _namSinhChaCtrl,
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: _field('Nghề nghiệp Cha', _ngheChaCtrl)),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: _field(
                  'SĐT Cha',
                  _dtBoCtrl,
                  keyboardType: TextInputType.phone,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  'CCCD Cha',
                  _cccdBoCtrl,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Thông tin Mẹ',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFFEC4899),
              ),
            ),
          ),
          _field('Họ tên Mẹ', _tenMeCtrl),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Năm sinh Mẹ',
                  _namSinhMeCtrl,
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: _field('Nghề nghiệp Mẹ', _ngheMeCtrl)),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: _field(
                  'SĐT Mẹ',
                  _dtMeCtrl,
                  keyboardType: TextInputType.phone,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  'CCCD Mẹ',
                  _cccdMeCtrl,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
        ],
      );
    }

    // Tab 3: Chính sách & Sức khỏe
    final dcsRaw = (_catalogs['dienChinhSach'] as List?) ?? [];
    final dcsItems = <DropdownMenuItem<String>>[];
    final dcsIds = <String>{};
    for (final it in dcsRaw) {
      if (it is Map) {
        final id = '${it['id'] ?? ''}';
        final ten = '${it['ten'] ?? ''}';
        if (id.isNotEmpty && !dcsIds.contains(id)) {
          dcsIds.add(id);
          dcsItems.add(
            DropdownMenuItem(
              value: id,
              child: Text(ten, overflow: TextOverflow.ellipsis),
            ),
          );
        }
      }
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _field(
                'Chiều cao (cm)',
                _chieuCaoCtrl,
                keyboardType: TextInputType.number,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _field(
                'Cân nặng (kg)',
                _canNangCtrl,
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        if (dcsItems.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 11),
            child: DropdownButtonFormField<String>(
              value: dcsIds.contains(_dienChinhSachId)
                  ? _dienChinhSachId
                  : dcsItems.first.value,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Diện chính sách',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              items: dcsItems,
              onChanged: (v) {
                if (v != null) setState(() => _dienChinhSachId = v);
              },
            ),
          ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Đội viên'),
          value: _doiVien,
          onChanged: (v) => setState(() => _doiVien = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Đoàn viên'),
          value: _doanVien,
          onChanged: (v) => setState(() => _doanVien = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Miễn học phí'),
          value: _mienHocPhi,
          onChanged: (v) => setState(() => _mienHocPhi = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Hỗ trợ chi phí học tập'),
          value: _hoTroChiPhi,
          onChanged: (v) => setState(() => _hoTroChiPhi = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Cấp gạo'),
          value: _capGao,
          onChanged: (v) => setState(() => _capGao = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Cấp tiền hàng tháng'),
          value: _capTien,
          onChanged: (v) => setState(() => _capTien = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Hưởng chế độ dân tộc bán trú'),
          value: _banTruCddt,
          onChanged: (v) => setState(() => _banTruCddt = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Hộ cận nghèo'),
          value: _canNgheo,
          onChanged: (v) => setState(() => _canNgheo = v),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Học sinh biết bơi'),
          value: _bietBoi,
          onChanged: (v) => setState(() => _bietBoi = v),
        ),
      ],
    );
  }
}
