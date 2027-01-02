import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/app_shared_data_store.dart';

class _StaffSalaryProfile {
  final String gvId;
  final String userId;
  final String fullName;
  final String normName;
  final String departmentName;
  final String highestPosition;
  final String roleCode;
  final bool isTpt;
  final String mainSubject;
  final List<String> crossSubjects;
  final String ngachCode;
  final String hangTen;
  final int bac;
  final double hsl;
  final String ngayHuongNgach;
  final String mocTinhLuongSau;
  final String ngayTuyenDung;
  final String ngayVaoNganh;
  final String ngayBhxh;
  final String ngayHuongTtn;
  final double pcUuDai;
  final double pcThamNien;
  final double pcVuotKhung;
  final double pcThuHut;
  final double pcDacBiet;
  final double pcDacThu;
  final double pcKiemNhiem;
  final double pcCongVu;
  final double pcChucVu;
  final double pcKhuVuc;
  final double pcTrachNhiem;
  final double pcDocHai;
  final double pcKhac;
  final double chenhLechBaoLuu;
  final bool hasHoSo;
  final bool isMe;

  const _StaffSalaryProfile({
    required this.gvId,
    required this.userId,
    required this.fullName,
    required this.normName,
    required this.departmentName,
    required this.highestPosition,
    required this.roleCode,
    required this.isTpt,
    required this.mainSubject,
    required this.crossSubjects,
    required this.ngachCode,
    required this.hangTen,
    required this.bac,
    required this.hsl,
    required this.ngayHuongNgach,
    required this.mocTinhLuongSau,
    required this.ngayTuyenDung,
    required this.ngayVaoNganh,
    required this.ngayBhxh,
    required this.ngayHuongTtn,
    required this.pcUuDai,
    required this.pcThamNien,
    required this.pcVuotKhung,
    required this.pcThuHut,
    required this.pcDacBiet,
    required this.pcDacThu,
    required this.pcKiemNhiem,
    required this.pcCongVu,
    required this.pcChucVu,
    required this.pcKhuVuc,
    required this.pcTrachNhiem,
    required this.pcDocHai,
    required this.pcKhac,
    required this.chenhLechBaoLuu,
    required this.hasHoSo,
    required this.isMe,
  });

  factory _StaffSalaryProfile.fromMap(Map<String, dynamic> m) {
    double toD(dynamic v) {
      if (v is num) return v.toDouble();
      return double.tryParse((v ?? '').toString().replaceAll(',', '.')) ?? 0.0;
    }

    int toI(dynamic v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse((v ?? '').toString()) ?? 0;
    }

    final rawCross = m['crossSubjects'];
    final cross = rawCross is List
        ? rawCross
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    return _StaffSalaryProfile(
      gvId: (m['gvId'] ?? '').toString().trim(),
      userId: (m['userId'] ?? '').toString().trim(),
      fullName: (m['fullName'] ?? '').toString().trim(),
      normName: (m['normName'] ?? '').toString().trim(),
      departmentName: (m['departmentName'] ?? '').toString().trim(),
      highestPosition: (m['highestPosition'] ?? '').toString().trim(),
      roleCode: (m['roleCode'] ?? '').toString().trim(),
      isTpt: m['isTpt'] == true,
      mainSubject: (m['mainSubject'] ?? '').toString().trim(),
      crossSubjects: cross,
      ngachCode: (m['ngachCode'] ?? '').toString().trim(),
      hangTen: (m['hangTen'] ?? '').toString().trim(),
      bac: toI(m['bac']),
      hsl: toD(m['hsl']),
      ngayHuongNgach: (m['ngayHuongNgach'] ?? '').toString().trim(),
      mocTinhLuongSau: (m['mocTinhLuongSau'] ?? '').toString().trim(),
      ngayTuyenDung: (m['ngayTuyenDung'] ?? '').toString().trim(),
      ngayVaoNganh: (m['ngayVaoNganh'] ?? '').toString().trim(),
      ngayBhxh: (m['ngayBhxh'] ?? '').toString().trim(),
      ngayHuongTtn: (m['ngayHuongTtn'] ?? '').toString().trim(),
      pcUuDai: toD(m['pcUuDai']),
      pcThamNien: toD(m['pcThamNien']),
      pcVuotKhung: toD(m['pcVuotKhung']),
      pcThuHut: toD(m['pcThuHut']),
      pcDacBiet: toD(m['pcDacBiet']),
      pcDacThu: toD(m['pcDacThu']),
      pcKiemNhiem: toD(m['pcKiemNhiem']),
      pcCongVu: toD(m['pcCongVu']),
      pcChucVu: toD(m['pcChucVu']),
      pcKhuVuc: toD(m['pcKhuVuc']),
      pcTrachNhiem: toD(m['pcTrachNhiem']),
      pcDocHai: toD(m['pcDocHai']),
      pcKhac: toD(m['pcKhac']),
      chenhLechBaoLuu: toD(m['chenhLechBaoLuu']),
      hasHoSo: m['hasHoSo'] == true,
      isMe: m['isMe'] == true,
    );
  }

  String get overrideKey => gvId.isNotEmpty ? gvId : normName;

  String get roleDisplay {
    switch (roleCode) {
      case 'HT':
        return 'Hiệu trưởng';
      case 'PHT':
        return 'Phó Hiệu trưởng';
      case 'TPT':
        return 'Tổng phụ trách Đội';
      case 'TT':
        return 'Tổ trưởng CM';
      case 'TP':
        return 'Tổ phó CM';
      default:
        return highestPosition.isNotEmpty ? highestPosition : 'Giáo viên';
    }
  }
}

class _TeacherSalaryOverride {
  /// Âm = nâng lương trước hạn (-6, -12), Dương = chậm / kéo dài (+6, +12)
  final int raiseShiftMonths;
  final String customRaiseDate; // dd/MM/yyyy hoặc yyyy-MM-dd
  final double? customNextHsl;
  final int seniorityPauseMonths; // số tháng không tính thâm niên (tập sự, nghỉ không lương...)
  final String note;

  const _TeacherSalaryOverride({
    this.raiseShiftMonths = 0,
    this.customRaiseDate = '',
    this.customNextHsl,
    this.seniorityPauseMonths = 0,
    this.note = '',
  });

  bool get isEmpty =>
      raiseShiftMonths == 0 &&
      customRaiseDate.trim().isEmpty &&
      (customNextHsl == null || customNextHsl! <= 0) &&
      seniorityPauseMonths == 0 &&
      note.trim().isEmpty;

  String get shortBadge {
    if (customRaiseDate.trim().isNotEmpty) return 'Mốc riêng';
    if (raiseShiftMonths < 0) return 'Trước hạn ${raiseShiftMonths}th';
    if (raiseShiftMonths > 0) return 'Chậm +${raiseShiftMonths}th';
    if (seniorityPauseMonths > 0) return 'Gián đoạn TN ${seniorityPauseMonths}th';
    if (customNextHsl != null && customNextHsl! > 0) return 'HSL sau ${customNextHsl!.toStringAsFixed(2)}';
    return 'Đã điều chỉnh';
  }

  Map<String, dynamic> toMap() => {
        'raiseShiftMonths': raiseShiftMonths,
        'customRaiseDate': customRaiseDate,
        'customNextHsl': customNextHsl,
        'seniorityPauseMonths': seniorityPauseMonths,
        'note': note,
      };

  factory _TeacherSalaryOverride.fromMap(Map<String, dynamic> m) {
    return _TeacherSalaryOverride(
      raiseShiftMonths: (m['raiseShiftMonths'] is num)
          ? (m['raiseShiftMonths'] as num).toInt()
          : 0,
      customRaiseDate: (m['customRaiseDate'] ?? '').toString().trim(),
      customNextHsl: (m['customNextHsl'] is num)
          ? (m['customNextHsl'] as num).toDouble()
          : double.tryParse((m['customNextHsl'] ?? '').toString()),
      seniorityPauseMonths: (m['seniorityPauseMonths'] is num)
          ? (m['seniorityPauseMonths'] as num).toInt()
          : 0,
      note: (m['note'] ?? '').toString().trim(),
    );
  }
}

class _SchoolYearSalaryPhase {
  final String fromLabel; // e.g. T9/2025
  final String toLabel; // e.g. T2/2026
  final int monthCount;
  final double hsl;
  final double pcTn;
  final double pcVk;
  final double baseSalary;
  final double totalHs;
  final double monthlyAmount;

  const _SchoolYearSalaryPhase({
    required this.fromLabel,
    required this.toLabel,
    required this.monthCount,
    required this.hsl,
    required this.pcTn,
    required this.pcVk,
    required this.baseSalary,
    required this.totalHs,
    required this.monthlyAmount,
  });

  double get phaseTotal => monthlyAmount * monthCount;
}

class _StatutoryAnalysis {
  final int maxStep;
  final int cycleYears;
  final bool isAtMaxStep;
  final DateTime? nextRaiseDate;
  final int? daysUntilRaise;
  final String raiseTargetLabel;
  final DateTime? seniorityStartDate;
  final int completedSeniorityYears;
  final int legalSeniorityPct;
  final bool hasSeniorityMismatch;
  final DateTime? nextSeniorityDate;
  final int? daysUntilSeniority;
  final double baseHsForPct;
  final double totalHs;
  final double estimatedMonthlySalary;
  final double total12MonthSalary;
  final String schoolYearLabel;
  final List<_SchoolYearSalaryPhase> phases;
  final double estimatedOvertimePerPeriod;

  const _StatutoryAnalysis({
    required this.maxStep,
    required this.cycleYears,
    required this.isAtMaxStep,
    required this.nextRaiseDate,
    required this.daysUntilRaise,
    required this.raiseTargetLabel,
    required this.seniorityStartDate,
    required this.completedSeniorityYears,
    required this.legalSeniorityPct,
    required this.hasSeniorityMismatch,
    required this.nextSeniorityDate,
    required this.daysUntilSeniority,
    required this.baseHsForPct,
    required this.totalHs,
    required this.estimatedMonthlySalary,
    required this.total12MonthSalary,
    required this.schoolYearLabel,
    required this.phases,
    required this.estimatedOvertimePerPeriod,
  });

  bool get isRaiseOverdue => daysUntilRaise != null && daysUntilRaise! < 0;
  bool get isRaiseDueSoon =>
      daysUntilRaise != null && daysUntilRaise! >= 0 && daysUntilRaise! <= 90;
  bool get needsAttention =>
      isRaiseOverdue || isRaiseDueSoon || hasSeniorityMismatch;
}

class SalaryAllowanceScreen extends StatefulWidget {
  final int openTrigger;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback? onOpenVnEduWeb;

  const SalaryAllowanceScreen({
    super.key,
    required this.openTrigger,
    required this.onBridgeCall,
    this.onOpenVnEduWeb,
  });

  @override
  State<SalaryAllowanceScreen> createState() => _SalaryAllowanceScreenState();
}

class _SalaryAllowanceScreenState extends State<SalaryAllowanceScreen>
    with SingleTickerProviderStateMixin {
  static const String _kCacheKey = 'salary_allowance_staff_cache_v1';
  static const String _kBaseSalaryKey = 'salary_allowance_base_salary_v1';
  static const String _kNewBaseSalaryKey = 'salary_allowance_new_base_salary_v1';
  static const String _kNewBaseSalaryDateKey = 'salary_allowance_new_base_date_v1';
  static const String _kWeeklyQuotaKey = 'salary_allowance_weekly_quota_v1';
  static const String _kOverridesKey = 'salary_allowance_overrides_v1';

  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = false;
  String? _error;
  String _schoolName = '';
  int _fetchedAtMs = 0;
  double _baseSalary = 2530000;
  double _newBaseSalary = 0; // nếu tăng lương cơ sở giữa năm học
  String _newBaseSalaryDate = ''; // dd/MM/yyyy
  int _weeklyQuota = 20;
  String _filterMode = 'all'; // all, due, seniority, role, custom
  String _searchQuery = '';
  List<_StaffSalaryProfile> _staff = [];
  Map<String, _TeacherSalaryOverride> _overrides = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadCachedData();
  }

  @override
  void didUpdateWidget(covariant SalaryAllowanceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && _staff.isEmpty) {
      _syncFromVnEdu(force: false);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCachedData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedBase = prefs.getDouble(_kBaseSalaryKey);
      final savedNewBase = prefs.getDouble(_kNewBaseSalaryKey);
      final savedNewDate = prefs.getString(_kNewBaseSalaryDateKey);
      final savedQuota = prefs.getInt(_kWeeklyQuotaKey);
      final raw = prefs.getString(_kCacheKey);
      final rawOv = prefs.getString(_kOverridesKey);

      if (savedBase != null && savedBase >= 1000000) {
        _baseSalary = savedBase;
      }
      if (savedNewBase != null && savedNewBase >= 1000000) {
        _newBaseSalary = savedNewBase;
      }
      if (savedNewDate != null && savedNewDate.isNotEmpty) {
        _newBaseSalaryDate = savedNewDate;
      }
      if (savedQuota != null && savedQuota >= 10 && savedQuota <= 30) {
        _weeklyQuota = savedQuota;
      }
      if (rawOv != null && rawOv.isNotEmpty) {
        final decOv = jsonDecode(rawOv);
        if (decOv is Map) {
          final map = <String, _TeacherSalaryOverride>{};
          decOv.forEach((k, v) {
            if (v is Map) {
              final ov = _TeacherSalaryOverride.fromMap(Map<String, dynamic>.from(v));
              if (!ov.isEmpty) map[k.toString()] = ov;
            }
          });
          _overrides = map;
        }
      }
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _applyPayload(decoded, updateBaseIfUnset: savedBase == null);
        }
      }
      if (mounted) setState(() {});
      if (_staff.isEmpty) {
        await _syncFromVnEdu(force: false);
      }
    } catch (_) {}
  }

  Future<void> _persistOverrides() async {
    final map = <String, dynamic>{};
    _overrides.forEach((k, v) {
      if (!v.isEmpty) map[k] = v.toMap();
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kOverridesKey, jsonEncode(map));
    try {
      await widget.onBridgeCall('MOBILE_SAVE_SALARY_OVERRIDES', map);
    } catch (_) {}
  }

  void _applyPayload(Map<String, dynamic> data, {bool updateBaseIfUnset = false}) {
    final list = data['staff'];
    final parsed = <_StaffSalaryProfile>[];
    if (list is List) {
      for (final item in list) {
        if (item is Map) {
          final p = _StaffSalaryProfile.fromMap(Map<String, dynamic>.from(item));
          if (p.fullName.isNotEmpty) parsed.add(p);
        }
      }
    }
    parsed.sort((a, b) {
      if (a.isMe != b.isMe) return a.isMe ? -1 : 1;
      return a.fullName.compareTo(b.fullName);
    });
    _staff = parsed;
    _schoolName = (data['schoolName'] ?? '').toString().trim();
    _fetchedAtMs = (data['fetchedAt'] is num) ? (data['fetchedAt'] as num).toInt() : 0;
    if (updateBaseIfUnset && data['baseSalary'] is num) {
      final b = (data['baseSalary'] as num).toDouble();
      if (b >= 1000000) _baseSalary = b;
    }
  }

  Future<void> _syncFromVnEdu({required bool force}) async {
    if (_loading) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.onBridgeCall(
        'MOBILE_FETCH_STAFF_PROFILES',
        {'force': force},
      );
      if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
      if (res['ok'] == true) {
        _applyPayload(res);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kCacheKey, jsonEncode(res));
        setState(() {
          _loading = false;
          _error = null;
        });
        if (force && mounted) {
          final hoSoCnt = _staff.where((s) => s.hasHoSo).length;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Đã đồng bộ ${_staff.length} nhân sự ($hoSoCnt có hồ sơ lương) từ vnEdu',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        setState(() {
          _loading = false;
          _error = (res['error'] ??
                  'Không thể tải hồ sơ lương từ vnEdu. Hãy mở tab vnEdu để đảm bảo đã đăng nhập.')
              .toString();
        });
      }
    } catch (e) {
      if (mounted && AppSharedDataStore.instance.sessionEpoch == reqEpoch) {
        setState(() {
          _loading = false;
          _error = 'Lỗi kết nối vnEdu: $e';
        });
      }
    } finally {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  DateTime? _parseVnDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
    if (iso != null) {
      final y = int.tryParse(iso.group(1)!);
      final m = int.tryParse(iso.group(2)!);
      final d = int.tryParse(iso.group(3)!);
      if (y != null && m != null && d != null && y >= 1950 && y <= 2100) {
        return DateTime(y, m, d);
      }
    }
    final dmy = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})').firstMatch(s);
    if (dmy != null) {
      final d = int.tryParse(dmy.group(1)!);
      final m = int.tryParse(dmy.group(2)!);
      final y = int.tryParse(dmy.group(3)!);
      if (y != null && m != null && d != null && y >= 1950 && y <= 2100) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }

  DateTime _addMonths(DateTime dt, int months) {
    final totalMonths = dt.year * 12 + (dt.month - 1) + months;
    final ny = totalMonths ~/ 12;
    final nm = (totalMonths % 12) + 1;
    final lastDay = DateTime(ny, nm + 1, 0).day;
    final nd = dt.day > lastDay ? lastDay : dt.day;
    return DateTime(ny, nm, nd);
  }

  int _fullYearsBetween(DateTime start, DateTime end) {
    int years = end.year - start.year;
    if (end.month < start.month ||
        (end.month == start.month && end.day < start.day)) {
      years--;
    }
    return years < 0 ? 0 : years;
  }

  _StatutoryAnalysis _analyze(_StaffSalaryProfile p) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final ov = _overrides[p.overrideKey];

    final hangLower = p.hangTen.toLowerCase();
    final ngachUpper = p.ngachCode.toUpperCase();

    final bool isHang3 = hangLower.contains('iii') ||
        ngachUpper.endsWith('.12') ||
        ngachUpper.endsWith('.32') ||
        ngachUpper.endsWith('.29') ||
        ngachUpper.endsWith('.15') ||
        ngachUpper.endsWith('.26');
    final int maxStep = isHang3 ? 9 : 8;
    final double stepDelta = isHang3 ? 0.33 : 0.34;
    final bool is2YearCycle =
        ngachUpper.startsWith('01.004') || ngachUpper.startsWith('01.005');
    final int cycleYears = is2YearCycle ? 2 : 3;
    final bool isAtMaxStep = p.bac >= maxStep && p.bac > 0;

    final int shiftMonths = ov?.raiseShiftMonths ?? 0;
    final DateTime? customRaiseDt =
        (ov != null && ov.customRaiseDate.isNotEmpty)
            ? _parseVnDate(ov.customRaiseDate)
            : null;
    final DateTime? ngayHuong = _parseVnDate(p.ngayHuongNgach);
    DateTime? nextRaise = customRaiseDt ?? _parseVnDate(p.mocTinhLuongSau);

    if (nextRaise == null && ngayHuong != null) {
      final baseMonths = (isAtMaxStep && p.pcVuotKhung >= 5) ? 12 : (cycleYears * 12);
      nextRaise = _addMonths(ngayHuong, baseMonths + shiftMonths);
    } else if (nextRaise != null && customRaiseDt == null && shiftMonths != 0) {
      nextRaise = _addMonths(nextRaise, shiftMonths);
    }

    String raiseLabel = isAtMaxStep
        ? (p.pcVuotKhung >= 5
            ? 'Tăng TNVK lên ${(p.pcVuotKhung + 1).toInt()}%'
            : 'Hưởng TNVK 5%')
        : (p.bac > 0 ? 'Nâng lên Bậc ${p.bac + 1}' : 'Nâng bậc lương');
    if (shiftMonths < 0) {
      raiseLabel = '$raiseLabel (Trước hạn ${-shiftMonths}th)';
    } else if (shiftMonths > 0) {
      raiseLabel = '$raiseLabel (Kéo dài +${shiftMonths}th)';
    }

    final int? daysUntilRaise =
        nextRaise != null ? nextRaise.difference(today).inDays : null;

    // Thâm niên nhà giáo theo NĐ 77/2021/NĐ-CP (+ gián đoạn nếu có)
    final DateTime? rawSenStart = _parseVnDate(p.ngayVaoNganh) ??
        _parseVnDate(p.ngayHuongTtn) ??
        _parseVnDate(p.ngayTuyenDung) ??
        _parseVnDate(p.ngayBhxh);
    final int senPause = ov?.seniorityPauseMonths ?? 0;
    final DateTime? senStart =
        rawSenStart != null ? _addMonths(rawSenStart, senPause) : null;

    int completedYears = 0;
    int legalSenPct = 0;
    DateTime? nextSenDate;
    int? daysUntilSen;
    if (senStart != null) {
      completedYears = _fullYearsBetween(senStart, today);
      legalSenPct = completedYears >= 5 ? completedYears.clamp(5, 45) : 0;
      final targetYear = completedYears < 5 ? 5 : completedYears + 1;
      nextSenDate = _addMonths(senStart, targetYear * 12);
      daysUntilSen = nextSenDate.difference(today).inDays;
    }
    final bool senMismatch = p.hasHoSo &&
        legalSenPct > 0 &&
        (legalSenPct - p.pcThamNien).abs() >= 1.0;

    // Lương tháng hiện tại
    double calcTotalHs(double h, double tn, double vk) {
      final b = h + p.pcChucVu + h * (vk / 100.0);
      final pct = tn + p.pcUuDai + p.pcThuHut + p.pcDacBiet + p.pcDacThu;
      return b * (1.0 + pct / 100.0) +
          p.pcKhuVuc +
          p.pcTrachNhiem +
          p.pcDocHai +
          p.pcKhac +
          p.chenhLechBaoLuu;
    }

    final double baseHsForPct =
        p.hsl + p.pcChucVu + p.hsl * (p.pcVuotKhung / 100.0);
    final double totalHs = calcTotalHs(p.hsl, p.pcThamNien, p.pcVuotKhung);
    final double estMonthly = totalHs * _baseSalary;

    // Tính Tổng tiền lương 12 tháng trong năm học (T9 năm trước -> T8 năm sau) theo từng tháng
    // (Điều 5 Thông tư 21/2025/TT-BGDĐT)
    final int syStartYear = now.month >= 9 ? now.year : (now.year - 1);
    final String syLabel = '$syStartYear–${syStartYear + 1}';
    final DateTime? newBaseDt =
        (_newBaseSalary >= 1000000 && _newBaseSalaryDate.isNotEmpty)
            ? _parseVnDate(_newBaseSalaryDate)
            : null;
    final double? customNextHsl =
        (ov?.customNextHsl != null && ov!.customNextHsl! > 1.0)
            ? ov.customNextHsl
            : null;

    double sum12 = 0;
    final phases = <_SchoolYearSalaryPhase>[];
    String? curPhaseStart;
    String? curPhaseEnd;
    int curPhaseCount = 0;
    double curPhaseHsl = 0;
    double curPhaseTn = 0;
    double curPhaseVk = 0;
    double curPhaseBase = 0;
    double curPhaseTotalHs = 0;
    double curPhaseMonthly = 0;

    void flushPhase() {
      if (curPhaseCount > 0 && curPhaseStart != null && curPhaseEnd != null) {
        phases.add(_SchoolYearSalaryPhase(
          fromLabel: curPhaseStart!,
          toLabel: curPhaseEnd!,
          monthCount: curPhaseCount,
          hsl: curPhaseHsl,
          pcTn: curPhaseTn,
          pcVk: curPhaseVk,
          baseSalary: curPhaseBase,
          totalHs: curPhaseTotalHs,
          monthlyAmount: curPhaseMonthly,
        ));
      }
    }

    for (int i = 0; i < 12; i++) {
      final mDate = DateTime(syStartYear, 9 + i, 15);
      final mLabel = 'T${mDate.month}/${mDate.year}';

      double mHsl = p.hsl;
      double mVk = p.pcVuotKhung;
      if (ngayHuong != null &&
          mDate.isBefore(DateTime(ngayHuong.year, ngayHuong.month, 1))) {
        if (mVk > 5) {
          mVk = (mVk - 1).clamp(0, 100).toDouble();
        } else if (mVk == 5) {
          mVk = 0;
        } else if (mHsl > 2.34) {
          mHsl = double.parse((mHsl - stepDelta).clamp(1.86, 12.0).toStringAsFixed(2));
        }
      } else if (nextRaise != null &&
          !mDate.isBefore(DateTime(nextRaise.year, nextRaise.month, 1))) {
        if (customNextHsl != null) {
          mHsl = customNextHsl;
        } else if (isAtMaxStep) {
          mVk = mVk >= 5 ? (mVk + 1) : 5;
        } else {
          mHsl = double.parse((mHsl + stepDelta).toStringAsFixed(2));
        }
      }

      double mTn = p.pcThamNien;
      if (senStart != null) {
        final yrsM = _fullYearsBetween(senStart, mDate);
        final legalM = yrsM >= 5 ? yrsM.clamp(5, 45) : 0;
        final diff = legalM - legalSenPct;
        if (diff != 0) {
          mTn = (p.pcThamNien + diff).clamp(0, 45).toDouble();
        }
      }

      double mBaseSal = _baseSalary;
      if (newBaseDt != null &&
          !mDate.isBefore(DateTime(newBaseDt.year, newBaseDt.month, 1))) {
        mBaseSal = _newBaseSalary;
      }

      final mTotalHs = calcTotalHs(mHsl, mTn, mVk);
      final mAmount = mTotalHs * mBaseSal;
      sum12 += mAmount;

      final sameAsPrev = curPhaseCount > 0 &&
          (mHsl - curPhaseHsl).abs() < 0.001 &&
          (mTn - curPhaseTn).abs() < 0.01 &&
          (mVk - curPhaseVk).abs() < 0.01 &&
          (mBaseSal - curPhaseBase).abs() < 1.0;

      if (sameAsPrev) {
        curPhaseCount++;
        curPhaseEnd = mLabel;
      } else {
        flushPhase();
        curPhaseStart = mLabel;
        curPhaseEnd = mLabel;
        curPhaseCount = 1;
        curPhaseHsl = mHsl;
        curPhaseTn = mTn;
        curPhaseVk = mVk;
        curPhaseBase = mBaseSal;
        curPhaseTotalHs = mTotalHs;
        curPhaseMonthly = mAmount;
      }
    }
    flushPhase();

    // Điều 5 Thông tư 21/2025/TT-BGDĐT:
    // Tiền lương 1 tiết dạy = (Tổng tiền lương 12 tháng / (Định mức tuần × 35)) × (35 / 52)
    //                       = Tổng tiền lương 12 tháng / (Định mức tuần × 52)
    // Tiền lương 1 tiết dạy thêm = Tiền lương 1 tiết dạy × 150%
    final double estOvertime =
        (sum12 / (_weeklyQuota * 52.0)) * 1.5;

    return _StatutoryAnalysis(
      maxStep: maxStep,
      cycleYears: cycleYears,
      isAtMaxStep: isAtMaxStep,
      nextRaiseDate: nextRaise,
      daysUntilRaise: daysUntilRaise,
      raiseTargetLabel: raiseLabel,
      seniorityStartDate: senStart,
      completedSeniorityYears: completedYears,
      legalSeniorityPct: legalSenPct,
      hasSeniorityMismatch: senMismatch,
      nextSeniorityDate: nextSenDate,
      daysUntilSeniority: daysUntilSen,
      baseHsForPct: baseHsForPct,
      totalHs: totalHs,
      estimatedMonthlySalary: estMonthly,
      total12MonthSalary: sum12,
      schoolYearLabel: syLabel,
      phases: phases,
      estimatedOvertimePerPeriod: estOvertime,
    );
  }

  String _fmtDate(DateTime? dt) {
    if (dt == null) return 'Chưa có';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    return '$d/$m/${dt.year}';
  }

  String _fmtMoney(double v) {
    final rounded = v.round();
    final s = rounded.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final revIdx = s.length - i;
      buf.write(s[i]);
      if (revIdx > 1 && revIdx % 3 == 1) buf.write('.');
    }
    return '${buf.toString()} đ';
  }

  String _fmtCountdown(int? days) {
    if (days == null) return 'Chưa rõ mốc';
    if (days < 0) return 'Quá hạn ${-days} ngày';
    if (days == 0) return 'Đến hạn hôm nay';
    if (days <= 90) return 'Còn $days ngày';
    final months = (days / 30.4375).floor();
    if (months < 12) return 'Còn ~$months tháng';
    final y = months ~/ 12;
    final m = months % 12;
    return m > 0 ? 'Còn $y năm $m tháng' : 'Còn $y năm';
  }

  Future<void> _showSalarySettingsDialog() async {
    final baseCtrl = TextEditingController(text: _baseSalary.round().toString());
    final newBaseCtrl = TextEditingController(
      text: _newBaseSalary >= 1000000 ? _newBaseSalary.round().toString() : '',
    );
    final newDateCtrl = TextEditingController(text: _newBaseSalaryDate);
    int selectedQuota = _weeklyQuota;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: const Text('Cấu hình lương & thừa giờ (TT 21/2025)'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: baseCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Mức lương cơ sở hiện hành (VNĐ)',
                        helperText: 'NĐ 161/2026/NĐ-CP (từ 01/7/2026): 2.530.000 đ',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Điều chỉnh lương cơ sở giữa năm học (nếu có):',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: newBaseCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'LCS mới (VNĐ)',
                              hintText: 'VD: 2530000',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: newDateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Từ ngày',
                              hintText: '01/07/2026',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Định mức chuẩn TT 99/2026 (tính 1 tiết thừa giờ chia 52 tuần):',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('THPT (18t)'),
                          selected: selectedQuota == 18,
                          onSelected: (_) => setDlgState(() => selectedQuota = 18),
                        ),
                        ChoiceChip(
                          label: const Text('THCS (20t)'),
                          selected: selectedQuota == 20,
                          onSelected: (_) => setDlgState(() => selectedQuota = 20),
                        ),
                        ChoiceChip(
                          label: const Text('Tiểu học (24t)'),
                          selected: selectedQuota == 24,
                          onSelected: (_) => setDlgState(() => selectedQuota = 24),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Lưu'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true) {
      final parsed = double.tryParse(baseCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''));
      if (parsed != null && parsed >= 1000000) _baseSalary = parsed;
      final parsedNew =
          double.tryParse(newBaseCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''));
      _newBaseSalary = (parsedNew != null && parsedNew >= 1000000) ? parsedNew : 0;
      _newBaseSalaryDate = newDateCtrl.text.trim();
      _weeklyQuota = selectedQuota;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_kBaseSalaryKey, _baseSalary);
      await prefs.setDouble(_kNewBaseSalaryKey, _newBaseSalary);
      await prefs.setString(_kNewBaseSalaryDateKey, _newBaseSalaryDate);
      await prefs.setInt(_kWeeklyQuotaKey, _weeklyQuota);
      if (mounted) setState(() {});
    }
    baseCtrl.dispose();
    newBaseCtrl.dispose();
    newDateCtrl.dispose();
  }

  Future<void> _showTeacherOverrideDialog(_StaffSalaryProfile p) async {
    final cur = _overrides[p.overrideKey] ?? const _TeacherSalaryOverride();
    int shiftMonths = cur.raiseShiftMonths;
    final dateCtrl = TextEditingController(text: cur.customRaiseDate);
    final nextHslCtrl = TextEditingController(
      text: cur.customNextHsl != null ? cur.customNextHsl!.toStringAsFixed(2) : '',
    );
    final pauseCtrl = TextEditingController(
      text: cur.seniorityPauseMonths > 0 ? cur.seniorityPauseMonths.toString() : '',
    );
    final noteCtrl = TextEditingController(text: cur.note);

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: Text(
                'Điều chỉnh mốc riêng\n${p.fullName}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Nâng lương trước hạn / chậm (kéo dài):',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in const [
                          MapEntry(-12, 'Trước hạn 12th'),
                          MapEntry(-6, 'Trước hạn 6th'),
                          MapEntry(0, 'Bình thường'),
                          MapEntry(6, 'Chậm +6th'),
                          MapEntry(12, 'Chậm +12th'),
                        ])
                          ChoiceChip(
                            label: Text(entry.value, style: const TextStyle(fontSize: 11.5)),
                            selected: shiftMonths == entry.key,
                            onSelected: (_) => setDlgState(() => shiftMonths = entry.key),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: dateCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Hoặc nhập ngày nâng bậc thực tế (tùy chọn)',
                        hintText: 'dd/MM/yyyy (VD: 01/03/2026)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nextHslCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'HSL sau nâng / chuyển hạng (tùy chọn)',
                        hintText: 'Để trống = tự tăng 1 bậc chuẩn',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: pauseCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Số tháng không tính thâm niên (tập sự/nghỉ KL)',
                        hintText: 'VD: 12',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ghi chú quyết định',
                        hintText: 'VD: QĐ nâng trước hạn 12 tháng',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (!cur.isEmpty)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, 'reset'),
                    child: const Text('Xóa mốc riêng', style: TextStyle(color: Colors.red)),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'cancel'),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'save'),
                  child: const Text('Lưu & Tính lại'),
                ),
              ],
            );
          },
        );
      },
    );

    if (action == 'reset') {
      _overrides.remove(p.overrideKey);
      await _persistOverrides();
      if (mounted) setState(() {});
    } else if (action == 'save') {
      final parsedHsl = double.tryParse(nextHslCtrl.text.trim().replaceAll(',', '.'));
      final parsedPause = int.tryParse(pauseCtrl.text.trim()) ?? 0;
      final nextOv = _TeacherSalaryOverride(
        raiseShiftMonths: shiftMonths,
        customRaiseDate: dateCtrl.text.trim(),
        customNextHsl: (parsedHsl != null && parsedHsl > 1.0) ? parsedHsl : null,
        seniorityPauseMonths: parsedPause.clamp(0, 120),
        note: noteCtrl.text.trim(),
      );
      if (nextOv.isEmpty) {
        _overrides.remove(p.overrideKey);
      } else {
        _overrides[p.overrideKey] = nextOv;
      }
      await _persistOverrides();
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã lưu mốc điều chỉnh & đồng bộ sang Thừa giờ toàn trường'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }

    dateCtrl.dispose();
    nextHslCtrl.dispose();
    pauseCtrl.dispose();
    noteCtrl.dispose();
  }

  void _copySummary(_StaffSalaryProfile p, _StatutoryAnalysis a) {
    final buf = StringBuffer()
      ..writeln('HỒ SƠ LƯƠNG & CHẾ ĐỘ — ${p.fullName}')
      ..writeln('• Chức vụ / Tổ: ${p.roleDisplay}${p.departmentName.isNotEmpty ? ' • ${p.departmentName}' : ''}')
      ..writeln('• Ngạch / Hạng / Bậc: ${p.hangTen.isNotEmpty ? p.hangTen : p.ngachCode} (${p.ngachCode}) — Bậc ${p.bac}/${a.maxStep} — HSL: ${p.hsl.toStringAsFixed(2)}')
      ..writeln('• Mốc nâng lương (${a.raiseTargetLabel}): ${_fmtDate(a.nextRaiseDate)} (${_fmtCountdown(a.daysUntilRaise)})')
      ..writeln('• Thâm niên nhà giáo: Hồ sơ ${p.pcThamNien.toStringAsFixed(0)}% | Theo NĐ 77/2021 (${a.completedSeniorityYears} năm): ${a.legalSeniorityPct}%')
      ..writeln('• Tổng lương 12 tháng năm học ${a.schoolYearLabel}: ${_fmtMoney(a.total12MonthSalary)}');
    for (final ph in a.phases) {
      final range = ph.fromLabel == ph.toLabel ? ph.fromLabel : '${ph.fromLabel}–${ph.toLabel}';
      buf.writeln('   - $range (${ph.monthCount}th): HSL ${ph.hsl.toStringAsFixed(2)}, TN ${ph.pcTn.toInt()}% → ${_fmtMoney(ph.monthlyAmount)}/th');
    }
    buf.writeln('• Đơn giá 1 tiết dạy thêm (150%, $_weeklyQuota t/tuần, TT 21/2025): ${_fmtMoney(a.estimatedOvertimePerPeriod)}');

    Clipboard.setData(ClipboardData(text: buf.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã sao chép tóm tắt hồ sơ lương & chế độ'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showTeacherDetailSheet(_StaffSalaryProfile p) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final a = _analyze(p);
            return DraggableScrollableSheet(
              initialChildSize: 0.82,
              minChildSize: 0.5,
              maxChildSize: 0.95,
              expand: false,
              builder: (_, scrollCtrl) {
                return ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.fullName,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${p.roleDisplay}${p.departmentName.isNotEmpty ? ' • ${p.departmentName}' : ''}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark ? Colors.white70 : Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Điều chỉnh mốc tăng trước hạn / chậm lương',
                          onPressed: () async {
                            await _showTeacherOverrideDialog(p);
                            setSheetState(() {});
                          },
                          icon: const Icon(Icons.edit_calendar_rounded),
                        ),
                        IconButton(
                          tooltip: 'Sao chép tóm tắt',
                          onPressed: () => _copySummary(p, a),
                          icon: const Icon(Icons.copy_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _buildProfileDetailBody(
                      p,
                      a,
                      isDark,
                      onEditOverride: () async {
                        await _showTeacherOverrideDialog(p);
                        setSheetState(() {});
                      },
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildProfileDetailBody(
    _StaffSalaryProfile p,
    _StatutoryAnalysis a,
    bool isDark, {
    VoidCallback? onEditOverride,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cardBg = theme.cardTheme.color ?? cs.surface;
    final borderCol = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
    final ov = _overrides[p.overrideKey];

    Color raiseColor = const Color(0xFF059669);
    if (a.isRaiseOverdue) {
      raiseColor = const Color(0xFFDC2626);
    } else if (a.isRaiseDueSoon) {
      raiseColor = const Color(0xFFD97706);
    }

    final allowances = <MapEntry<String, String>>[
      if (p.pcUuDai > 0) MapEntry('Phụ cấp ưu đãi nghề', '${p.pcUuDai.toStringAsFixed(0)}%'),
      if (p.pcThamNien > 0) MapEntry('Phụ cấp thâm niên (vnEdu)', '${p.pcThamNien.toStringAsFixed(0)}%'),
      if (p.pcVuotKhung > 0) MapEntry('Thâm niên vượt khung (TNVK)', '${p.pcVuotKhung.toStringAsFixed(0)}%'),
      if (p.pcChucVu > 0) MapEntry('Phụ cấp chức vụ', 'HS ${p.pcChucVu.toStringAsFixed(2)}'),
      if (p.pcKhuVuc > 0) MapEntry('Phụ cấp khu vực', 'HS ${p.pcKhuVuc.toStringAsFixed(2)}'),
      if (p.pcThuHut > 0) MapEntry('Phụ cấp thu hút', '${p.pcThuHut.toStringAsFixed(0)}%'),
      if (p.pcDacBiet > 0) MapEntry('Phụ cấp đặc biệt', '${p.pcDacBiet.toStringAsFixed(0)}%'),
      if (p.pcDacThu > 0) MapEntry('Phụ cấp đặc thù', '${p.pcDacThu.toStringAsFixed(0)}%'),
      if (p.pcTrachNhiem > 0) MapEntry('Phụ cấp trách nhiệm', 'HS ${p.pcTrachNhiem.toStringAsFixed(2)}'),
      if (p.pcDocHai > 0) MapEntry('Phụ cấp độc hại', 'HS ${p.pcDocHai.toStringAsFixed(2)}'),
      if (p.pcKiemNhiem > 0) MapEntry('Phụ cấp kiêm nhiệm', '${p.pcKiemNhiem.toStringAsFixed(0)}%'),
      if (p.pcCongVu > 0) MapEntry('Phụ cấp công vụ', '${p.pcCongVu.toStringAsFixed(0)}%'),
      if (p.pcKhac > 0) MapEntry('Phụ cấp khác', 'HS ${p.pcKhac.toStringAsFixed(2)}'),
      if (p.chenhLechBaoLuu > 0)
        MapEntry('Chênh lệch bảo lưu', 'HS ${p.chenhLechBaoLuu.toStringAsFixed(2)}'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Nhắc nhở nâng lương & thâm niên theo luật
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Nhắc hạn theo quy định pháp luật',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onEditOverride ?? () => _showTeacherOverrideDialog(p),
                    icon: const Icon(Icons.edit_calendar_rounded, size: 15),
                    label: Text(ov != null && !ov.isEmpty ? ov.shortBadge : 'Mốc riêng'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              if (ov != null && ov.note.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Ghi chú QĐ: ${ov.note}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Color(0xFF0284C7),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              _infoBanner(
                icon: a.isRaiseOverdue
                    ? Icons.warning_amber_rounded
                    : Icons.event_repeat_rounded,
                color: raiseColor,
                title: '${a.raiseTargetLabel} (TT 08/2013/TT-BNV)',
                subtitle:
                    'Mốc dự kiến: ${_fmtDate(a.nextRaiseDate)} • ${_fmtCountdown(a.daysUntilRaise)}\n'
                    'Ngày hưởng bậc hiện tại: ${p.ngayHuongNgach.isNotEmpty ? p.ngayHuongNgach : "Chưa cập nhật"} (chu kỳ ${a.cycleYears} năm)',
              ),
              const SizedBox(height: 10),
              _infoBanner(
                icon: a.hasSeniorityMismatch
                    ? Icons.error_outline_rounded
                    : Icons.workspace_premium_rounded,
                color: a.hasSeniorityMismatch
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF0284C7),
                title: a.hasSeniorityMismatch
                    ? 'Cảnh báo lệch phụ cấp thâm niên (NĐ 77/2021)'
                    : 'Phụ cấp thâm niên nhà giáo (NĐ 77/2021/NĐ-CP)',
                subtitle: a.seniorityStartDate == null
                    ? 'Chưa có ngày vào ngành / tuyển dụng trên hồ sơ vnEdu.'
                    : 'Đang ghi trên vnEdu: ${p.pcThamNien.toStringAsFixed(0)}% • Theo luật (${a.completedSeniorityYears} năm từ ${_fmtDate(a.seniorityStartDate)}): ${a.legalSeniorityPct}%\n'
                        'Mốc tăng tiếp theo: ${_fmtDate(a.nextSeniorityDate)} (${_fmtCountdown(a.daysUntilSeniority)})',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Bảng tách lương 12 tháng năm học (Điều 5 TT 21/2025/TT-BGDĐT)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Lương 12 tháng năm học ${a.schoolYearLabel}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _showSalarySettingsDialog,
                    icon: const Icon(Icons.tune_rounded, size: 15),
                    label: Text('LCS ${_fmtMoney(_baseSalary)}'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _metricPill(
                    'Hạng / Mã ngạch',
                    '${p.hangTen.isNotEmpty ? p.hangTen : "—"}${p.ngachCode.isNotEmpty ? " (${p.ngachCode})" : ""}',
                    isDark,
                  ),
                  _metricPill(
                    'Bậc / HSL hiện tại',
                    'Bậc ${p.bac}/${a.maxStep} • HS ${p.hsl.toStringAsFixed(2)}',
                    isDark,
                  ),
                  if (p.mainSubject.isNotEmpty)
                    _metricPill('Môn chính', p.mainSubject, isDark),
                  if (p.crossSubjects.isNotEmpty)
                    _metricPill('Kiêm dạy', p.crossSubjects.join(', '), isDark),
                ],
              ),
              const SizedBox(height: 10),
              ...a.phases.map((ph) {
                final range = ph.fromLabel == ph.toLabel
                    ? ph.fromLabel
                    : '${ph.fromLabel} – ${ph.toLabel}';
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderCol),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$range (${ph.monthCount} tháng)',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'HSL ${ph.hsl.toStringAsFixed(2)} • TN ${ph.pcTn.toInt()}%${ph.pcVk > 0 ? " • VK ${ph.pcVk.toInt()}%" : ""} • Tổng HS ${ph.totalHs.toStringAsFixed(3)}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${_fmtMoney(ph.monthlyAmount)}/th',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF059669),
                            ),
                          ),
                          Text(
                            'Cộng: ${_fmtMoney(ph.phaseTotal)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _highlightAmountCard(
                      label: 'Tổng lương 12 tháng',
                      value: _fmtMoney(a.total12MonthSalary),
                      sub: 'Hiện tại: ${_fmtMoney(a.estimatedMonthlySalary)}/th',
                      color: const Color(0xFF059669),
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _highlightAmountCard(
                      label: '1 tiết thừa giờ (150%)',
                      value: _fmtMoney(a.estimatedOvertimePerPeriod),
                      sub: 'TT 21/2025 • $_weeklyQuota t × 52 tuần',
                      color: const Color(0xFF7C3AED),
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Chi tiết các khoản phụ cấp
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Chi tiết phụ cấp trên hồ sơ vnEdu',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              if (allowances.isEmpty)
                Text(
                  'Hồ sơ chưa khai báo khoản phụ cấp nào trên vnEdu.',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                )
              else
                ...allowances.map(
                  (e) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(e.key, style: const TextStyle(fontSize: 13)),
                        ),
                        Text(
                          e.value,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoBanner({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 3),
                Text(subtitle, style: const TextStyle(fontSize: 12.5, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricPill(String label, String value, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(8),
      ),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white70 : Colors.black87,
          ),
          children: [
            TextSpan(text: '$label: '),
            TextSpan(
              text: value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _highlightAmountCard({
    required String label,
    required String value,
    required String sub,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            style: TextStyle(
              fontSize: 10.5,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMyTab(bool isDark) {
    final myProfile = _staff.cast<_StaffSalaryProfile?>().firstWhere(
          (s) => s?.isMe == true,
          orElse: () => _staff.isNotEmpty ? _staff.first : null,
        );

    if (myProfile == null) {
      return _buildEmptyState(isDark);
    }

    final a = _analyze(myProfile);
    return RefreshIndicator(
      onRefresh: () => _syncFromVnEdu(force: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF059669), Color(0xFF0D9488)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                  child: const Icon(Icons.person_rounded, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        myProfile.fullName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${myProfile.roleDisplay}${myProfile.departmentName.isNotEmpty ? " • ${myProfile.departmentName}" : ""}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Sao chép tóm tắt',
                  onPressed: () => _copySummary(myProfile, a),
                  icon: const Icon(Icons.copy_rounded, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildProfileDetailBody(myProfile, a, isDark),
        ],
      ),
    );
  }

  Widget _buildSchoolTab(bool isDark) {
    if (_staff.isEmpty) return _buildEmptyState(isDark);

    final analyzed = _staff.map((p) => MapEntry(p, _analyze(p))).toList();
    final dueCount =
        analyzed.where((e) => e.value.isRaiseOverdue || e.value.isRaiseDueSoon).length;
    final senMismatchCount =
        analyzed.where((e) => e.value.hasSeniorityMismatch).length;
    final hasHslCount = analyzed.where((e) => e.key.hsl > 0).length;
    final customCount = analyzed
        .where((e) => _overrides[e.key.overrideKey] != null && !_overrides[e.key.overrideKey]!.isEmpty)
        .length;

    final q = _searchQuery.trim().toLowerCase();
    final filtered = analyzed.where((entry) {
      final p = entry.key;
      final a = entry.value;
      if (_filterMode == 'due' && !(a.isRaiseOverdue || a.isRaiseDueSoon)) {
        return false;
      }
      if (_filterMode == 'seniority' && !a.hasSeniorityMismatch) {
        return false;
      }
      if (_filterMode == 'role' && p.roleCode.isEmpty && !p.isTpt) {
        return false;
      }
      if (_filterMode == 'custom' &&
          (_overrides[p.overrideKey] == null || _overrides[p.overrideKey]!.isEmpty)) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${p.fullName} ${p.departmentName} ${p.roleDisplay} ${p.hangTen} ${p.mainSubject}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _syncFromVnEdu(force: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          Row(
            children: [
              _kpiBox('Tổng GV', '${_staff.length}', const Color(0xFF0284C7), isDark),
              const SizedBox(width: 8),
              _kpiBox('Có HSL', '$hasHslCount', const Color(0xFF059669), isDark),
              const SizedBox(width: 8),
              _kpiBox('Sắp/Quá hạn', '$dueCount', const Color(0xFFD97706), isDark),
              const SizedBox(width: 8),
              _kpiBox('Lệch TN', '$senMismatchCount', const Color(0xFFDC2626), isDark),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _searchQuery = v),
            decoration: InputDecoration(
              hintText: 'Tìm giáo viên, tổ chuyên môn, chức vụ...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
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
                _filterChip('Tất cả (${_staff.length})', 'all'),
                const SizedBox(width: 6),
                _filterChip('Sắp nâng lương ($dueCount)', 'due'),
                const SizedBox(width: 6),
                _filterChip('Lệch thâm niên ($senMismatchCount)', 'seniority'),
                const SizedBox(width: 6),
                _filterChip('Mốc riêng ($customCount)', 'custom'),
                const SizedBox(width: 6),
                _filterChip('Chức vụ / TPT', 'role'),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  'Không có giáo viên nào khớp bộ lọc.',
                  style: TextStyle(
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
              ),
            )
          else
            ...filtered.map((entry) => _buildStaffCard(entry.key, entry.value, isDark)),
        ],
      ),
    );
  }

  Widget _kpiBox(String label, String val, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.16 : 0.09),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              val,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String label, String mode) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: _filterMode == mode,
      onSelected: (_) => setState(() => _filterMode = mode),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildStaffCard(
    _StaffSalaryProfile p,
    _StatutoryAnalysis a,
    bool isDark,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cardBg = theme.cardTheme.color ?? cs.surface;
    final borderCol = a.needsAttention
        ? const Color(0xFFD97706).withValues(alpha: 0.5)
        : cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
    final ov = _overrides[p.overrideKey];

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderCol),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _showTeacherDetailSheet(p),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.fullName,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (p.hsl > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF059669).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'HS ${p.hsl.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${p.roleDisplay}${p.departmentName.isNotEmpty ? " • ${p.departmentName}" : ""}${p.hangTen.isNotEmpty ? " • ${p.hangTen} B${p.bac}" : ""}',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white70 : Colors.black54,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (ov != null && !ov.isEmpty)
                    _statusBadge(ov.shortBadge, const Color(0xFF0284C7)),
                  if (a.isRaiseOverdue)
                    _statusBadge('Quá hạn nâng lương', const Color(0xFFDC2626))
                  else if (a.isRaiseDueSoon)
                    _statusBadge(
                      'Nâng lương: ${_fmtCountdown(a.daysUntilRaise)}',
                      const Color(0xFFD97706),
                    ),
                  if (a.hasSeniorityMismatch)
                    _statusBadge(
                      'Lệch TN (${p.pcThamNien.toInt()}% vs ${a.legalSeniorityPct}%)',
                      const Color(0xFFDC2626),
                    ),
                  if (p.pcThamNien > 0 && !a.hasSeniorityMismatch)
                    _statusBadge(
                      'TN ${p.pcThamNien.toInt()}%',
                      const Color(0xFF0284C7),
                    ),
                  if (a.phases.length > 1)
                    _statusBadge(
                      '${a.phases.length} mức lương/năm',
                      const Color(0xFF0D9488),
                    ),
                  if (a.estimatedOvertimePerPeriod > 0)
                    _statusBadge(
                      'Thừa giờ ~${_fmtMoney(a.estimatedOvertimePerPeriod)}/t',
                      const Color(0xFF7C3AED),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              size: 56,
              color: const Color(0xFF059669).withValues(alpha: 0.7),
            ),
            const SizedBox(height: 12),
            Text(
              _error ??
                  'Chưa có dữ liệu hồ sơ lương từ vnEdu.\nNhấn "Đồng bộ vnEdu" để tải hạng bậc, thâm niên & phụ cấp.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: _loading ? null : () => _syncFromVnEdu(force: true),
                  icon: const Icon(Icons.sync_rounded, size: 18),
                  label: const Text('Đồng bộ vnEdu'),
                ),
                if (widget.onOpenVnEduWeb != null)
                  OutlinedButton.icon(
                    onPressed: widget.onOpenVnEduWeb,
                    icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                    label: const Text('Mở vnEdu'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lastSyncText = _fetchedAtMs > 0
        ? _fmtDate(DateTime.fromMillisecondsSinceEpoch(_fetchedAtMs))
        : '';

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 0),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFE2E8F0),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.account_balance_wallet_rounded,
                    color: Color(0xFF059669),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Lương & Chế độ',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (_schoolName.isNotEmpty || lastSyncText.isNotEmpty)
                          Text(
                            [
                              if (_schoolName.isNotEmpty) _schoolName,
                              if (lastSyncText.isNotEmpty) 'Cập nhật: $lastSyncText',
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cấu hình Lương cơ sở & Định mức',
                    onPressed: _showSalarySettingsDialog,
                    icon: const Icon(Icons.tune_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Đồng bộ từ vnEdu',
                    onPressed: _loading ? null : () => _syncFromVnEdu(force: true),
                    icon: _loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 21),
                  ),
                ],
              ),
              TabBar(
                controller: _tabController,
                labelColor: const Color(0xFF059669),
                indicatorColor: const Color(0xFF059669),
                tabs: [
                  const Tab(text: 'Của tôi'),
                  Tab(text: 'Toàn trường (${_staff.length})'),
                ],
              ),
            ],
          ),
        ),
        if (_loading && _staff.isEmpty)
          const Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Đang tải hồ sơ lương & phụ cấp từ vnEdu...'),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildMyTab(isDark),
                _buildSchoolTab(isDark),
              ],
            ),
          ),
      ],
    );
  }
}
