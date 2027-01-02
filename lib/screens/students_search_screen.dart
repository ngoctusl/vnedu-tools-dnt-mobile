import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/background_permission_service.dart';
import '../services/face_recognition_service.dart';
import '../services/lesson_alarm_service.dart';
import '../services/offline_cache_service.dart';
import '../services/app_shared_data_store.dart';
import '../services/student_avatar_cache.dart';
import '../utils/input_sanitizer.dart';

class StudentsSearchScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final LessonBellSettings bellSettings;
  final Future<void> Function() onSyncStudents;
  final Future<Map<String, dynamic>> Function(String pattern, {String? lop})
      onSearchOnline;
  final Future<Map<String, dynamic>> Function(
    String pattern, {
    String? lop,
    String? searchField,
  })? onSearchOnlineScoped;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
      onGetDetailOnline;
  final Future<Map<String, dynamic>> Function()? onFetchTeacherPhotos;

  const StudentsSearchScreen({
    super.key,
    required this.data,
    this.bellSettings = const LessonBellSettings(),
    required this.onSyncStudents,
    required this.onSearchOnline,
    this.onSearchOnlineScoped,
    required this.onGetDetailOnline,
    this.onFetchTeacherPhotos,
  });

  @override
  State<StudentsSearchScreen> createState() => _StudentsSearchScreenState();
}

class _IndexedStudent {
  final StudentEntry student;
  final String normName;
  final String normClass;
  final String normAddress;
  final String normPhone;
  final String normDob;
  final String normParents;
  final String normCode;
  final String normEthnic;
  final String normGender;
  final String normBoarding;
  final String normSearchAll;
  final String key;

  const _IndexedStudent({
    required this.student,
    required this.normName,
    required this.normClass,
    required this.normAddress,
    required this.normPhone,
    required this.normDob,
    required this.normParents,
    required this.normCode,
    required this.normEthnic,
    required this.normGender,
    required this.normBoarding,
    required this.normSearchAll,
    required this.key,
  });

  bool matchesTokens(List<String> tokens, {String scope = 'all'}) {
    if (tokens.isEmpty) return true;
    switch (scope) {
      case 'name':
        return tokens.every((t) => normName.contains(t));
      case 'className':
        return tokens.every((t) => normClass.contains(t));
      case 'address':
        return tokens.every((t) => normAddress.contains(t));
      case 'phone':
        return tokens.every((t) => normPhone.contains(t));
      case 'dob':
        return tokens.every((t) => normDob.contains(t));
      case 'parents':
        return tokens.every((t) => normParents.contains(t));
      case 'code':
        return tokens.every((t) => normCode.contains(t));
      case 'ethnic':
        return tokens.every((t) => normEthnic.contains(t));
      case 'gender':
        return tokens.every((t) => normGender.contains(t));
      case 'boarding':
        if (tokens.any((t) => t == 'khong' || t == 'ngoai' || t == '0')) {
          return !student.isBoarding;
        }
        return student.isBoarding;
      case 'all':
      default:
        return tokens.every((t) => normSearchAll.contains(t));
    }
  }

  /// Trả về thông tin khớp (địa chỉ / SĐT / ngày sinh / phụ huynh / mã...) để hiện ngay dưới tên HS
  String matchedDetailHint(List<String> tokens, {String scope = 'all'}) {
    if (tokens.isEmpty) return '';
    if (scope == 'address') {
      return student.diaChi.isNotEmpty ? '📍 ${student.diaChi}' : '';
    }
    if (scope == 'phone') {
      return student.sdt.isNotEmpty ? '📞 ${student.sdt}' : '';
    }
    if (scope == 'dob') {
      return student.ngaySinh.isNotEmpty ? '🎂 ${student.ngaySinh}' : '';
    }
    if (scope == 'parents') {
      final pList = <String>[];
      if (student.hoTenBo.isNotEmpty) pList.add('Bố: ${student.hoTenBo}');
      if (student.hoTenMe.isNotEmpty) pList.add('Mẹ: ${student.hoTenMe}');
      if (student.nguoiGiamHo.isNotEmpty) {
        pList.add('GH: ${student.nguoiGiamHo}');
      }
      return pList.isNotEmpty ? '👨‍👩‍👧 ${pList.join(' • ')}' : '';
    }
    if (scope == 'code') {
      final codeStr = [
        if (student.maHs.isNotEmpty) 'Mã: ${student.maHs}',
        if (student.cccd.isNotEmpty) 'CCCD: ${student.cccd}',
      ].join(' • ');
      return codeStr.isNotEmpty ? '🪪 $codeStr' : '';
    }
    if (scope == 'ethnic') {
      return student.danToc.isNotEmpty ? 'Dân tộc: ${student.danToc}' : '';
    }
    if (scope == 'gender') {
      return student.gioiTinh;
    }
    if (scope == 'boarding') {
      return student.isBoarding ? 'Bán trú' : 'Ngoại trú';
    }
    final nonNameTokens = tokens
        .where((t) => !normName.contains(t) && !normClass.contains(t))
        .toList();
    if (nonNameTokens.isEmpty) return '';
    final parts = <String>[];
    if (student.diaChi.isNotEmpty &&
        nonNameTokens.any((t) => normAddress.contains(t))) {
      parts.add('📍 ${student.diaChi}');
    }
    if (student.sdt.isNotEmpty &&
        nonNameTokens.any((t) => normPhone.contains(t))) {
      parts.add('📞 ${student.sdt}');
    }
    if (student.ngaySinh.isNotEmpty &&
        nonNameTokens.any((t) => normDob.contains(t))) {
      parts.add('🎂 ${student.ngaySinh}');
    }
    if (nonNameTokens.any((t) => normParents.contains(t))) {
      final pList = <String>[];
      if (student.hoTenBo.isNotEmpty) pList.add('Bố: ${student.hoTenBo}');
      if (student.hoTenMe.isNotEmpty) pList.add('Mẹ: ${student.hoTenMe}');
      if (student.nguoiGiamHo.isNotEmpty) {
        pList.add('GH: ${student.nguoiGiamHo}');
      }
      if (pList.isNotEmpty) parts.add('👨‍👩‍👧 ${pList.join(' • ')}');
    }
    if (nonNameTokens.any((t) => normCode.contains(t))) {
      final codeStr = [
        if (student.maHs.isNotEmpty) 'Mã: ${student.maHs}',
        if (student.cccd.isNotEmpty) 'CCCD: ${student.cccd}',
      ].join(' • ');
      if (codeStr.isNotEmpty) parts.add('🪪 $codeStr');
    }
    if (student.danToc.isNotEmpty &&
        nonNameTokens.any((t) => normEthnic.contains(t))) {
      parts.add('Dân tộc: ${student.danToc}');
    }
    if (student.gioiTinh.isNotEmpty &&
        nonNameTokens.any((t) => normGender.contains(t))) {
      parts.add(student.gioiTinh);
    }
    if (student.isBoarding &&
        nonNameTokens.any((t) => normBoarding.contains(t))) {
      parts.add('Bán trú');
    }
    return parts.join(' • ');
  }
}

class _StudentsSearchScreenState extends State<StudentsSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  static const List<
      ({String id, String shortLabel, String label, IconData icon, String hint})>
      _searchScopes = [
    (
      id: 'all',
      shortLabel: 'Tất cả',
      label: 'Tất cả thông tin',
      icon: Icons.manage_search_rounded,
      hint: 'Tên, bản/địa chỉ, SĐT, ngày sinh...'
    ),
    (
      id: 'name',
      shortLabel: 'Họ tên',
      label: 'Họ và tên',
      icon: Icons.person_outline_rounded,
      hint: 'Nhập họ và tên học sinh...'
    ),
    (
      id: 'address',
      shortLabel: 'Địa chỉ',
      label: 'Địa chỉ / Bản',
      icon: Icons.location_on_outlined,
      hint: 'Nhập tên bản, thôn, xã, địa chỉ...'
    ),
    (
      id: 'phone',
      shortLabel: 'SĐT',
      label: 'Số điện thoại',
      icon: Icons.phone_outlined,
      hint: 'Nhập SĐT học sinh hoặc phụ huynh...'
    ),
    (
      id: 'dob',
      shortLabel: 'Ngày sinh',
      label: 'Ngày / Năm sinh',
      icon: Icons.cake_outlined,
      hint: 'Chọn năm sinh hoặc nhập dd/mm/yyyy...'
    ),
    (
      id: 'parents',
      shortLabel: 'Phụ huynh',
      label: 'Phụ huynh / Giám hộ',
      icon: Icons.family_restroom_rounded,
      hint: 'Nhập tên bố, mẹ hoặc giám hộ...'
    ),
    (
      id: 'code',
      shortLabel: 'Mã/CCCD',
      label: 'Mã HS / CCCD',
      icon: Icons.badge_outlined,
      hint: 'Nhập mã học sinh hoặc số CCCD...'
    ),
    (
      id: 'ethnic',
      shortLabel: 'Dân tộc',
      label: 'Dân tộc',
      icon: Icons.groups_outlined,
      hint: 'Chọn dân tộc bên dưới hoặc nhập...'
    ),
    (
      id: 'gender',
      shortLabel: 'Giới tính',
      label: 'Giới tính',
      icon: Icons.wc_rounded,
      hint: 'Chọn Nam / Nữ bên dưới...'
    ),
    (
      id: 'boarding',
      shortLabel: 'Bán trú',
      label: 'Bán trú / Ngoại trú',
      icon: Icons.home_work_outlined,
      hint: 'Chọn Bán trú / Ngoại trú bên dưới...'
    ),
  ];

  String _selectedClass = 'ALL';
  String _searchScope = 'all';
  String _query = '';
  bool _searchingOnline = false;
  int _onlineSearchSeq = 0;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  List<Map<String, dynamic>> _onlineResults = [];
  bool _showingOnline = false;
  int _indexedFaceCount = 0;
  String? _sharingStudentKey;

  List<_IndexedStudent> _indexedStudents = const [];
  List<String> _cachedClasses = const [];
  bool _hasExtendedProfileCache = false;

  static const int _kTabIndex = 3;
  bool _needsReload = false;

  void _resetScrollToTop() {
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      _rebuildStudentIndex();
      setState(() {});
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    final ep = st.sessionEpoch;
    if (ep != _lastStoreEpoch) {
      _lastStoreEpoch = ep;
      _onlineSearchSeq++;
      setState(() {
        _searchingOnline = false;
        _showingOnline = false;
        _onlineResults = [];
        _selectedClass = 'ALL';
      });
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
      } else {
        _needsReload = false;
        _resetScrollToTop();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    _rebuildStudentIndex();
    _refreshFaceCount();
  }

  @override
  void didUpdateWidget(covariant StudentsSearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data.students, widget.data.students)) {
      _rebuildStudentIndex();
    }
  }

  void _rebuildStudentIndex() {
    final classSet = <String>{};
    final out = <_IndexedStudent>[];
    var hasExt = false;
    for (final s in widget.data.students) {
      classSet.add(s.lop);
      if (s.hasExtendedInfo) hasExt = true;
      final n = OfflineCacheService.normalizeVn(s.hoTen).trim();
      final c = OfflineCacheService.normalizeVn(s.lop).trim();
      final addr = OfflineCacheService.normalizeVn(s.diaChi).trim();
      final phone = OfflineCacheService.normalizeVn(s.sdt).trim();
      final dob = OfflineCacheService.normalizeVn(s.ngaySinh).trim();
      final parents = OfflineCacheService.normalizeVn(
        '${s.hoTenBo} ${s.hoTenMe} ${s.nguoiGiamHo}',
      ).trim();
      final code = OfflineCacheService.normalizeVn(
        '${s.maHs} ${s.cccd}',
      ).trim();
      final ethnic = OfflineCacheService.normalizeVn(s.danToc).trim();
      final gender = OfflineCacheService.normalizeVn(s.gioiTinh).trim();
      final boarding = s.isBoarding ? 'ban tru' : '';
      final all = [
        n,
        c,
        addr,
        phone,
        dob,
        parents,
        code,
        ethnic,
        gender,
        boarding,
      ].where((e) => e.isNotEmpty).join(' ');
      out.add(_IndexedStudent(
        student: s,
        normName: n,
        normClass: c,
        normAddress: addr,
        normPhone: phone,
        normDob: dob,
        normParents: parents,
        normCode: code,
        normEthnic: ethnic,
        normGender: gender,
        normBoarding: boarding,
        normSearchAll: all,
        key: '$n|$c',
      ));
    }
    final sortedClasses = classSet.toList()..sort();
    _indexedStudents = out;
    _cachedClasses = sortedClasses;
    _hasExtendedProfileCache = hasExt;
  }

  Future<void> _refreshFaceCount() async {
    await StudentAvatarCache.instance.ensureLoaded();
    final map = await FaceRecognitionService.instance.loadAll();
    if (mounted) {
      setState(() => _indexedFaceCount = map.length);
    }
    // Tự động tải bổ sung avatar cục bộ cho các học sinh đã đồng bộ nhận diện từ trước
    if (map.isNotEmpty) {
      final backfillItems = map.values
          .where((e) => e.photoUrl.startsWith('http'))
          .map((e) => <String, String>{
                'hoTen': e.hoTen,
                'lop': e.lop,
                'photoUrl': e.photoUrl,
              })
          .toList();
      if (backfillItems.isNotEmpty) {
        StudentAvatarCache.instance.backfillFromPhotoUrls(backfillItems);
      }
    }
  }

  Widget _buildStudentLeadingAvatar({
    required ColorScheme cs,
    required bool isDark,
    required String hoTen,
    required String lop,
    required bool hasFace,
    String? precomputedKey,
  }) {
    final avatarFile = precomputedKey != null
        ? StudentAvatarCache.instance.getCachedFileByKey(precomputedKey)
        : StudentAvatarCache.instance.getCachedFile(hoTen, lop);
    final Widget fallbackCircle = CircleAvatar(
      radius: 21,
      backgroundColor: cs.primary.withValues(alpha: 0.1),
      foregroundColor: cs.primary,
      child: Text(
        lop.isNotEmpty ? lop : 'HS',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final Widget baseAvatar = avatarFile != null
        ? Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: hasFace
                    ? (isDark
                        ? const Color(0xFF10B981).withValues(alpha: 0.75)
                        : const Color(0xFF059669).withValues(alpha: 0.65))
                    : cs.outlineVariant.withValues(alpha: 0.5),
                width: 1.5,
              ),
            ),
            child: ClipOval(
              child: Image.file(
                avatarFile,
                width: 42,
                height: 42,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.25),
                cacheWidth: 144,
                cacheHeight: 144,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => fallbackCircle,
              ),
            ),
          )
        : fallbackCircle;

    final Widget stack = Stack(
      clipBehavior: Clip.none,
      children: [
        baseAvatar,
        if (hasFace)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF10B981)
                    : const Color(0xFF059669),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  width: 1.5,
                ),
              ),
              child: const Icon(
                Icons.check_rounded,
                size: 10,
                color: Colors.white,
              ),
            ),
          ),
      ],
    );

    if (avatarFile == null) return stack;
    return GestureDetector(
      onTap: () => _showCircularAvatarZoom(
        avatarFile: avatarFile,
        hoTen: hoTen,
        lop: lop,
      ),
      child: stack,
    );
  }

  void _showCircularAvatarZoom({
    required File avatarFile,
    required String hoTen,
    required String lop,
  }) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Đóng ảnh đại diện',
      barrierColor: Colors.black.withValues(alpha: 0.82),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dCtx, _, __) {
        final screenW = MediaQuery.of(dCtx).size.width;
        final circleSize = (screenW * 0.80).clamp(240.0, 380.0);
        return GestureDetector(
          onTap: () => Navigator.pop(dCtx),
          behavior: HitTestBehavior.opaque,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: GestureDetector(
                    onTap: () {},
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: circleSize,
                          height: circleSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.85),
                              width: 3,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                blurRadius: 24,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: ClipOval(
                            child: InteractiveViewer(
                              minScale: 1.0,
                              maxScale: 4.0,
                              child: Image.file(
                                avatarFile,
                                fit: BoxFit.cover,
                                alignment: const Alignment(0, -0.2),
                                width: circleSize,
                                height: circleSize,
                                gaplessPlayback: true,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          lop.isNotEmpty ? '$hoTen • Lớp $lop' : hoTen,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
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
      },
    );
  }

  String _detectCurrentTeachingClass() {
    if (widget.data.lessons.isEmpty) return '';
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final todayWd = now.weekday + 1; // 2..7
    final todayStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    for (final l in widget.data.lessons) {
      if (l.lop.trim().isEmpty) continue;
      final isToday = l.ngayFull.trim() == todayStr ||
          (l.ngayFull.trim().isEmpty && l.thuNum == todayWd);
      if (!isToday) continue;
      final tNum = int.tryParse(l.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 1;
      final tr = widget.bellSettings.computePeriodTime(l.buoi, tNum);
      if (nowMin >= tr.startMinutes - 15 && nowMin <= tr.endMinutes + 15) {
        return l.lop.trim();
      }
    }
    return '';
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
    final filterClass = _selectedClass != 'ALL'
        ? _selectedClass
        : _detectCurrentTeachingClass();
    // Kiểm tra xem lớp đang lọc có ảnh nào không; nếu chưa có thì quét toàn bộ ảnh đã lưu
    final hasInFilter = filterClass.isEmpty ||
        stored.values.any(
            (e) => e.lop.trim().toLowerCase() == filterClass.toLowerCase());
    final activeModelCfgs =
        await FaceRecognitionService.instance.getActiveNativeModelConfigs();
    final ensembleMode =
        FaceRecognitionService.instance.modelsNotifier.value.ensembleMode;
    final matched = await BackgroundPermissionService.instance.openLiveFaceScanner(
      studentsFilePath: storePath,
      classFilter: hasInFilter ? filterClass : '',
      startMode: startMode,
      modelsJson: jsonEncode(activeModelCfgs),
      ensembleMode: ensembleMode,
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
          onFetchTeacherPhotos: widget.onFetchTeacherPhotos,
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
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runOnlineSearch() async {
    final q = InputSanitizer.sanitizeText(_searchCtrl.text, maxLength: 120);
    if (q.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập ít nhất 2 ký tự để tìm trên vnEdu')),
      );
      return;
    }
    final seq = ++_onlineSearchSeq;
    setState(() {
      _searchingOnline = true;
      _showingOnline = true;
    });
    final res = widget.onSearchOnlineScoped != null
        ? await widget.onSearchOnlineScoped!(
            q,
            lop: _selectedClass != 'ALL' ? _selectedClass : null,
            searchField: _searchScope,
          )
        : await widget.onSearchOnline(
            q,
            lop: _selectedClass != 'ALL' ? _selectedClass : null,
          );
    if (!mounted || seq != _onlineSearchSeq) return;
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

  List<({String label, String query, int count})> _buildQuickFilterOptions() {
    if (!const {'gender', 'boarding', 'ethnic', 'dob'}
        .contains(_searchScope)) {
      return const [];
    }
    final pool = _selectedClass == 'ALL'
        ? _indexedStudents
        : _indexedStudents.where((e) => e.student.lop == _selectedClass);

    if (_searchScope == 'gender') {
      int nam = 0, nu = 0;
      for (final item in pool) {
        if (item.normGender == 'nam') {
          nam++;
        } else if (item.normGender == 'nu') {
          nu++;
        }
      }
      return [
        if (nam > 0) (label: 'Nam', query: 'Nam', count: nam),
        if (nu > 0) (label: 'Nữ', query: 'Nữ', count: nu),
      ];
    }

    if (_searchScope == 'boarding') {
      int bt = 0, nt = 0;
      for (final item in pool) {
        if (item.student.isBoarding) {
          bt++;
        } else {
          nt++;
        }
      }
      return [
        (label: 'Bán trú', query: 'Bán trú', count: bt),
        (label: 'Ngoại trú', query: 'Không', count: nt),
      ];
    }

    if (_searchScope == 'ethnic') {
      final counts = <String, ({String display, int count})>{};
      for (final item in pool) {
        final raw = item.student.danToc.trim();
        final norm = item.normEthnic;
        if (raw.isEmpty || norm.isEmpty) continue;
        final prev = counts[norm];
        counts[norm] = (display: prev?.display ?? raw, count: (prev?.count ?? 0) + 1);
      }
      final list = counts.values.toList()
        ..sort((a, b) => b.count.compareTo(a.count));
      return list
          .map((e) => (label: e.display, query: e.display, count: e.count))
          .toList();
    }

    if (_searchScope == 'dob') {
      final counts = <String, int>{};
      final yearRe = RegExp(r'\b(19\d{2}|20\d{2})\b');
      for (final item in pool) {
        final m = yearRe.firstMatch(item.student.ngaySinh);
        if (m == null) continue;
        final y = m.group(1)!;
        counts[y] = (counts[y] ?? 0) + 1;
      }
      final years = counts.keys.toList()..sort();
      return years
          .map((y) => (label: y, query: y, count: counts[y]!))
          .toList();
    }

    if (_searchScope == 'address') {
      final counts = <String, ({String display, int count})>{};
      for (final item in pool) {
        final rawAddr = item.student.diaChi.trim();
        if (rawAddr.isEmpty) continue;
        final parts = rawAddr
            .split(RegExp(r'[•,;]+'))
            .map((p) => p.trim())
            .where((p) => p.length >= 2)
            .toList();
        final seenInStudent = <String>{};
        for (final p in parts) {
          final norm = OfflineCacheService.normalizeVn(p).trim();
          if (norm.length < 2 || seenInStudent.contains(norm)) continue;
          seenInStudent.add(norm);
          final prev = counts[norm];
          counts[norm] = (
            display: prev?.display ?? p,
            count: (prev?.count ?? 0) + 1,
          );
        }
      }
      final list = counts.values.where((e) => e.count >= 2).toList()
        ..sort((a, b) => b.count.compareTo(a.count));
      return list
          .take(15)
          .map((e) => (label: e.display, query: e.display, count: e.count))
          .toList();
    }

    if (_searchScope == 'className') {
      final counts = <String, int>{};
      for (final item in _indexedStudents) {
        final c = item.student.lop.trim();
        if (c.isEmpty) continue;
        counts[c] = (counts[c] ?? 0) + 1;
      }
      final cls = counts.keys.toList()..sort();
      return cls
          .map((c) => (label: c, query: c, count: counts[c]!))
          .toList();
    }

    return const [];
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

    String _formatDateVnQuick(String raw) {
    var s = raw.trim();
    if (s.isEmpty || s.toLowerCase() == 'null') return '';
    s = s.replaceFirst(RegExp(r'[T\s]+\d{1,2}:\d{2}(:\d{2})?.*$'), '').trim();
    final iso = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$').firstMatch(s);
    if (iso != null) {
      return '${iso.group(3)!.padLeft(2, '0')}/${iso.group(2)!.padLeft(2, '0')}/${iso.group(1)!}';
    }
    final dmy = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$').firstMatch(s);
    if (dmy != null) {
      return '${dmy.group(1)!.padLeft(2, '0')}/${dmy.group(2)!.padLeft(2, '0')}/${dmy.group(3)!}';
    }
    return s;
  }

  String _formatGenderQuick(String raw) {
    final g = raw.trim().toLowerCase();
    if (g == '1' || g == 'nam' || g == 'male') return 'Nam';
    if (g == '0' || g == 'nu' || g == 'nữ' || g == 'female') return 'Nữ';
    return raw.trim();
  }

  String _summarizeRecQuick(dynamic rec) {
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
    return parts.isNotEmpty
        ? parts.join(' • ')
        : m.values
            .where((v) => v != null && v.toString().trim().isNotEmpty)
            .take(3)
            .join(' • ');
  }

  Future<void> _shareStudentProfile({
    required String hoTen,
    required String lop,
    String ngaySinh = '',
    String maHs = '',
    Map<String, dynamic>? rawOnlineItem,
  }) async {
    final key = StudentAvatarCache.makeKey(hoTen, lop);
    if (_sharingStudentKey != null) return;
    setState(() => _sharingStudentKey = key);

    try {
      await StudentAvatarCache.instance.ensureLoaded();
      Map<String, dynamic> info =
          rawOnlineItem != null ? Map<String, dynamic>.from(rawOnlineItem) : {};
      List<dynamic> htrl = [];
      List<dynamic> khenThuong = [];
      List<dynamic> kyLuat = [];
      File? photoFile = StudentAvatarCache.instance.getCachedFile(hoTen, lop);

      // Thử tải hồ sơ đầy đủ từ vnEdu (nếu đang có mạng/đăng nhập)
      try {
        Map<String, dynamic>? target = rawOnlineItem;
        if (target == null) {
          final sRes = await widget.onSearchOnline(hoTen, lop: lop);
          if (sRes['ok'] == true && sRes['items'] is List) {
            final list = (sRes['items'] as List).whereType<Map>().toList();
            if (list.isNotEmpty) {
              final lopClean = lop.trim().toLowerCase();
              final exact = list
                  .where((e) =>
                      (e['ten_lop'] ?? e['lop'] ?? '')
                          .toString()
                          .trim()
                          .toLowerCase() ==
                      lopClean)
                  .toList();
              final pool = exact.isNotEmpty ? exact : list;
              Map? best;
              final maClean = maHs.trim().toLowerCase();
              if (maClean.isNotEmpty) {
                for (final e in pool) {
                  final m = _pickField(Map<String, dynamic>.from(e),
                          ['ma_hoc_sinh', 'ma_hs', 'student_code'])
                      .trim()
                      .toLowerCase();
                  if (m == maClean) {
                    best = e;
                    break;
                  }
                }
              }
              final dobClean = _formatDateVnQuick(ngaySinh).trim();
              if (best == null && dobClean.isNotEmpty) {
                for (final e in pool) {
                  final d = _formatDateVnQuick(_pickField(
                      Map<String, dynamic>.from(e),
                      ['ngay_sinh_text', 'ngay_sinh', 'birthday', 'dob'])).trim();
                  if (d == dobClean) {
                    best = e;
                    break;
                  }
                }
              }
              target = Map<String, dynamic>.from(best ?? pool.first);
            }
          }
        }
        if (target != null) {
          info = {...info, ...target};
          final detailRes = await widget.onGetDetailOnline(target);
          if (detailRes['ok'] == true) {
            if (detailRes['info'] is Map) {
              info = {
                ...info,
                ...Map<String, dynamic>.from(detailRes['info'] as Map),
              };
            }
            if (detailRes['htrl'] is List) htrl = detailRes['htrl'] as List;
            if (detailRes['khenThuong'] is List) {
              khenThuong = detailRes['khenThuong'] as List;
            }
            if (detailRes['kyLuat'] is List) {
              kyLuat = detailRes['kyLuat'] as List;
            }
            final rawDataUri =
                (detailRes['photoDataUri'] ?? '').toString().trim();
            if (rawDataUri.startsWith('data:image/') &&
                rawDataUri.contains(',')) {
              try {
                final bytes = base64Decode(rawDataUri.split(',').last.trim());
                if (bytes.length > 200) {
                  final saved = await StudentAvatarCache.instance
                      .saveAvatarBytes(hoTen: hoTen, lop: lop, bytes: bytes);
                  if (saved != null) photoFile = saved;
                }
              } catch (_) {}
            }
          }
        }
      } catch (_) {}

      final lines = <String>[
        'HỒ SƠ HỌC SINH',
        '• Họ tên: $hoTen',
        if (lop.isNotEmpty) '• Lớp: $lop',
      ];
      void addLine(String label, String val) {
        final v = val.trim();
        if (v.isNotEmpty && v.toLowerCase() != 'null') {
          lines.add('• $label: $v');
        }
      }

      addLine('Mã học sinh',
          _pickField(info, ['ma_hoc_sinh', 'ma_hs', 'student_code']));
      addLine(
          'CCCD / Số định danh',
          _pickField(info, [
            'so_dinh_danh_ca_nhan',
            'so_dinh_danh',
            'cccd',
            'so_cmnd',
            'cmnd',
            'cmt',
            'ma_dinh_danh',
          ]));
      addLine(
          'Ngày sinh',
          _formatDateVnQuick(
              _pickField(info, ['ngay_sinh', 'birthday', 'dob'])));
      addLine(
          'Giới tính',
          _formatGenderQuick(
              _pickField(info, ['gioi_tinh', 'ten_gioi_tinh', 'sex', 'gender'])));
      addLine('Dân tộc', _pickField(info, ['dan_toc', 'ten_dan_toc']));
      addLine(
          'SĐT liên lạc',
          _pickField(info, [
            'so_dien_thoai_lien_lac',
            'sdt_lien_lac',
            'dien_thoai_lien_lac',
            'so_dien_thoai_lien_he',
            'sdt_lien_he',
            'dien_thoai_lien_he',
            'dien_thoai_gia_dinh',
            'dien_thoai_phu_huynh',
            'dien_thoai',
            'sdt',
            'mobile',
            'phone',
            'so_dien_thoai',
          ]));
      addLine(
          'Địa chỉ',
          _pickField(info, [
            'dia_chi',
            'cho_o_hien_nay',
            'cho_o_hien_tai',
            'ho_khau',
            'noi_sinh',
          ]));
      addLine(
          'Họ tên bố',
          _pickField(info, [
            'ho_ten_bo',
            'ho_ten_cha',
            'ten_bo',
            'ten_cha',
            'hoten_bo',
            'hoten_cha',
          ]));
      addLine(
          'SĐT bố',
          _pickField(info, [
            'dien_thoai_bo',
            'dien_thoai_cha',
            'sdt_bo',
            'sdt_cha',
            'phone_bo',
          ]));
      addLine(
          'Họ tên mẹ',
          _pickField(info, ['ho_ten_me', 'ten_me', 'hoten_me']));
      addLine('SĐT mẹ',
          _pickField(info, ['dien_thoai_me', 'sdt_me', 'phone_me']));
      addLine(
          'Người giám hộ',
          _pickField(info, [
            'ho_ten_nguoi_giam_ho',
            'nguoi_giam_ho',
            'ten_nguoi_giam_ho',
          ]));
      addLine(
          'SĐT người giám hộ',
          _pickField(info, [
            'dien_thoai_nguoi_giam_ho',
            'sdt_nguoi_giam_ho',
            'phone_nguoi_giam_ho',
          ]));

      if (htrl.isNotEmpty) {
        lines.add('');
        lines.add('Quá trình học tập (${htrl.length}):');
        for (final e in htrl) {
          lines.add('- ${_summarizeRecQuick(e)}');
        }
      }
      if (khenThuong.isNotEmpty) {
        lines.add('');
        lines.add('Khen thưởng (${khenThuong.length}):');
        for (final e in khenThuong) {
          lines.add('- ${_summarizeRecQuick(e)}');
        }
      }
      if (kyLuat.isNotEmpty) {
        lines.add('');
        lines.add('Kỷ luật (${kyLuat.length}):');
        for (final e in kyLuat) {
          lines.add('- ${_summarizeRecQuick(e)}');
        }
      }

      final shareText = lines.join('\n');
      final subject =
          lop.isNotEmpty ? 'Hồ sơ học sinh $hoTen ($lop)' : 'Hồ sơ học sinh $hoTen';

      if (photoFile != null && await photoFile.exists()) {
        final safeName =
            '${OfflineCacheService.normalizeVn(hoTen).replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.jpg';
        await Share.shareXFiles(
          [XFile(photoFile.path, mimeType: 'image/jpeg', name: safeName)],
          text: shareText,
          subject: subject,
        );
      } else {
        await Share.share(shareText, subject: subject);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không chia sẻ được hồ sơ: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _sharingStudentKey = null);
      }
    }
  }

Future<void> _openStudentProfileSheet({
    required String hoTen,
    required String lop,
    String ngaySinh = '',
    String maHs = '',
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
          ngaySinh: ngaySinh,
          maHs: maHs,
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
    final classes = _cachedClasses;

    final normQuery = OfflineCacheService.normalizeVn(_query).trim();
    final queryTokens = normQuery.isEmpty
        ? const <String>[]
        : normQuery.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final currentScopeMeta = _searchScopes.firstWhere(
      (s) => s.id == _searchScope,
      orElse: () => _searchScopes.first,
    );
    final quickOptions = _buildQuickFilterOptions();
    final offlineResults = _indexedStudents.where((item) {
      if (_selectedClass != 'ALL' && item.student.lop != _selectedClass) {
        return false;
      }
      if (queryTokens.isEmpty) return true;
      return item.matchesTokens(queryTokens, scope: _searchScope);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF0F172A)
                        : cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _searchScope != 'all'
                          ? cs.primary.withValues(alpha: 0.75)
                          : cs.outlineVariant.withValues(alpha: 0.6),
                      width: _searchScope != 'all' ? 1.4 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      PopupMenuButton<String>(
                        tooltip: 'Chọn mục tìm kiếm',
                        initialValue: _searchScope,
                        onSelected: (val) {
                          if (val == _searchScope) return;
                          _searchCtrl.clear();
                          setState(() {
                            _searchScope = val;
                            _query = '';
                            _showingOnline = false;
                            _onlineResults = [];
                          });
                        },
                        itemBuilder: (ctx) => _searchScopes
                            .map(
                              (s) => PopupMenuItem<String>(
                                value: s.id,
                                height: 42,
                                child: Row(
                                  children: [
                                    Icon(
                                      s.icon,
                                      size: 18,
                                      color: s.id == _searchScope
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        s.label,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: s.id == _searchScope
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: s.id == _searchScope
                                              ? cs.primary
                                              : null,
                                        ),
                                      ),
                                    ),
                                    if (s.id == _searchScope)
                                      Icon(Icons.check_rounded,
                                          size: 16, color: cs.primary),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                        child: Container(
                          height: 36,
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: _searchScope != 'all'
                                ? cs.primary.withValues(alpha: 0.14)
                                : cs.surfaceContainerHighest
                                    .withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                currentScopeMeta.icon,
                                size: 15,
                                color: _searchScope != 'all'
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                currentScopeMeta.shortLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _searchScope != 'all'
                                      ? cs.primary
                                      : cs.onSurface,
                                ),
                              ),
                              Icon(
                                Icons.arrow_drop_down_rounded,
                                size: 18,
                                color: _searchScope != 'all'
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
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
                          style: const TextStyle(fontSize: 13.5),
                          decoration: InputDecoration(
                            hintText: currentScopeMeta.hint,
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded,
                                        size: 18),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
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
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _searchingOnline ? null : _runOnlineSearch,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _searchingOnline
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('vnEdu',
                        style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: 'Đồng bộ nhanh DS học sinh',
                style: IconButton.styleFrom(
                  minimumSize: const Size(42, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  backgroundColor: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF059669).withValues(alpha: 0.25)
                      : const Color(0xFFD1FAE5),
                  foregroundColor: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF34D399)
                      : const Color(0xFF059669),
                ),
                onPressed: widget.onSyncStudents,
                icon: const Icon(Icons.bolt_rounded, size: 20),
              ),
            ],
          ),
        ),

        if (!_showingOnline && quickOptions.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              itemCount: quickOptions.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (ctx, i) {
                final opt = quickOptions[i];
                final isSelected = OfflineCacheService.normalizeVn(_query)
                        .trim() ==
                    OfflineCacheService.normalizeVn(opt.query).trim();
                return FilterChip(
                  selected: isSelected,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: Text(
                    '${opt.label} (${opt.count})',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onSelected: (_) {
                    final next = isSelected ? '' : opt.query;
                    _searchCtrl.text = next;
                    _searchCtrl.selection = TextSelection.collapsed(
                      offset: next.length,
                    );
                    setState(() {
                      _query = next;
                      _showingOnline = false;
                    });
                  },
                );
              },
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
                            ? 'Tải ${bgState.done}/${bgState.total}'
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
          ),
        if (_showingOnline && _onlineResults.length >= 200)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Đang hiển thị tối đa 200 kết quả — nhập thêm từ khóa để lọc chính xác hơn.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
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
                    label: Text(_query.trim().isNotEmpty
                        ? 'Khớp (${offlineResults.length}/${widget.data.students.length})'
                        : 'Tất cả (${widget.data.students.length})'),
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

        if (!_showingOnline && _selectedClass != 'ALL')
          Builder(
            builder: (_) {
              final st = widget.data.classStats[_selectedClass];
              final total = (st?['total'] as num?)?.toInt() ??
                  widget.data.students
                      .where((s) => s.lop == _selectedClass)
                      .length;
              final female = (st?['female'] as num?)?.toInt() ?? 0;
              final boarding = (st?['boarding'] as num?)?.toInt() ?? 0;
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFE0F2FE).withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.groups_rounded,
                          size: 16,
                          color: isDark
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF0068B7)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Lớp $_selectedClass • Sĩ số: $total'
                          '${female > 0 ? " • Nữ: $female" : ""}'
                          '${boarding > 0 ? " • Bán trú: $boarding" : ""}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFFE2E8F0)
                                : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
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
                            final dob = _formatDateVnQuick(_pickField(
                                m, ['ngay_sinh_text', 'ngay_sinh', 'birthday', 'dob']));
                            final addr = _pickField(m, [
                              'dia_chi',
                              'dia_chi2',
                              'cho_o_hien_nay',
                              'ho_khau',
                            ]);
                            final sdt = _pickField(m, [
                              'sll_mobile',
                              'so_dien_thoai_lien_lac',
                              'dien_thoai',
                              'sdt',
                            ]);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                leading: ValueListenableBuilder<int>(
                                  valueListenable: StudentAvatarCache
                                      .instance.versionNotifier,
                                  builder: (c, _, __) =>
                                      _buildStudentLeadingAvatar(
                                    cs: cs,
                                    isDark: Theme.of(c).brightness ==
                                        Brightness.dark,
                                    hoTen: name,
                                    lop: lop,
                                    hasFace: false,
                                  ),
                                ),
                                title: Text(
                                  name.isNotEmpty ? name : 'Học sinh',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Lớp ${lop.isNotEmpty ? lop : "—"}'
                                      '${dob.isNotEmpty ? " • NS: $dob" : ""}'
                                      '${sdt.isNotEmpty ? " • $sdt" : ""}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    if (addr.isNotEmpty)
                                      Text(
                                        '📍 $addr',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                                trailing: IconButton(
                                  tooltip: 'Chia sẻ thông tin & ảnh học sinh',
                                  icon: _sharingStudentKey ==
                                          StudentAvatarCache.makeKey(name, lop)
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        )
                                      : const Icon(Icons.share_rounded,
                                          size: 19),
                                  onPressed: _sharingStudentKey != null
                                      ? null
                                      : () => _shareStudentProfile(
                                            hoTen: name,
                                            lop: lop,
                                            rawOnlineItem: m,
                                          ),
                                ),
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
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Không tìm thấy học sinh phù hợp với "$_query".',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: cs.onSurfaceVariant),
                                ),
                                if (!_hasExtendedProfileCache &&
                                    _query.trim().isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    'Dữ liệu offline cũ chỉ mới lưu Họ tên & Lớp. Hãy bấm Đồng bộ (⚡) 1 lần để tải thêm Địa chỉ, SĐT, Ngày sinh, Phụ huynh cho tìm kiếm offline.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurfaceVariant
                                          .withValues(alpha: 0.85),
                                    ),
                                  ),
                                ],
                                if (_query.trim().length >= 2) ...[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      if (!_hasExtendedProfileCache)
                                        FilledButton.tonalIcon(
                                          onPressed: widget.onSyncStudents,
                                          icon: const Icon(Icons.bolt_rounded,
                                              size: 16),
                                          label: const Text('Đồng bộ ngay'),
                                        ),
                                      OutlinedButton.icon(
                                        onPressed: _searchingOnline
                                            ? null
                                            : _runOnlineSearch,
                                        icon: const Icon(Icons.search_rounded,
                                            size: 16),
                                        label: const Text('Tìm trên vnEdu'),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : ValueListenableBuilder<FaceBgSyncState>(
                          valueListenable:
                              FaceRecognitionService.instance.bgSyncNotifier,
                          builder: (ctx, bgState, _) {
                            final isDark =
                                Theme.of(ctx).brightness == Brightness.dark;
                            return ValueListenableBuilder<int>(
                              valueListenable: StudentAvatarCache
                                  .instance.versionNotifier,
                              builder: (ctx2, _, __) => RefreshIndicator(
                                onRefresh: widget.onSyncStudents,
                                child: ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  cacheExtent: 450,
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                              itemCount: offlineResults.length,
                              itemBuilder: (ctx, idx) {
                                final indexed = offlineResults[idx];
                                final st = indexed.student;
                                final hasFace = Platform.isAndroid &&
                                    bgState.indexedKeys.contains(indexed.key);
                                final badgeColor = isDark
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFF047857);
                                final badgeBg = isDark
                                    ? const Color(0xFF064E3B)
                                        .withValues(alpha: 0.7)
                                    : const Color(0xFFD1FAE5);
                                return RepaintBoundary(
                                  child: Card(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  child: ListTile(
                                    onTap: () => _openStudentProfileSheet(
                                      hoTen: st.hoTen,
                                      lop: st.lop,
                                      ngaySinh: st.ngaySinh,
                                      maHs: st.maHs,
                                    ),
                                    leading: _buildStudentLeadingAvatar(
                                      cs: cs,
                                      isDark: isDark,
                                      hoTen: st.hoTen,
                                      lop: st.lop,
                                      hasFace: hasFace,
                                      precomputedKey: indexed.key,
                                    ),
                                    title: Text(
                                      st.hoTen,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700),
                                    ),
                                    subtitle: Builder(
                                      builder: (_) {
                                        final matchedHint =
                                            indexed.matchedDetailHint(
                                          queryTokens,
                                          scope: _searchScope,
                                        );
                                        final secondaryMeta = matchedHint.isNotEmpty
                                            ? matchedHint
                                            : (st.diaChi.isNotEmpty
                                                ? '📍 ${st.diaChi}'
                                                : '');
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    'Lớp ${st.lop}'
                                                    '${st.ngaySinh.isNotEmpty ? " • ${st.ngaySinh}" : ""}',
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontSize: 12),
                                                  ),
                                                ),
                                                if (hasFace) ...[
                                                  const SizedBox(width: 8),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: badgeBg,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          Icons
                                                              .face_retouching_natural_rounded,
                                                          size: 11,
                                                          color: badgeColor,
                                                        ),
                                                        const SizedBox(width: 3),
                                                        Text(
                                                          'Đã có ảnh',
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: badgeColor,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            if (secondaryMeta.isNotEmpty)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 2),
                                                child: Text(
                                                  secondaryMeta,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight:
                                                        matchedHint.isNotEmpty
                                                            ? FontWeight.w600
                                                            : FontWeight.normal,
                                                    color: matchedHint.isNotEmpty
                                                        ? cs.primary
                                                        : cs.onSurfaceVariant,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                                trailing: IconButton(
                                  tooltip: 'Chia sẻ thông tin & ảnh học sinh',
                                  icon: _sharingStudentKey == indexed.key
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        )
                                      : const Icon(Icons.share_rounded,
                                          size: 19),
                                  onPressed: _sharingStudentKey != null
                                      ? null
                                      : () => _shareStudentProfile(
                                            hoTen: st.hoTen,
                                            lop: st.lop,
                                            ngaySinh: st.ngaySinh,
                                            maHs: st.maHs,
                                          ),
                                ),
                              ),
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
  final String ngaySinh;
  final String maHs;
  final Map<String, dynamic>? initialItem;
  final Future<Map<String, dynamic>> Function(String pattern, {String? lop})
      onSearchByName;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
      onFetchDetail;
  final String Function(Map<String, dynamic> m, List<String> keys) pickField;

  const _StudentProfileSheet({
    required this.hoTen,
    required this.lop,
    this.ngaySinh = '',
    this.maHs = '',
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
  File? _cachedAvatarFile;
  String _photoUrl = '';
  bool _photoLoadFailed = false;
  bool _showExtraInfo = false;
  List<Widget>? _cachedPrimaryRows;
  List<Widget>? _cachedExtraRows;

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
      ((_cachedAvatarFile != null) ||
          (_photoBytes != null && _photoBytes!.length > 200) ||
          (!_loading && !_loadingPhoto && _isValidRemotePhotoUrl(_photoUrl)));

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
    // Luôn tự ẩn thông tin phụ mỗi lần mở hồ sơ
    _showExtraInfo = false;
    if (widget.initialItem != null) {
      _info = Map<String, dynamic>.from(widget.initialItem!);
      _loading = false;
    }
    // Lấy ảnh avatar đã lưu trên máy tức thì (đồng bộ, không gây giật lag lúc mở bảng)
    final cached = StudentAvatarCache.instance.getCachedFile(widget.hoTen, widget.lop);
    if (cached != null) {
      _cachedAvatarFile = cached;
      _loadingPhoto = false;
    }
    _loadDetail();
  }

  void _invalidateCachedRows() {
    _cachedPrimaryRows = null;
    _cachedExtraRows = null;
  }

  void _toggleExtraInfo() {
    setState(() => _showExtraInfo = !_showExtraInfo);
  }

  /// Chuẩn hóa ngày sinh về dd/MM/yyyy và loại bỏ hoàn toàn phần giờ sinh (nếu có).
  String _formatDateVn(String raw) {
    var s = raw.trim();
    if (s.isEmpty || s.toLowerCase() == 'null') return '';
    // Cắt phần giờ kiểu ISO (T00:00:00...) hoặc khoảng trắng kèm giờ (00:00:00 / 12:30)
    s = s.replaceFirst(RegExp(r'[T\s]+\d{1,2}:\d{2}(:\d{2})?.*$'), '').trim();
    // Dạng YYYY-MM-DD hoặc YYYY/MM/DD
    final iso = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$').firstMatch(s);
    if (iso != null) {
      final y = iso.group(1)!;
      final m = iso.group(2)!.padLeft(2, '0');
      final d = iso.group(3)!.padLeft(2, '0');
      return '$d/$m/$y';
    }
    // Dạng D/M/YYYY hoặc D-M-YYYY
    final dmy = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$').firstMatch(s);
    if (dmy != null) {
      final d = dmy.group(1)!.padLeft(2, '0');
      final m = dmy.group(2)!.padLeft(2, '0');
      final y = dmy.group(3)!;
      return '$d/$m/$y';
    }
    return s;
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
          final exact = list
              .where((e) =>
                  (e['ten_lop'] ?? e['lop'] ?? '')
                      .toString()
                      .trim()
                      .toLowerCase() ==
                  lopClean)
              .toList();
          final pool = exact.isNotEmpty ? exact : list;
          Map? best;
          final maClean = widget.maHs.trim().toLowerCase();
          if (maClean.isNotEmpty) {
            for (final e in pool) {
              final m = widget
                  .pickField(Map<String, dynamic>.from(e),
                      ['ma_hoc_sinh', 'ma_hs', 'student_code'])
                  .trim()
                  .toLowerCase();
              if (m == maClean) {
                best = e;
                break;
              }
            }
          }
          final dobClean = _formatDateVn(widget.ngaySinh).trim();
          if (best == null && dobClean.isNotEmpty) {
            for (final e in pool) {
              final d = _formatDateVn(widget.pickField(
                  Map<String, dynamic>.from(e),
                  ['ngay_sinh_text', 'ngay_sinh', 'birthday', 'dob'])).trim();
              if (d == dobClean) {
                best = e;
                break;
              }
            }
          }
          target = Map<String, dynamic>.from(best ?? pool.first);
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
        _invalidateCachedRows();
        _loading = false;
        _loadingPhoto = _cachedAvatarFile == null;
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
      // Trì hoãn nhẹ 900ms để không tranh chấp CPU/GPU với hiệu ứng mở bảng hồ sơ
      Future.delayed(const Duration(milliseconds: 900), () {
        FaceRecognitionService.instance.syncSingleFromDetailIfChanged(
          hoTen: widget.hoTen,
          lop: widget.lop,
          detailRes: detailRes,
        );
      });
      setState(() {
        _loading = false;
        _loadingPhoto = false;
        _photoLoadFailed = false;
        if (decodedBytes != null && decodedBytes.length > 200) {
          _photoBytes = decodedBytes;
        }
        _photoUrl = _isValidRemotePhotoUrl(rawPhotoUrl) ? rawPhotoUrl : '';
        if (detailRes['info'] is Map) {
          _info = {
            ..._info,
            ...Map<String, dynamic>.from(detailRes['info'] as Map),
          };
          _invalidateCachedRows();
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
    'cmt': 'CCCD / CMND',
    'cccd': 'CCCD / CMND',
    'ngay_cap_cmnd': 'Ngày cấp CCCD',
    'ngay_cap_cmt': 'Ngày cấp CCCD',
    'noi_cap_cmnd': 'Nơi cấp CCCD',
    'noi_cap_cmt': 'Nơi cấp CCCD',
    'so_so_dang_bo': 'Số sổ đăng bộ',
    'so_dang_bo': 'Số sổ đăng bộ',
    'so_danh_bo': 'Số danh bộ',
    'ngay_sinh': 'Ngày sinh',
    'gioi_tinh': 'Giới tính',
    'ten_gioi_tinh': 'Giới tính',
    'dan_toc': 'Dân tộc',
    'ten_dan_toc': 'Dân tộc',
    'dan_toc_thieu_so': 'Dân tộc thiểu số',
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
    'khu_dan_cu_hk': 'Khu dân cư (hộ khẩu)',
    'khu_dan_cu_hn': 'Khu dân cư (hiện nay)',
    'loai_cu_tru': 'Loại cư trú',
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
    'nam_sinh_cha': 'Năm sinh cha',
    'ngay_sinh_bo': 'Ngày sinh bố',
    'ngay_sinh_cha': 'Ngày sinh cha',
    'nghe_nghiep_bo': 'Nghề nghiệp bố',
    'nghe_nghiep_cha': 'Nghề nghiệp cha',
    'dien_thoai_bo': 'SĐT bố',
    'dien_thoai_cha': 'SĐT cha',
    'sdt_bo': 'SĐT bố',
    'sdt_cha': 'SĐT cha',
    'phone_bo': 'SĐT bố',
    'phone_cha': 'SĐT cha',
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
    'nguoi_do_dau': 'Người đỡ đầu',
    'ho_ten_nguoi_do_dau': 'Người đỡ đầu',
    'nam_sinh_nguoi_do_dau': 'Năm sinh người đỡ đầu',
    'trang_thai': 'Trạng thái',
    'ten_trang_thai': 'Trạng thái',
    'doi_tuong_chinh_sach': 'Đối tượng chính sách',
    'dien_chinh_sach': 'Diện chính sách',
    'khu_vuc': 'Khu vực',
    'ho_ngheo': 'Hộ nghèo',
    'can_ngheo': 'Hộ cận nghèo',
    'khuyet_tat': 'Khuyết tật',
    'khuyet_tat_2': 'Khuyết tật (nhóm 2)',
    'loai_khuyet_tat': 'Loại khuyết tật',
    'con_giao_vien': 'Con giáo viên',
    'con_thuong_binh': 'Con thương binh',
    'con_liet_si': 'Con liệt sĩ',
    'con_liet_sy': 'Con liệt sĩ',
    'mo_coi': 'Mồ côi',
    'chat_doc_da_cam': 'Chất độc da cam',
    'mien_hoc_phi': 'Miễn học phí',
    'giam_hoc_phi': 'Giảm học phí',
    'vung_kho_khan': 'Vùng khó khăn',
    'ban_tru': 'Bán trú',
    'noi_tru': 'Nội trú',
    'huong_noi_tru': 'Hưởng chế độ nội trú',
    'huong_ban_tru': 'Hưởng chế độ bán trú',
    'hoc_ban_tru': 'Học bán trú',
    'hoc_noi_tru': 'Học nội trú',
    'hoc_2_buoi': 'Học 2 buổi/ngày',
    'dang_vien': 'Đảng viên',
    'doan_vien': 'Đoàn viên',
    'doi_vien': 'Đội viên',
    'ngay_vao_dang': 'Ngày vào Đảng',
    'ngay_vao_doan': 'Ngày vào Đoàn',
    'ngay_vao_doi': 'Ngày vào Đội',
    'nam_vao_truong': 'Năm vào trường',
    'ngay_vao_truong': 'Ngày vào trường',
    'truong_cu': 'Trường cũ',
    'lop_cu': 'Lớp cũ',
    'luu_ban': 'Lưu ban',
    'gdtx': 'Hệ GDTX',
    'ghi_chu': 'Ghi chú',
    'nhom_mau': 'Nhóm máu',
    'chieu_cao': 'Chiều cao',
    'can_nang': 'Cân nặng',
    'so_bhyt': 'Số thẻ BHYT',
    'ma_bhyt': 'Mã BHYT',
  };

  static const Set<String> _hiddenTechnicalKeys = {
    'gio_sinh',
    'thoi_gian_sinh',
    'birth_time',
    'gio_ngay_sinh',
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
    'ho_ten_unsign',
    'ho_ten_hash',
    'ho',
    'ten',
    'ho_dem',
    'full_name',
    'fullname',
    'ten_lop',
    'lop',
    'token',
    'my_token',
    'stt',
    'row_index',
    'check_so_danh_bo',
    'sim_khuyen_mai',
  };

  static const Set<String> _booleanFlagKeys = {
    'dang_vien',
    'doan_vien',
    'doi_vien',
    'ho_ngheo',
    'can_ngheo',
    'khuyet_tat',
    'khuyet_tat_2',
    'con_giao_vien',
    'con_thuong_binh',
    'con_liet_si',
    'con_liet_sy',
    'mo_coi',
    'chat_doc_da_cam',
    'huong_noi_tru',
    'huong_ban_tru',
    'ban_tru',
    'noi_tru',
    'hoc_ban_tru',
    'hoc_noi_tru',
    'hoc_2_buoi',
    'mien_hoc_phi',
    'giam_hoc_phi',
    'vung_kho_khan',
    'dan_toc_thieu_so',
    'luu_ban',
    'gdtx',
  };

  static const Map<String, String> _vnWordDict = {
    'nam': 'năm',
    'sinh': 'sinh',
    'ngay': 'ngày',
    'thang': 'tháng',
    'ho': 'họ',
    'ten': 'tên',
    'cha': 'cha',
    'me': 'mẹ',
    'bo': 'bố',
    'nguoi': 'người',
    'do': 'đỡ',
    'dau': 'đầu',
    'giao': 'giáo',
    'vien': 'viên',
    'hoc': 'học',
    'truong': 'trường',
    'lop': 'lớp',
    'dia': 'địa',
    'chi': 'chỉ',
    'tinh': 'tỉnh',
    'huyen': 'huyện',
    'xa': 'xã',
    'thon': 'thôn',
    'khu': 'khu',
    'dan': 'dân',
    'cu': 'cư',
    'loai': 'loại',
    'trang': 'trạng',
    'thai': 'thái',
    'so': 'số',
    'ma': 'mã',
    'noi': 'nơi',
    'cap': 'cấp',
    'vao': 'vào',
    'khuyet': 'khuyết',
    'tat': 'tật',
    'huong': 'hưởng',
    'ban': 'bán',
    'tru': 'trú',
    'ngheo': 'nghèo',
    'can': 'cận',
    'dang': 'đảng',
    'doan': 'đoàn',
    'doi': 'đội',
    'dien': 'điện',
    'thoai': 'thoại',
    'nghe': 'nghề',
    'nghiep': 'nghiệp',
    'ghi': 'ghi',
    'chu': 'chú',
    'quan': 'quán',
    'quoc': 'quốc',
    'tich': 'tịch',
    'ton': 'tôn',
    'luu': 'lưu',
    'chuyen': 'chuyển',
    'mien': 'miễn',
    'giam': 'giảm',
    'phi': 'phí',
    'thuong': 'thường',
    'hien': 'hiện',
    'nay': 'nay',
    'tai': 'tại',
    'moi': 'mới',
    'tong': 'tổng',
    'diem': 'điểm',
    'xep': 'xếp',
    'hanh': 'hạnh',
    'kiem': 'kiểm',
    'luc': 'lực',
    'danh': 'danh',
    'hieu': 'hiệu',
    'chat': 'chất',
    'doc': 'độc',
    'cam': 'cam',
    'da': 'da',
    'con': 'con',
    'hk': '(HK)',
    'hn': '(hiện nay)',
    'cmt': 'CCCD/CMND',
    'cmnd': 'CCCD/CMND',
    'cccd': 'CCCD',
    'sdt': 'SĐT',
    'bhyt': 'BHYT',
    'gdtx': 'GDTX',
  };

  String _formatDynamicLabel(String key) {
    final lower = key.trim().toLowerCase();
    if (_vnFieldLabels.containsKey(lower)) return _vnFieldLabels[lower]!;
    final tokens = lower
        .replaceAll(RegExp(r'^ten_'), '')
        .split(RegExp(r'[_\s]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return key;
    final mapped = tokens.map((w) => _vnWordDict[w] ?? w).toList();
    final joined = mapped.join(' ');
    return joined[0].toUpperCase() + joined.substring(1);
  }

  bool _isCopyableKey(String key) {
    final l = key.toLowerCase();
    return l.contains('dien_thoai') ||
        l.contains('sdt') ||
        l.contains('phone') ||
        l.contains('mobile') ||
        l.contains('cmnd') ||
        l.contains('cmt') ||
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
    // Bỏ qua chuỗi mã hóa tìm kiếm nội bộ kiểu "h0o6n0g0 c0a0..." hoặc MD5 hash 32 ký tự hex
    if (RegExp(r'^[a-f0-9]{32}$', caseSensitive: false).hasMatch(str)) return '';
    if (RegExp(r'(?:[a-z]\d){3,}', caseSensitive: false).hasMatch(str)) return '';
    final l = key.toLowerCase();
    if (l == 'gioi_tinh' || l == 'sex' || l == 'gender') {
      return _formatGender(str);
    }
    if (_booleanFlagKeys.contains(l)) {
      if (str == '0' || str.toLowerCase() == 'false') return 'Không';
      if (str == '1' || str.toLowerCase() == 'true') return 'Có';
    }
    // Ẩn giá trị "0" vô nghĩa ở các trường năm sinh / mã khu dân cư / loại cư trú
    if (str == '0' &&
        (l.startsWith('nam_sinh_') ||
            l.startsWith('khu_dan_cu_') ||
            l == 'loai_cu_tru')) {
      return '';
    }
    return str;
  }

  bool _isNoiseTechnicalKey(String lowerKey) {
    if (_hiddenTechnicalKeys.contains(lowerKey)) return true;
    if (lowerKey == 'id' ||
        lowerKey.endsWith('_id') ||
        lowerKey.endsWith('_unsign') ||
        lowerKey.endsWith('_hash') ||
        lowerKey.endsWith('_md5') ||
        lowerKey.startsWith('check_') ||
        lowerKey.startsWith('created_') ||
        lowerKey.startsWith('updated_') ||
        lowerKey == 'deleted' ||
        lowerKey == 'is_deleted') {
      return true;
    }
    return false;
  }

  ({List<Widget> primary, List<Widget> extra}) _buildSplitInfoRows({
    required String dob,
    required String gender,
    required String ethnic,
    required String phone,
    required String address,
    required String father,
    required String mother,
  }) {
    final primaryRows = <Widget>[];
    final extraRows = <Widget>[];
    final shownKeys = <String>{};
    final shownLabelVal = <String>{};

    void addRow(
      List<Widget> target,
      String label,
      String value, {
      bool copyable = false,
      List<String> keys = const [],
    }) {
      for (final k in keys) {
        shownKeys.add(k.toLowerCase());
      }
      final v = value.trim();
      if (v.isEmpty) return;
      final sig = '${label.toLowerCase()}::$v';
      if (shownLabelVal.contains(sig)) return;
      shownLabelVal.add(sig);
      target.add(_InfoRow(label: label, value: v, copyable: copyable));
    }

    // Nhóm thông tin quan trọng (luôn hiển thị)
    addRow(
      primaryRows,
      'Mã học sinh',
      widget.pickField(_info, ['ma_hoc_sinh', 'ma_hs', 'student_code']),
      copyable: true,
      keys: ['ma_hoc_sinh', 'ma_hs', 'student_code'],
    );
    addRow(
      primaryRows,
      'CCCD / Số định danh',
      widget.pickField(_info, [
        'so_dinh_danh_ca_nhan',
        'so_dinh_danh',
        'cccd',
        'so_cmnd',
        'cmnd',
        'cmt',
        'ma_dinh_danh',
      ]),
      copyable: true,
      keys: [
        'so_dinh_danh_ca_nhan',
        'so_dinh_danh',
        'cccd',
        'so_cmnd',
        'cmnd',
        'cmt',
        'ma_dinh_danh',
      ],
    );
    addRow(primaryRows, 'Ngày sinh', _formatDateVn(dob),
        keys: ['ngay_sinh', 'birthday', 'dob', 'gio_sinh']);
    addRow(primaryRows, 'Giới tính', gender,
        keys: ['gioi_tinh', 'ten_gioi_tinh', 'sex', 'gender']);
    addRow(primaryRows, 'Dân tộc', ethnic, keys: ['dan_toc', 'ten_dan_toc']);
    addRow(primaryRows, 'SĐT liên lạc', phone, copyable: true, keys: [
      'so_dien_thoai_lien_lac',
      'sdt_lien_lac',
      'dien_thoai_lien_lac',
      'so_dt_lien_lac',
      'dt_lien_lac',
      'so_dien_thoai_lien_he',
      'sdt_lien_he',
      'dien_thoai_lien_he',
      'so_dt_lien_he',
      'dt_lien_he',
      'dien_thoai_gia_dinh',
      'so_dien_thoai_gia_dinh',
      'dien_thoai_phu_huynh',
      'sdt_phu_huynh',
      'dien_thoai',
      'sdt',
      'mobile',
      'phone',
      'so_dien_thoai',
    ]);
    addRow(primaryRows, 'Địa chỉ', address,
        keys: ['dia_chi', 'cho_o_hien_nay', 'cho_o_hien_tai']);
    addRow(primaryRows, 'Họ tên bố', father, keys: [
      'ho_ten_bo',
      'ho_ten_cha',
      'ten_bo',
      'ten_cha',
      'hoten_bo',
      'hoten_cha',
      'bo_ho_ten',
      'cha_ho_ten',
      'father_name',
    ]);
    addRow(
      primaryRows,
      'SĐT bố',
      widget.pickField(_info, [
        'dien_thoai_bo',
        'dien_thoai_cha',
        'sdt_bo',
        'sdt_cha',
        'phone_bo',
        'phone_cha',
      ]),
      copyable: true,
      keys: [
        'dien_thoai_bo',
        'dien_thoai_cha',
        'sdt_bo',
        'sdt_cha',
        'phone_bo',
        'phone_cha',
      ],
    );
    addRow(primaryRows, 'Họ tên mẹ', mother, keys: [
      'ho_ten_me',
      'ten_me',
      'hoten_me',
      'me_ho_ten',
      'mother_name',
    ]);
    addRow(
      primaryRows,
      'SĐT mẹ',
      widget.pickField(_info, ['dien_thoai_me', 'sdt_me', 'phone_me']),
      copyable: true,
      keys: ['dien_thoai_me', 'sdt_me', 'phone_me'],
    );
    addRow(
      primaryRows,
      'Người giám hộ',
      widget.pickField(
          _info, ['ho_ten_nguoi_giam_ho', 'nguoi_giam_ho', 'ten_nguoi_giam_ho']),
      keys: ['ho_ten_nguoi_giam_ho', 'nguoi_giam_ho', 'ten_nguoi_giam_ho'],
    );
    addRow(
      primaryRows,
      'SĐT người giám hộ',
      widget.pickField(_info, [
        'dien_thoai_nguoi_giam_ho',
        'sdt_nguoi_giam_ho',
        'phone_nguoi_giam_ho',
      ]),
      copyable: true,
      keys: [
        'dien_thoai_nguoi_giam_ho',
        'sdt_nguoi_giam_ho',
        'phone_nguoi_giam_ho',
      ],
    );

    // Nhóm thông tin phụ (ẩn mặc định, chạm để xem thêm)
    for (final entry in _info.entries) {
      final rawKey = entry.key.toString();
      final lowerKey = rawKey.trim().toLowerCase();
      if (lowerKey.isEmpty ||
          shownKeys.contains(lowerKey) ||
          _isNoiseTechnicalKey(lowerKey)) {
        continue;
      }
      final val = _formatDynamicValue(lowerKey, entry.value);
      if (val.isEmpty) continue;
      final label = _formatDynamicLabel(rawKey);
      addRow(
        extraRows,
        label,
        val,
        copyable: _isCopyableKey(lowerKey),
        keys: [lowerKey],
      );
    }
    return (primary: primaryRows, extra: extraRows);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dob = _formatDateVn(
        widget.pickField(_info, ['ngay_sinh', 'birthday', 'dob']));
    final gender = _formatGender(
        widget.pickField(_info, ['gioi_tinh', 'ten_gioi_tinh', 'sex', 'gender']));
    final ethnic = widget.pickField(_info, ['dan_toc', 'ten_dan_toc']);
    final phone = widget.pickField(_info, [
      'so_dien_thoai_lien_lac',
      'sdt_lien_lac',
      'dien_thoai_lien_lac',
      'so_dt_lien_lac',
      'dt_lien_lac',
      'so_dien_thoai_lien_he',
      'sdt_lien_he',
      'dien_thoai_lien_he',
      'so_dt_lien_he',
      'dt_lien_he',
      'dien_thoai_gia_dinh',
      'so_dien_thoai_gia_dinh',
      'dien_thoai_phu_huynh',
      'sdt_phu_huynh',
      'dien_thoai',
      'sdt',
      'mobile',
      'phone',
      'so_dien_thoai',
      'dien_thoai_bo',
      'dien_thoai_cha',
      'sdt_bo',
      'sdt_cha',
      'phone_bo',
      'dien_thoai_me',
      'sdt_me',
      'phone_me',
    ]);
    final address = widget.pickField(_info,
        ['dia_chi', 'cho_o_hien_nay', 'cho_o_hien_tai', 'ho_khau', 'noi_sinh']);
    final father = widget.pickField(_info, [
      'ho_ten_bo',
      'ho_ten_cha',
      'ten_bo',
      'ten_cha',
      'hoten_bo',
      'hoten_cha',
      'bo_ho_ten',
      'cha_ho_ten',
      'father_name',
    ]);
    final mother = widget.pickField(_info, [
      'ho_ten_me',
      'ten_me',
      'hoten_me',
      'me_ho_ten',
      'mother_name',
    ]);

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
                                              gaplessPlayback: true,
                                            )
                                          : (_cachedAvatarFile != null
                                              ? Image.file(
                                                  _cachedAvatarFile!,
                                                  fit: BoxFit.contain,
                                                  width: double.infinity,
                                                  height: double.infinity,
                                                  gaplessPlayback: true,
                                                )
                                              : Image.network(
                                                  _photoUrl,
                                                  fit: BoxFit.contain,
                                                  width: double.infinity,
                                                  height: double.infinity,
                                                )),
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
                  child: RepaintBoundary(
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
                      child: (_loadingPhoto && _cachedAvatarFile == null && _photoBytes == null)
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
                                  cacheWidth: 200,
                                  cacheHeight: 200,
                                  gaplessPlayback: true,
                                  errorBuilder: (_, __, ___) {
                                    _markPhotoFailed();
                                    return Icon(
                                      Icons.person_rounded,
                                      size: 34,
                                      color: cs.primary,
                                    );
                                  },
                                )
                              : (_cachedAvatarFile != null && !_photoLoadFailed)
                                  ? Image.file(
                                      _cachedAvatarFile!,
                                      fit: BoxFit.cover,
                                      width: 66,
                                      height: 66,
                                      cacheWidth: 200,
                                      cacheHeight: 200,
                                      gaplessPlayback: true,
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
                                          cacheWidth: 200,
                                          cacheHeight: 200,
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
            else ...(() {
              if (_cachedPrimaryRows == null || _cachedExtraRows == null) {
                final split = _buildSplitInfoRows(
                  dob: dob,
                  gender: gender,
                  ethnic: ethnic,
                  phone: phone,
                  address: address,
                  father: father,
                  mother: mother,
                );
                _cachedPrimaryRows = split.primary;
                _cachedExtraRows = split.extra;
              }
              final primaryRows = _cachedPrimaryRows!;
              final extraRows = _cachedExtraRows!;
              final extraCount = extraRows.length;
              // Luôn ẩn thông tin phụ theo _showExtraInfo (mặc định false mỗi lần mở)
              final showExtraNow = _showExtraInfo;
              return <Widget>[
                ...primaryRows,
                if (_htrl.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Quá trình học tập (${_htrl.length})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ..._htrl.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• ${_summarizeRecord(e)}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      )),
                ],
                if (_khenThuong.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'Khen thưởng (${_khenThuong.length})',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? Colors.green.shade300
                              : Colors.green.shade700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Vuốt ngang →',
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      children: [
                        for (int i = 0; i < _khenThuong.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF064E3B).withValues(alpha: 0.55)
                                  : const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF34D399).withValues(alpha: 0.35)
                                    : const Color(0xFF10B981).withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.emoji_events_rounded,
                                  size: 14,
                                  color: isDark
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFF059669),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _summarizeRecord(_khenThuong[i]),
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? const Color(0xFFD1FAE5)
                                        : const Color(0xFF065F46),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (_kyLuat.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Kỷ luật (${_kyLuat.length})',
                    style: TextStyle(
                      fontSize: 13.5,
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
                if (extraCount > 0) ...[
                  const SizedBox(height: 12),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _toggleExtraInfo,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : cs.surfaceContainerHighest
                                  .withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              showExtraNow
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                showExtraNow
                                    ? 'Ẩn bớt thông tin phụ ($extraCount mục)'
                                    : 'Hiện thêm thông tin khác ($extraCount mục)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: cs.primary,
                                ),
                              ),
                            ),
                            Icon(
                              showExtraNow
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 20,
                              color: cs.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (showExtraNow) ...[
                    const SizedBox(height: 8),
                    ...extraRows,
                  ],
                ],
              ];
            })(),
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
  final Future<Map<String, dynamic>> Function()? onFetchTeacherPhotos;
  final void Function(int count) onCountChanged;

  const _FaceIndexSheet({
    required this.allStudents,
    required this.initialClass,
    required this.autoScanHint,
    required this.onSyncStudentsList,
    required this.onSearchOnline,
    required this.onGetDetailOnline,
    this.onFetchTeacherPhotos,
    required this.onCountChanged,
  });

  @override
  State<_FaceIndexSheet> createState() => _FaceIndexSheetState();
}

class _FaceIndexSheetState extends State<_FaceIndexSheet> {
  String _targetClass = 'ALL';
  int _storedCount = 0;
  int _storedTeacherCount = 0;
  bool _autoSyncEnabled = true;
  String _localWarning = '';

  @override
  void initState() {
    super.initState();
    _targetClass = widget.initialClass;
    _loadCount();
  }

  Future<void> _loadCount() async {
    final map = await FaceRecognitionService.instance.loadAll();
    final autoOn = await FaceRecognitionService.instance.isAutoSyncEnabled();
    final gvCnt = map.values.where(FaceRecognitionService.isTeacherEntry).length;
    if (!mounted) return;
    setState(() {
      _storedCount = map.length;
      _storedTeacherCount = gvCnt;
      _autoSyncEnabled = autoOn;
    });
    widget.onCountChanged(map.length);
  }

  void _startIndexing() {
    if (_targetClass == FaceRecognitionService.teacherClassTag) {
      if (widget.onFetchTeacherPhotos == null) {
        setState(() {
          _localWarning = 'Chưa kết nối phiên đăng nhập vnEdu để tải ảnh giáo viên.';
        });
        return;
      }
      setState(() => _localWarning = '');
      FaceRecognitionService.instance
          .indexTeachersFromBridge(
        onFetchTeacherPhotos: widget.onFetchTeacherPhotos!,
        isManual: true,
        updateBgNotifier: true,
      )
          .then((_) {
        if (mounted) _loadCount();
      });
      return;
    }

    final targets = widget.allStudents.where((s) {
      if (_targetClass == 'ALL') return true;
      return s.lop == _targetClass;
    }).toList();

    if (targets.isEmpty) {
      setState(() {
        _localWarning =
            'Chưa có danh sách học sinh offline. Hãy bấm nút Đồng bộ (↻) trước.';
      });
      return;
    }

    setState(() => _localWarning = '');
    // Chạy bền bỉ trong singleton — không bị hủy khi đóng bảng hay chuyển sang mục khác
    FaceRecognitionService.instance
        .startBackgroundAutoSync(
      students: targets,
      onSearchOnline: widget.onSearchOnline,
      onGetDetailOnline: widget.onGetDetailOnline,
      onFetchTeacherPhotos: widget.onFetchTeacherPhotos,
      includeTeachers: _targetClass == 'ALL',
      isManual: true,
    )
        .then((_) {
      if (mounted) _loadCount();
    });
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
        _localWarning = 'Đã xóa toàn bộ dữ liệu khuôn mặt đã lưu.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final classes = widget.allStudents.map((s) => s.lop).toSet().toList()
      ..sort();
    if (_targetClass != 'ALL' &&
        _targetClass != FaceRecognitionService.teacherClassTag &&
        !classes.contains(_targetClass)) {
      _targetClass = 'ALL';
    }
    final targetCount = _targetClass == 'ALL'
        ? widget.allStudents.length
        : widget.allStudents.where((s) => s.lop == _targetClass).length;

    return ValueListenableBuilder<FaceBgSyncState>(
      valueListenable: FaceRecognitionService.instance.bgSyncNotifier,
      builder: (ctx, bgState, _) {
        final indexing = bgState.isRunning;
        final storedCount =
            bgState.indexedCount > 0 ? bgState.indexedCount : _storedCount;
        final pct =
            bgState.total > 0 ? (bgState.done / bgState.total).clamp(0.0, 1.0) : 0.0;
        final statusMsg = _localWarning.isNotEmpty
            ? _localWarning
            : bgState.statusMessage;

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
                      'Nhận diện học sinh (Offline)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                widget.autoScanHint && storedCount == 0
                    ? 'Cần tải ảnh học sinh từ vnEdu một lần để nhận diện offline. Sau khi bấm tải, bạn có thể đóng bảng này để dùng các mục khác bình thường.'
                    : 'Hướng camera vào học sinh hoặc chọn từ ảnh sẵn có để hiện tên & lớp ngay trên màn hình, chạm trực tiếp vào tên để mở hồ sơ cá nhân.',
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
                        _storedTeacherCount > 0
                            ? 'Đã lưu offline: ${(storedCount - _storedTeacherCount).clamp(0, storedCount)} HS • $_storedTeacherCount GV'
                            : 'Đã lưu offline: $storedCount khuôn mặt học sinh',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                    ),
                    if (storedCount > 0 && !indexing)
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
                  'Tự động tải dữ liệu ảnh ở chế độ nền',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Tự động tải ảnh học sinh còn thiếu sau mỗi lần đồng bộ vnEdu',
                  style: TextStyle(fontSize: 12),
                ),
                onChanged: indexing
                    ? null
                    : (v) async {
                        setState(() => _autoSyncEnabled = v);
                        await FaceRecognitionService.instance
                            .setAutoSyncEnabled(v);
                        if (v && widget.allStudents.isNotEmpty) {
                          FaceRecognitionService.instance
                              .startBackgroundAutoSync(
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
                  onPressed: indexing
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
                  'Chọn lớp cần tải ảnh từ vnEdu:',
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
                          label: Text('Tất cả (${widget.allStudents.length} HS + GV)'),
                          onSelected: indexing
                              ? null
                              : (_) => setState(() => _targetClass = 'ALL'),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          selected: _targetClass == FaceRecognitionService.teacherClassTag,
                          label: Text(_storedTeacherCount > 0
                              ? '👨‍🏫 Giáo viên ($_storedTeacherCount)'
                              : '👨‍🏫 Giáo viên'),
                          onSelected: indexing
                              ? null
                              : (_) => setState(() => _targetClass = FaceRecognitionService.teacherClassTag),
                        ),
                      ),
                      ...classes.map(
                        (c) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            selected: _targetClass == c,
                            label: Text(c),
                            onSelected: indexing
                                ? null
                                : (_) => setState(() => _targetClass = c),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (indexing) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value: pct,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 8),
                Text(
                  'Đang tải ${bgState.done}/${bgState.total} (${(pct * 100).round()}%) • Nhận mới: ${bgState.newlyIndexed}',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                if (bgState.currentName.isNotEmpty)
                  Text(
                    'Học sinh: ${bgState.currentName}',
                    style:
                        TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
              if (statusMsg.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  statusMsg,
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
                    child: indexing
                        ? OutlinedButton.icon(
                            onPressed: () {
                              FaceRecognitionService.instance
                                  .stopBackgroundAutoSync();
                            },
                            icon: const Icon(Icons.stop_circle_outlined),
                            label: const Text('Dừng tải'),
                          )
                        : OutlinedButton.icon(
                            onPressed: widget.allStudents.isEmpty
                                ? null
                                : _startIndexing,
                            icon:
                                const Icon(Icons.download_for_offline_outlined),
                            label: Text(
                              _targetClass == FaceRecognitionService.teacherClassTag
                                  ? 'Đồng bộ ảnh Giáo viên'
                                  : (_targetClass == 'ALL'
                                      ? 'Đồng bộ ảnh ($targetCount HS + GV)'
                                      : 'Đồng bộ lớp $_targetClass ($targetCount)'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                  ),
                  if (storedCount > 0) ...[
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
      },
    );
  }
}
