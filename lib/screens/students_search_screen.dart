import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/background_permission_service.dart';
import '../services/face_recognition_service.dart';
import '../services/offline_cache_service.dart';

class StudentsSearchScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final Future<void> Function() onSyncStudents;
  final Future<Map<String, dynamic>> Function(String pattern, {String? lop})
      onSearchOnline;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
      onGetDetailOnline;

  const StudentsSearchScreen({
    super.key,
    required this.data,
    required this.onSyncStudents,
    required this.onSearchOnline,
    required this.onGetDetailOnline,
  });

  @override
  State<StudentsSearchScreen> createState() => _StudentsSearchScreenState();
}

class _StudentsSearchScreenState extends State<StudentsSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedClass = 'ALL';
  String _query = '';
  bool _searchingOnline = false;
  List<Map<String, dynamic>> _onlineResults = [];
  bool _showingOnline = false;
  int _indexedFaceCount = 0;

  @override
  void initState() {
    super.initState();
    _refreshFaceCount();
  }

  Future<void> _refreshFaceCount() async {
    final map = await FaceRecognitionService.instance.loadAll();
    if (mounted) {
      setState(() => _indexedFaceCount = map.length);
    }
  }

  Future<void> _launchLiveFaceScan({String startMode = 'camera'}) async {
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Tính năng quét khuôn mặt trực tiếp hiện hỗ trợ trên thiết bị Android.'),
        ),
      );
      return;
    }
    final stored = await FaceRecognitionService.instance.loadAll();
    if (!mounted) return;
    setState(() => _indexedFaceCount = stored.length);
    if (stored.isEmpty) {
      await _openFaceIndexSheet(autoScanHint: true);
      return;
    }
    final storePath = await FaceRecognitionService.instance.getStoreFilePath();
    final filterClass = _selectedClass == 'ALL' ? '' : _selectedClass;
    // Kiểm tra xem lớp đang lọc có ảnh nào không; nếu chưa có thì quét toàn bộ ảnh đã lưu
    final hasInFilter = filterClass.isEmpty ||
        stored.values.any(
            (e) => e.lop.trim().toLowerCase() == filterClass.toLowerCase());
    final matched = await BackgroundPermissionService.instance.openLiveFaceScanner(
      studentsFilePath: storePath,
      classFilter: hasInFilter ? filterClass : '',
      startMode: startMode,
    );
    if (!mounted || matched == null) return;
    final hoTen = (matched['hoTen'] ?? '').toString().trim();
    final lop = (matched['lop'] ?? '').toString().trim();
    if (hoTen.isEmpty) return;
    await _openStudentProfileSheet(hoTen: hoTen, lop: lop);
  }

  Future<void> _openFaceIndexSheet({bool autoScanHint = false}) async {
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Tính năng nhận diện khuôn mặt hiện hỗ trợ trên thiết bị Android.'),
        ),
      );
      return;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shouldLaunchScan = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return _FaceIndexSheet(
          allStudents: widget.data.students,
          initialClass: _selectedClass,
          autoScanHint: autoScanHint,
          onSyncStudentsList: widget.onSyncStudents,
          onSearchOnline: widget.onSearchOnline,
          onGetDetailOnline: widget.onGetDetailOnline,
          onCountChanged: (count) {
            if (mounted) setState(() => _indexedFaceCount = count);
          },
        );
      },
    );
    await _refreshFaceCount();
    if (shouldLaunchScan == true && mounted) {
      await _launchLiveFaceScan();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runOnlineSearch() async {
    final q = _searchCtrl.text.trim();
    if (q.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập ít nhất 2 ký tự để tìm trên vnEdu')),
      );
      return;
    }
    setState(() {
      _searchingOnline = true;
      _showingOnline = true;
    });
    final res = await widget.onSearchOnline(q);
    if (!mounted) return;
    setState(() {
      _searchingOnline = false;
      final items = res['items'];
      _onlineResults = items is List
          ? items
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
          : [];
    });
    if (res['ok'] != true && res['error'] != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['error'].toString())),
      );
    }
  }

  String _pickField(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null && v.toString().trim().isNotEmpty && v.toString() != 'null') {
        return v.toString().trim();
      }
    }
    return '';
  }

  Future<void> _openStudentProfileSheet({
    required String hoTen,
    required String lop,
    Map<String, dynamic>? rawOnlineItem,
  }) async {
    Map<String, dynamic>? item = rawOnlineItem;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return _StudentProfileSheet(
          hoTen: hoTen,
          lop: lop,
          initialItem: item,
          onSearchByName: widget.onSearchOnline,
          onFetchDetail: widget.onGetDetailOnline,
          pickField: _pickField,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final classes = widget.data.students.map((s) => s.lop).toSet().toList()
      ..sort();

    final normQuery = OfflineCacheService.normalizeVn(_query);
    final offlineResults = widget.data.students.where((s) {
      if (_selectedClass != 'ALL' && s.lop != _selectedClass) return false;
      if (normQuery.isEmpty) return true;
      final normName = OfflineCacheService.normalizeVn(s.hoTen);
      final normClass = OfflineCacheService.normalizeVn(s.lop);
      return normName.contains(normQuery) || normClass.contains(normQuery);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _runOnlineSearch(),
                  onChanged: (v) {
                    setState(() {
                      _query = v;
                      if (v.trim().isEmpty) _showingOnline = false;
                    });
                  },
                  decoration: InputDecoration(
                    hintText: 'Tìm tên học sinh hoặc lớp...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {
                                _query = '';
                                _showingOnline = false;
                                _onlineResults = [];
                              });
                            },
                          )
                        : null,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _searchingOnline ? null : _runOnlineSearch,
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                child: _searchingOnline
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Tìm vnEdu'),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: 'Đồng bộ DS học sinh offline',
                onPressed: widget.onSyncStudents,
                icon: const Icon(Icons.sync_rounded),
              ),
            ],
          ),
        ),

        if (Platform.isAndroid)
          ValueListenableBuilder<FaceBgSyncState>(
            valueListenable: FaceRecognitionService.instance.bgSyncNotifier,
            builder: (ctx, bgState, _) {
              final count = bgState.indexedCount > 0
                  ? bgState.indexedCount
                  : _indexedFaceCount;
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () =>
                            _launchLiveFaceScan(startMode: 'camera'),
                        icon: const Icon(
                            Icons.face_retouching_natural_rounded,
                            size: 18),
                        label: const Text(
                          'Nhận diện học sinh',
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _openFaceIndexSheet(),
                      icon: bgState.isRunning
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded, size: 16),
                      label: Text(
                        bgState.isRunning
                            ? 'Ngầm ${bgState.done}/${bgState.total}'
                            : '$count ảnh',
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 9),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

        if (_showingOnline)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              children: [
                Text(
                  'Kết quả từ vnEdu (${_onlineResults.length})',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF7DD3FC)
                          : const Color(0xFF0068B7)),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _showingOnline = false),
                  child: const Text('Xem DS offline'),
                ),
              ],
            ),
          )
        else if (classes.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: _selectedClass == 'ALL',
                    label: Text('Tất cả (${widget.data.students.length})'),
                    onSelected: (_) => setState(() => _selectedClass = 'ALL'),
                  ),
                ),
                ...classes.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      selected: _selectedClass == c,
                      label: Text(c),
                      onSelected: (_) => setState(() => _selectedClass = c),
                    ),
                  ),
                ),
              ],
            ),
          ),

        Expanded(
          child: _showingOnline
              ? (_searchingOnline
                  ? const Center(child: CircularProgressIndicator())
                  : _onlineResults.isEmpty
                      ? const Center(
                          child: Text('Không tìm thấy học sinh trên vnEdu.'),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                          itemCount: _onlineResults.length,
                          itemBuilder: (ctx, idx) {
                            final m = _onlineResults[idx];
                            final name = _pickField(
                                m, ['full_name', 'ho_ten', 'ten', 'name']);
                            final lop = _pickField(
                                m, ['ten_lop', 'lop', 'class_name', 'lop_hoc']);
                            final dob = _pickField(
                                m, ['ngay_sinh', 'birthday', 'dob']);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor:
                                      cs.primary.withValues(alpha: 0.1),
                                  foregroundColor: cs.primary,
                                  child: Text(
                                    lop.isNotEmpty ? lop : 'HS',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                                title: Text(
                                  name.isNotEmpty ? name : 'Học sinh',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  'Lớp ${lop.isNotEmpty ? lop : "—"}'
                                  '${dob.isNotEmpty ? " • NS: $dob" : ""}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: const Icon(
                                    Icons.badge_outlined,
                                    size: 20),
                                onTap: () => _openStudentProfileSheet(
                                  hoTen: name,
                                  lop: lop,
                                  rawOnlineItem: m,
                                ),
                              ),
                            );
                          },
                        ))
              : (widget.data.students.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Chưa có dữ liệu học sinh offline.\nBấm "Tìm vnEdu" để tra trực tiếp hoặc bấm Đồng bộ.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ),
                    )
                  : offlineResults.isEmpty
                      ? Center(
                          child: Text(
                            'Không tìm thấy học sinh phù hợp với "$_query".',
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                          itemCount: offlineResults.length,
                          itemBuilder: (ctx, idx) {
                            final st = offlineResults[idx];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                onTap: () => _openStudentProfileSheet(
                                  hoTen: st.hoTen,
                                  lop: st.lop,
                                ),
                                leading: CircleAvatar(
                                  backgroundColor:
                                      cs.primary.withValues(alpha: 0.1),
                                  foregroundColor: cs.primary,
                                  child: Text(
                                    st.lop,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  st.hoTen,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  'Lớp ${st.lop}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: IconButton(
                                  tooltip: 'Sao chép tên & lớp',
                                  icon:
                                      const Icon(Icons.copy_rounded, size: 18),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                          text: '${st.hoTen} (${st.lop})'),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            'Đã sao chép: ${st.hoTen} (${st.lop})'),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        )),
        ),
      ],
    );
  }
}

class _StudentProfileSheet extends StatefulWidget {
  final String hoTen;
  final String lop;
  final Map<String, dynamic>? initialItem;
  final Future<Map<String, dynamic>> Function(String pattern, {String? lop})
      onSearchByName;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
      onFetchDetail;
  final String Function(Map<String, dynamic> m, List<String> keys) pickField;

  const _StudentProfileSheet({
    required this.hoTen,
    required this.lop,
    required this.initialItem,
    required this.onSearchByName,
    required this.onFetchDetail,
    required this.pickField,
  });

  @override
  State<_StudentProfileSheet> createState() => _StudentProfileSheetState();
}

class _StudentProfileSheetState extends State<_StudentProfileSheet> {
  bool _loading = true;
  bool _loadingPhoto = true;
  String? _error;
  Map<String, dynamic> _info = {};
  Uint8List? _photoBytes;
  String _photoUrl = '';
  bool _photoLoadFailed = false;

  bool _isValidRemotePhotoUrl(String url) {
    final u = url.trim().toLowerCase();
    if (!u.startsWith('http://') && !u.startsWith('https://')) return false;
    const badTokens = [
      'no-avatar',
      'no_avatar',
      'noavatar',
      'no-image',
      'no_image',
      'noimage',
      'default-avatar',
      'default_avatar',
      'avatar-default',
      'avatar_default',
      'user-default',
      'blank.png',
      'empty.png',
    ];
    for (final tok in badTokens) {
      if (u.contains(tok)) return false;
    }
    return true;
  }

  bool get _hasRealPhoto =>
      !_photoLoadFailed &&
      !_loading &&
      !_loadingPhoto &&
      ((_photoBytes != null && _photoBytes!.length > 200) ||
          _isValidRemotePhotoUrl(_photoUrl));

  void _markPhotoFailed() {
    if (_photoLoadFailed || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_photoLoadFailed) {
        setState(() => _photoLoadFailed = true);
      }
    });
  }
  List<dynamic> _htrl = [];
  List<dynamic> _khenThuong = [];
  List<dynamic> _kyLuat = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialItem != null) {
      _info = Map<String, dynamic>.from(widget.initialItem!);
      _loading = false;
    }
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    Map<String, dynamic>? target = widget.initialItem;
    String? searchErr;
    if (target == null) {
      final sRes = await widget.onSearchByName(widget.hoTen, lop: widget.lop);
      if (sRes['ok'] == true && sRes['items'] is List) {
        final list = (sRes['items'] as List).whereType<Map>().toList();
        if (list.isNotEmpty) {
          final lopClean = widget.lop.trim().toLowerCase();
          final exact = list.where((e) =>
              (e['ten_lop'] ?? e['lop'] ?? '')
                  .toString()
                  .trim()
                  .toLowerCase() ==
              lopClean);
          target = Map<String, dynamic>.from(
              exact.isNotEmpty ? exact.first : list.first);
        } else {
          searchErr = 'Không tìm thấy hồ sơ "${widget.hoTen}" trên vnEdu.';
        }
      } else {
        searchErr = (sRes['error'] ??
                'Chưa kết nối được với vnEdu. Hãy kiểm tra đăng nhập ở tab vnEdu.')
            .toString();
      }
    }

    if (target == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingPhoto = false;
          _error = searchErr ?? 'Không tải được hồ sơ chi tiết từ vnEdu.';
        });
      }
      return;
    }

    // Hiện ngay toàn bộ thông tin cơ bản của học sinh trước, ảnh & HTRL tải nối tiếp phía sau
    if (mounted) {
      setState(() {
        _info = Map<String, dynamic>.from(target!);
        _loading = false;
        _loadingPhoto = true;
      });
    }

    final detailRes = await widget.onFetchDetail(target);
    if (!mounted) return;
    if (detailRes['ok'] == true) {
      Uint8List? decodedBytes;
      final rawDataUri = (detailRes['photoDataUri'] ?? '').toString().trim();
      if (rawDataUri.startsWith('data:image/') && rawDataUri.contains(',')) {
        try {
          decodedBytes = base64Decode(rawDataUri.split(',').last.trim());
        } catch (_) {}
      }
      final rawPhotoUrl = (detailRes['photoUrl'] ?? '').toString().trim();
      setState(() {
        _loading = false;
        _loadingPhoto = false;
        _photoLoadFailed = false;
        _photoBytes = (decodedBytes != null && decodedBytes.length > 200)
            ? decodedBytes
            : null;
        _photoUrl = _isValidRemotePhotoUrl(rawPhotoUrl) ? rawPhotoUrl : '';
        if (detailRes['info'] is Map) {
          _info = {
            ..._info,
            ...Map<String, dynamic>.from(detailRes['info'] as Map),
          };
        }
        _htrl = detailRes['htrl'] is List ? detailRes['htrl'] as List : [];
        _khenThuong = detailRes['khenThuong'] is List
            ? detailRes['khenThuong'] as List
            : [];
        _kyLuat =
            detailRes['kyLuat'] is List ? detailRes['kyLuat'] as List : [];
      });
    } else {
      setState(() {
        _loading = false;
        _loadingPhoto = false;
        if (_info.isEmpty) {
          _error = (detailRes['error'] ?? 'Không tải được chi tiết').toString();
        }
      });
    }
  }

  String _formatGender(String raw) {
    final g = raw.trim().toLowerCase();
    if (g == '1' || g == 'nam' || g == 'male') return 'Nam';
    if (g == '0' || g == 'nu' || g == 'nữ' || g == 'female') return 'Nữ';
    return raw;
  }

  String _summarizeRecord(dynamic rec) {
    if (rec is! Map) return rec.toString();
    final m = Map<String, dynamic>.from(rec);
    final parts = <String>[];
    for (final k in [
      'nam_hoc',
      'ten_lop',
      'lop',
      'hoc_luc',
      'hanh_kiem',
      'xep_loai',
      'danh_hieu',
      'noi_dung',
      'hinh_thuc',
      'ly_do',
      'ngay',
      'ghi_chu',
    ]) {
      final v = m[k]?.toString().trim() ?? '';
      if (v.isNotEmpty && v != 'null') parts.add(v);
    }
    return parts.isNotEmpty ? parts.join(' • ') : m.values.where((v) => v != null && v.toString().trim().isNotEmpty).take(3).join(' • ');
  }

  static const Map<String, String> _vnFieldLabels = {
    'ma_hoc_sinh': 'Mã học sinh',
    'ma_hs': 'Mã học sinh',
    'student_code': 'Mã học sinh',
    'ma_dinh_danh': 'Mã định danh',
    'so_dinh_danh': 'Số định danh',
    'so_dinh_danh_ca_nhan': 'Số định danh cá nhân',
    'so_cmnd': 'CCCD / CMND',
    'cmnd': 'CCCD / CMND',
    'cccd': 'CCCD / CMND',
    'ngay_cap_cmnd': 'Ngày cấp CCCD',
    'noi_cap_cmnd': 'Nơi cấp CCCD',
    'so_so_dang_bo': 'Số sổ đăng bộ',
    'so_dang_bo': 'Số sổ đăng bộ',
    'ngay_sinh': 'Ngày sinh',
    'gioi_tinh': 'Giới tính',
    'ten_gioi_tinh': 'Giới tính',
    'dan_toc': 'Dân tộc',
    'ten_dan_toc': 'Dân tộc',
    'ton_giao': 'Tôn giáo',
    'ten_ton_giao': 'Tôn giáo',
    'quoc_tich': 'Quốc tịch',
    'ten_quoc_tich': 'Quốc tịch',
    'noi_sinh': 'Nơi sinh',
    'ten_noi_sinh': 'Nơi sinh',
    'que_quan': 'Quê quán',
    'nguyen_quan': 'Nguyên quán',
    'dia_chi': 'Địa chỉ',
    'cho_o_hien_nay': 'Chỗ ở hiện nay',
    'cho_o_hien_tai': 'Chỗ ở hiện tại',
    'ho_khau': 'Hộ khẩu thường trú',
    'ho_khau_thuong_tru': 'Hộ khẩu thường trú',
    'tinh_thuong_tru': 'Tỉnh/TP thường trú',
    'huyen_thuong_tru': 'Quận/Huyện thường trú',
    'xa_thuong_tru': 'Xã/Phường thường trú',
    'thon_xom': 'Thôn / Bản / Xóm',
    'dien_thoai': 'Điện thoại',
    'so_dien_thoai': 'Số điện thoại',
    'so_dien_thoai_lien_he': 'SĐT liên hệ',
    'sdt': 'Số điện thoại',
    'mobile': 'Di động',
    'email': 'Email',
    'ho_ten_bo': 'Họ tên bố',
    'ho_ten_cha': 'Họ tên cha',
    'nam_sinh_bo': 'Năm sinh bố',
    'ngay_sinh_bo': 'Ngày sinh bố',
    'nghe_nghiep_bo': 'Nghề nghiệp bố',
    'dien_thoai_bo': 'SĐT bố',
    'sdt_bo': 'SĐT bố',
    'phone_bo': 'SĐT bố',
    'ho_ten_me': 'Họ tên mẹ',
    'nam_sinh_me': 'Năm sinh mẹ',
    'ngay_sinh_me': 'Ngày sinh mẹ',
    'nghe_nghiep_me': 'Nghề nghiệp mẹ',
    'dien_thoai_me': 'SĐT mẹ',
    'sdt_me': 'SĐT mẹ',
    'phone_me': 'SĐT mẹ',
    'nguoi_giam_ho': 'Người giám hộ',
    'ho_ten_ngh': 'Người giám hộ',
    'nghe_nghiep_ngh': 'Nghề nghiệp người giám hộ',
    'dien_thoai_ngh': 'SĐT người giám hộ',
    'sdt_ngh': 'SĐT người giám hộ',
    'trang_thai': 'Trạng thái',
    'ten_trang_thai': 'Trạng thái',
    'doi_tuong_chinh_sach': 'Đối tượng chính sách',
    'dien_chinh_sach': 'Diện chính sách',
    'khu_vuc': 'Khu vực',
    'ho_ngheo': 'Hộ nghèo',
    'can_ngheo': 'Hộ cận nghèo',
    'khuyet_tat': 'Khuyết tật',
    'loai_khuyet_tat': 'Loại khuyết tật',
    'ban_tru': 'Bán trú',
    'noi_tru': 'Nội trú',
    'doan_vien': 'Đoàn viên',
    'doi_vien': 'Đội viên',
    'ngay_vao_doan': 'Ngày vào Đoàn',
    'ngay_vao_doi': 'Ngày vào Đội',
    'nam_vao_truong': 'Năm vào trường',
    'ngay_vao_truong': 'Ngày vào trường',
    'truong_cu': 'Trường cũ',
    'lop_cu': 'Lớp cũ',
    'ghi_chu': 'Ghi chú',
    'nhom_mau': 'Nhóm máu',
    'chieu_cao': 'Chiều cao',
    'can_nang': 'Cân nặng',
    'so_bhyt': 'Số thẻ BHYT',
    'ma_bhyt': 'Mã BHYT',
  };

  static const Set<String> _hiddenTechnicalKeys = {
    'anh',
    'anh_dai_dien',
    'avatar',
    'avatar_url',
    'photo',
    'photo_url',
    'photo_data_url',
    'image',
    'image_url',
    'img',
    'hinh_anh',
    'ho_ten',
    'full_name',
    'fullname',
    'ten_lop',
    'lop',
    'token',
    'my_token',
    'stt',
    'row_index',
  };

  String _formatDynamicLabel(String key) {
    final lower = key.trim().toLowerCase();
    if (_vnFieldLabels.containsKey(lower)) return _vnFieldLabels[lower]!;
    final words = lower
        .replaceAll(RegExp(r'^ten_'), '')
        .split(RegExp(r'[_\s]+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .toList();
    return words.isEmpty ? key : words.join(' ');
  }

  bool _isCopyableKey(String key) {
    final l = key.toLowerCase();
    return l.contains('dien_thoai') ||
        l.contains('sdt') ||
        l.contains('phone') ||
        l.contains('mobile') ||
        l.contains('cmnd') ||
        l.contains('cccd') ||
        l.contains('dinh_danh') ||
        l.contains('ma_hoc_sinh') ||
        l.contains('ma_hs') ||
        l.contains('bhyt') ||
        l.contains('email');
  }

  String _formatDynamicValue(String key, dynamic raw) {
    if (raw == null) return '';
    if (raw is bool) return raw ? 'Có' : 'Không';
    if (raw is Map || raw is List) return '';
    final str = raw.toString().trim();
    if (str.isEmpty || str == 'null' || str == 'undefined') return '';
    if (str.startsWith('data:image/') || str.length > 350) return '';
    final l = key.toLowerCase();
    if (l == 'gioi_tinh' || l == 'sex' || l == 'gender') {
      return _formatGender(str);
    }
    return str;
  }

  List<Widget> _buildAllInfoRows({
    required String dob,
    required String gender,
    required String ethnic,
    required String phone,
    required String address,
    required String father,
    required String mother,
  }) {
    final rows = <Widget>[];
    final shownKeys = <String>{};
    final shownLabelVal = <String>{};

    void addRow(String label, String value, {bool copyable = false, List<String> keys = const []}) {
      for (final k in keys) {
        shownKeys.add(k.toLowerCase());
      }
      final v = value.trim();
      if (v.isEmpty) return;
      final sig = '${label.toLowerCase()}::$v';
      if (shownLabelVal.contains(sig)) return;
      shownLabelVal.add(sig);
      rows.add(_InfoRow(label: label, value: v, copyable: copyable));
    }

    // Các trường chính ưu tiên hiển thị đầu tiên
    addRow(
      'Mã học sinh',
      widget.pickField(_info, ['ma_hoc_sinh', 'ma_hs', 'student_code']),
      copyable: true,
      keys: ['ma_hoc_sinh', 'ma_hs', 'student_code'],
    );
    addRow(
      'CCCD / Số định danh',
      widget.pickField(_info, ['so_dinh_danh_ca_nhan', 'so_dinh_danh', 'cccd', 'so_cmnd', 'cmnd', 'ma_dinh_danh']),
      copyable: true,
      keys: ['so_dinh_danh_ca_nhan', 'so_dinh_danh', 'cccd', 'so_cmnd', 'cmnd', 'ma_dinh_danh'],
    );
    addRow('Ngày sinh', dob, keys: ['ngay_sinh', 'birthday', 'dob']);
    addRow('Giới tính', gender, keys: ['gioi_tinh', 'ten_gioi_tinh', 'sex', 'gender']);
    addRow('Dân tộc', ethnic, keys: ['dan_toc', 'ten_dan_toc']);
    addRow('Điện thoại', phone, copyable: true, keys: [
      'dien_thoai', 'sdt', 'mobile', 'so_dien_thoai', 'so_dien_thoai_lien_he',
    ]);
    addRow('Địa chỉ', address, keys: ['dia_chi', 'cho_o_hien_nay', 'cho_o_hien_tai']);
    addRow('Họ tên bố', father, keys: ['ho_ten_bo', 'ho_ten_cha', 'ten_bo']);
    addRow('SĐT bố', widget.pickField(_info, ['dien_thoai_bo', 'sdt_bo', 'phone_bo']),
        copyable: true, keys: ['dien_thoai_bo', 'sdt_bo', 'phone_bo']);
    addRow('Họ tên mẹ', mother, keys: ['ho_ten_me', 'ten_me']);
    addRow('SĐT mẹ', widget.pickField(_info, ['dien_thoai_me', 'sdt_me', 'phone_me']),
        copyable: true, keys: ['dien_thoai_me', 'sdt_me', 'phone_me']);

    // Toàn bộ các trường thông tin còn lại từ vnEdu
    for (final entry in _info.entries) {
      final rawKey = entry.key.toString();
      final lowerKey = rawKey.trim().toLowerCase();
      if (lowerKey.isEmpty ||
          shownKeys.contains(lowerKey) ||
          _hiddenTechnicalKeys.contains(lowerKey)) {
        continue;
      }
      final val = _formatDynamicValue(lowerKey, entry.value);
      if (val.isEmpty) continue;
      final label = _formatDynamicLabel(rawKey);
      addRow(label, val, copyable: _isCopyableKey(lowerKey), keys: [lowerKey]);
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dob = widget.pickField(_info, ['ngay_sinh', 'birthday', 'dob']);
    final gender = _formatGender(
        widget.pickField(_info, ['gioi_tinh', 'ten_gioi_tinh', 'sex', 'gender']));
    final ethnic = widget.pickField(_info, ['dan_toc', 'ten_dan_toc']);
    final phone = widget.pickField(_info, [
      'dien_thoai',
      'sdt',
      'mobile',
      'so_dien_thoai',
      'so_dien_thoai_lien_he',
      'dien_thoai_bo',
      'sdt_bo',
      'phone_bo',
      'dien_thoai_me',
      'sdt_me',
      'phone_me',
    ]);
    final address = widget.pickField(_info,
        ['dia_chi', 'cho_o_hien_nay', 'cho_o_hien_tai', 'ho_khau', 'noi_sinh']);
    final father = widget.pickField(_info, ['ho_ten_bo', 'ho_ten_cha', 'ten_bo']);
    final mother = widget.pickField(_info, ['ho_ten_me', 'ten_me']);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: _hasRealPhoto
                      ? () {
                          showGeneralDialog(
                            context: context,
                            barrierDismissible: true,
                            barrierLabel: 'Đóng ảnh',
                            barrierColor: Colors.black,
                            pageBuilder: (dCtx, _, __) => Scaffold(
                              backgroundColor: Colors.black,
                              body: Stack(
                                fit: StackFit.expand,
                                children: [
                                  InteractiveViewer(
                                    minScale: 1.0,
                                    maxScale: 5.0,
                                    child: SizedBox.expand(
                                      child: _photoBytes != null
                                          ? Image.memory(
                                              _photoBytes!,
                                              fit: BoxFit.contain,
                                              width: double.infinity,
                                              height: double.infinity,
                                            )
                                          : Image.network(
                                              _photoUrl,
                                              fit: BoxFit.contain,
                                              width: double.infinity,
                                              height: double.infinity,
                                            ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: SafeArea(
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: CircleAvatar(
                                          backgroundColor: Colors.black54,
                                          radius: 22,
                                          child: IconButton(
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              color: Colors.white,
                                              size: 24,
                                            ),
                                            onPressed: () => Navigator.pop(dCtx),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                      : null,
                  child: Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: cs.primary.withValues(alpha: 0.25),
                        width: 1.2,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: (_loading || _loadingPhoto)
                        ? const Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : (_photoBytes != null && !_photoLoadFailed)
                            ? Image.memory(
                                _photoBytes!,
                                fit: BoxFit.cover,
                                width: 66,
                                height: 66,
                                errorBuilder: (_, __, ___) {
                                  _markPhotoFailed();
                                  return Icon(
                                    Icons.person_rounded,
                                    size: 34,
                                    color: cs.primary,
                                  );
                                },
                              )
                            : (_isValidRemotePhotoUrl(_photoUrl) && !_photoLoadFailed
                                ? Image.network(
                                    _photoUrl,
                                    fit: BoxFit.cover,
                                    width: 66,
                                    height: 66,
                                    errorBuilder: (_, __, ___) {
                                      _markPhotoFailed();
                                      return Icon(
                                        Icons.person_rounded,
                                        size: 34,
                                        color: cs.primary,
                                      );
                                    },
                                  )
                                : Icon(
                                    Icons.person_rounded,
                                    size: 34,
                                    color: cs.primary,
                                  )),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.hoTen,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Lớp ${widget.lop}',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      if (_hasRealPhoto)
                        Text(
                          'Chạm vào ảnh để phóng to',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Card(
                color: isDark ? const Color(0xFF431407) : const Color(0xFFFFF7ED),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: isDark
                          ? const Color(0xFFFDBA74)
                          : Colors.orange.shade900,
                    ),
                  ),
                ),
              )
            else ...[
              ..._buildAllInfoRows(
                dob: dob,
                gender: gender,
                ethnic: ethnic,
                phone: phone,
                address: address,
                father: father,
                mother: mother,
              ),
              if (_htrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Quá trình học tập (${_htrl.length})',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                ..._htrl.map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('• ${_summarizeRecord(e)}',
                          style: const TextStyle(fontSize: 12.5)),
                    )),
              ],
              if (_khenThuong.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Khen thưởng (${_khenThuong.length})',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.green.shade300 : Colors.green.shade700,
                  ),
                ),
                const SizedBox(height: 4),
                ..._khenThuong.map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('• ${_summarizeRecord(e)}',
                          style: const TextStyle(fontSize: 12.5)),
                    )),
              ],
              if (_kyLuat.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Kỷ luật (${_kyLuat.length})',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.red.shade300 : Colors.red.shade700,
                  ),
                ),
                const SizedBox(height: 4),
                ..._kyLuat.map((e) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('• ${_summarizeRecord(e)}',
                          style: const TextStyle(fontSize: 12.5)),
                    )),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool copyable;

  const _InfoRow({
    required this.label,
    required this.value,
    this.copyable = false,
  });

  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
          if (copyable)
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Đã sao chép: $value')),
                );
              },
              child: const Padding(
                padding: EdgeInsets.only(left: 8),
                child: Icon(Icons.copy_rounded, size: 16),
              ),
            ),
        ],
      ),
    );
  }
}


class _FaceIndexSheet extends StatefulWidget {
  final List<StudentEntry> allStudents;
  final String initialClass;
  final bool autoScanHint;
  final Future<void> Function() onSyncStudentsList;
  final Future<Map<String, dynamic>> Function(String pattern, {String? lop})
      onSearchOnline;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
      onGetDetailOnline;
  final void Function(int count) onCountChanged;

  const _FaceIndexSheet({
    required this.allStudents,
    required this.initialClass,
    required this.autoScanHint,
    required this.onSyncStudentsList,
    required this.onSearchOnline,
    required this.onGetDetailOnline,
    required this.onCountChanged,
  });

  @override
  State<_FaceIndexSheet> createState() => _FaceIndexSheetState();
}

class _FaceIndexSheetState extends State<_FaceIndexSheet> {
  String _targetClass = 'ALL';
  int _storedCount = 0;
  bool _autoSyncEnabled = true;
  bool _indexing = false;
  bool _cancelRequested = false;
  int _done = 0;
  int _total = 0;
  int _newlyIndexed = 0;
  String _currentName = '';
  String _statusMessage = '';

  @override
  void initState() {
    super.initState();
    _targetClass = widget.initialClass;
    _loadCount();
  }

  Future<void> _loadCount() async {
    final map = await FaceRecognitionService.instance.loadAll();
    final autoOn = await FaceRecognitionService.instance.isAutoSyncEnabled();
    if (!mounted) return;
    setState(() {
      _storedCount = map.length;
      _autoSyncEnabled = autoOn;
    });
    widget.onCountChanged(map.length);
  }

  Future<void> _startIndexing() async {
    final targets = widget.allStudents.where((s) {
      if (_targetClass == 'ALL') return true;
      return s.lop == _targetClass;
    }).toList();

    if (targets.isEmpty) {
      setState(() {
        _statusMessage =
            'Chưa có danh sách học sinh offline. Hãy bấm nút Đồng bộ (↻) trước.';
      });
      return;
    }

    setState(() {
      _indexing = true;
      _cancelRequested = false;
      _done = 0;
      _total = targets.length;
      _newlyIndexed = 0;
      _currentName = '';
      _statusMessage = 'Đang tải ảnh từ vnEdu và tạo dữ liệu nhận diện offline...';
    });

    final summary = await FaceRecognitionService.instance.indexStudents(
      students: targets,
      onSearchOnline: widget.onSearchOnline,
      onGetDetailOnline: widget.onGetDetailOnline,
      isCancelled: () => _cancelRequested || !mounted,
      onProgress: (done, total, newly, name) {
        if (!mounted) return;
        setState(() {
          _done = done;
          _total = total;
          _newlyIndexed = newly;
          _currentName = name;
        });
      },
    );

    if (!mounted) return;
    setState(() {
      _indexing = false;
      _storedCount = summary.totalStored;
      _statusMessage = summary.cancelled
          ? 'Đã dừng: thêm mới ${summary.newlyIndexed} ảnh (tổng đang lưu ${summary.totalStored} ảnh).'
          : 'Hoàn tất: thêm mới ${summary.newlyIndexed} ảnh, bỏ qua ${summary.skippedExisting} đã có, ${summary.noPhotoOrFace} HS chưa có ảnh rõ mặt.';
    });
    widget.onCountChanged(summary.totalStored);
  }

  Future<void> _clearAllFaces() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Xóa dữ liệu khuôn mặt?'),
        content: const Text(
            'Toàn bộ dữ liệu nhận diện khuôn mặt đã lưu offline trên máy sẽ bị xóa. Bạn có thể đồng bộ lại bất cứ lúc nào.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await FaceRecognitionService.instance.clearAll();
    await _loadCount();
    if (mounted) {
      setState(() {
        _statusMessage = 'Đã xóa toàn bộ dữ liệu khuôn mặt đã lưu.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final classes = widget.allStudents.map((s) => s.lop).toSet().toList()
      ..sort();
    if (_targetClass != 'ALL' && !classes.contains(_targetClass)) {
      _targetClass = 'ALL';
    }
    final targetCount = _targetClass == 'ALL'
        ? widget.allStudents.length
        : widget.allStudents.where((s) => s.lop == _targetClass).length;
    final pct = _total > 0 ? (_done / _total).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        14,
        18,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: cs.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.face_retouching_natural_rounded,
                  color: cs.primary, size: 24),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Nhận diện khuôn mặt học sinh (Offline)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: _indexing ? null : () => Navigator.pop(context, false),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            widget.autoScanHint && _storedCount == 0
                ? 'Cần đồng bộ ảnh học sinh từ vnEdu một lần để quét camera offline. Chọn 1 lớp để đồng bộ nhanh (~20 giây).'
                : 'Hướng camera vào học sinh để hiện tên & lớp ngay trên màn hình, chạm trực tiếp vào tên để mở hồ sơ cá nhân mà không cần chụp ảnh.',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(Icons.verified_user_outlined, color: cs.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Đã lưu offline: $_storedCount khuôn mặt học sinh',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                ),
                if (_storedCount > 0 && !_indexing)
                  TextButton(
                    onPressed: _clearAllFaces,
                    style: TextButton.styleFrom(
                      foregroundColor: cs.error,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Xóa'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: _autoSyncEnabled,
            title: const Text(
              'Tự động cập nhật dữ liệu ảnh ngầm',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Tự động tải ảnh học sinh còn thiếu ở chế độ nền sau mỗi lần đồng bộ vnEdu',
              style: TextStyle(fontSize: 12),
            ),
            onChanged: _indexing
                ? null
                : (v) async {
                    setState(() => _autoSyncEnabled = v);
                    await FaceRecognitionService.instance.setAutoSyncEnabled(v);
                    if (v && widget.allStudents.isNotEmpty) {
                      FaceRecognitionService.instance.startBackgroundAutoSync(
                        students: widget.allStudents,
                        onSearchOnline: widget.onSearchOnline,
                        onGetDetailOnline: widget.onGetDetailOnline,
                      );
                    }
                  },
          ),
          const SizedBox(height: 8),
          if (widget.allStudents.isEmpty)
            OutlinedButton.icon(
              onPressed: _indexing
                  ? null
                  : () async {
                      Navigator.pop(context, false);
                      await widget.onSyncStudentsList();
                    },
              icon: const Icon(Icons.sync_rounded),
              label: const Text('Đồng bộ danh sách học sinh trước'),
            )
          else ...[
            const Text(
              'Chọn lớp cần đồng bộ ảnh từ vnEdu:',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      selected: _targetClass == 'ALL',
                      label: Text('Tất cả (${widget.allStudents.length})'),
                      onSelected: _indexing
                          ? null
                          : (_) => setState(() => _targetClass = 'ALL'),
                    ),
                  ),
                  ...classes.map(
                    (c) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: _targetClass == c,
                        label: Text(c),
                        onSelected: _indexing
                            ? null
                            : (_) => setState(() => _targetClass = c),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_indexing) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: pct, minHeight: 8, borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 8),
            Text(
              'Đang xử lý $_done/$_total (${(pct * 100).round()}%) • Nhận mới: $_newlyIndexed',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            if (_currentName.isNotEmpty)
              Text(
                'Học sinh: $_currentName',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                overflow: TextOverflow.ellipsis,
              ),
          ],
          if (_statusMessage.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _statusMessage,
              style: TextStyle(
                fontSize: 12.5,
                color: cs.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _indexing
                    ? OutlinedButton.icon(
                        onPressed: () =>
                            setState(() => _cancelRequested = true),
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('Dừng đồng bộ'),
                      )
                    : OutlinedButton.icon(
                        onPressed: widget.allStudents.isEmpty
                            ? null
                            : _startIndexing,
                        icon: const Icon(Icons.download_for_offline_outlined),
                        label: Text(
                          _targetClass == 'ALL'
                              ? 'Đồng bộ ảnh ($targetCount HS)'
                              : 'Đồng bộ lớp $_targetClass ($targetCount)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ),
              if (_storedCount > 0 && !_indexing) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(context, true),
                    icon: const Icon(Icons.videocam_rounded),
                    label: const Text('Nhận diện học sinh'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
