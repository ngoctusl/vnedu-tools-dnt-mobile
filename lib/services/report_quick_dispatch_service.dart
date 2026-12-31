import 'dart:convert';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/report_builder_models.dart';
import 'app_shared_data_store.dart';
import 'report_data_aggregator.dart';
import 'report_docx_export_service.dart';
import 'vnedu_v2_api_service.dart';

/// Một mảng dữ liệu báo cáo thực tế theo đúng thẩm quyền vai trò (BGH / Tổ CM / GVCN / GVBM)
class ReportDispatchBlock {
  final String id;
  final String title;
  final String subtitle;
  final String category;
  final Set<ReportRoleGroup> allowedRoles;
  final bool hasData;
  final String kpiBadge;
  final String plainSummary;
  final ReportSectionDraft section;
  final List<List<String>> csvRows;

  const ReportDispatchBlock({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.allowedRoles,
    required this.hasData,
    required this.kpiBadge,
    required this.plainSummary,
    required this.section,
    required this.csvRows,
  });
}

/// Bộ gói báo cáo tổng hợp nhanh 1 chạm theo từng vai trò trong năm học
class ReportDispatchPreset {
  final String id;
  final String title;
  final String subtitle;
  final ReportRoleGroup primaryRole;
  final List<String> blockIds;

  const ReportDispatchPreset({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.primaryRole,
    required this.blockIds,
  });
}

/// Động cơ tổng hợp & gửi nhanh dữ liệu báo cáo theo vai trò (BGH, Tổ CM, GVCN, GVBM).
/// Đọc 100% dữ liệu thật từ `AppSharedDataStore` + `ReportAppSnapshot`, hỗ trợ:
/// - Gửi nhanh 1 mảng có sẵn hoặc tick chọn nhiều mảng gộp thành 1 báo cáo tổng hợp
/// - Tự động tính tổng, bình quân, tỷ lệ % chính xác và phân biệt rõ "Chưa đồng bộ" vs "0 thật"
/// - Chia sẻ tin nhắn Zalo / Email, Xuất Word (.docx chuẩn NĐ 30), Xuất Excel (.csv UTF-8 BOM)
/// - Đồng bộ số liệu sống trực tiếp từ vnEdu 1 chạm theo đúng quyền vai trò
class ReportQuickDispatchService {
  ReportQuickDispatchService._();

  static String _fmtPct(num part, num total) {
    if (total <= 0) return '—';
    return '${((part * 100.0) / total).toStringAsFixed(1)}%';
  }

  static int? _parseInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.round();
    final s = v.toString().trim().replaceAll(RegExp(r'[^0-9\-]'), '');
    if (s.isEmpty) return null;
    return int.tryParse(s);
  }

  static const List<ReportDispatchPreset> presets = [
    ReportDispatchPreset(
      id: 'combo_bgh_week',
      title: 'Giao ban tuần BGH',
      subtitle: 'Cơ cấu trường + Nhập điểm toàn trường + Phê duyệt hồ sơ + Khóa sổ',
      primaryRole: ReportRoleGroup.bgh,
      blockIds: [
        'school_overview',
        'bgh_grade_progress',
        'bgh_approvals',
        'bgh_locks_status',
      ],
    ),
    ReportDispatchPreset(
      id: 'combo_tcm_month',
      title: 'Báo cáo Tổ CM tháng',
      subtitle: 'Tiến độ nhập điểm + SĐB/Ký số + LBG/Giáo án + Nhân sự',
      primaryRole: ReportRoleGroup.tcm,
      blockIds: [
        'bgh_grade_progress',
        'gvbm_sdb_kyso',
        'gvbm_lbg_giaoan',
        'bgh_staff_salary',
      ],
    ),
    ReportDispatchPreset(
      id: 'combo_gvcn_week',
      title: 'Báo cáo cuối tuần GVCN',
      subtitle: 'Sĩ số & Điểm danh + Hạnh kiểm TT22 + Nề nếp/KT-KL + Bán trú/Y tế',
      primaryRole: ReportRoleGroup.gvcn,
      blockIds: [
        'gvcn_attendance',
        'gvcn_conduct_tt22',
        'gvcn_discipline_awards',
        'gvcn_boarding_health',
      ],
    ),
    ReportDispatchPreset(
      id: 'combo_gvbm_period',
      title: 'Báo cáo chuyên môn GVBM',
      subtitle: 'Tiến độ & Phổ điểm + SĐB/Ký số + LBG & Giáo án cá nhân',
      primaryRole: ReportRoleGroup.gvbm,
      blockIds: [
        'gvbm_grade_audit',
        'gvbm_sdb_kyso',
        'gvbm_lbg_giaoan',
      ],
    ),
  ];

  /// Trả về tập vai trò thực tế mà tài khoản hiện tại có thẩm quyền
  static Set<ReportRoleGroup> detectAuthorizedRoles(AppSharedDataStore store) {
    final roles = <ReportRoleGroup>{};
    if (store.isAdmin || store.isBgh) {
      roles.addAll(ReportRoleGroup.values);
      return roles;
    }
    if (store.isToTruong) {
      roles.add(ReportRoleGroup.tcm);
      roles.add(ReportRoleGroup.gvbm);
    }
    if (store.isGvcn) {
      roles.add(ReportRoleGroup.gvcn);
      roles.add(ReportRoleGroup.gvbm);
    }
    if (store.isGvbm) {
      roles.add(ReportRoleGroup.gvbm);
    }
    if (roles.isEmpty) {
      roles.add(ReportRoleGroup.gvbm);
      roles.add(ReportRoleGroup.gvcn);
    }
    return roles;
  }

  /// Đồng bộ 1 chạm dữ liệu mới nhất từ vnEdu theo đúng quyền vai trò để chuẩn bị báo cáo
  static Future<String> syncFreshRoleData(
    InAppWebViewController? controller,
  ) async {
    if (controller == null) {
      return 'Chưa mở phiên vnEdu Web. Đang dùng dữ liệu có sẵn trong máy.';
    }
    final store = AppSharedDataStore.instance;
    await store.syncAllFromVnEdu(controller, force: true);

    final tasks = <Future<void>>[];
    if (store.isAdmin || store.isBgh || store.isToTruong) {
      tasks.add(
        VnEduV2ApiService.fetchBghSchoolDashboard(
          controller,
          hocKy: store.hocKy,
          capHoc: store.capHoc,
          force: true,
        ).timeout(const Duration(seconds: 10), onTimeout: () => {'ok': false}).then((res) {
          if (res['ok'] == true) store.ingestBghDashboard(res);
        }),
      );
    }
    if (store.isGvcn || store.isAdmin || store.isBgh) {
      tasks.add(
        VnEduV2ApiService.fetchGvcnHomeroomData(
          controller,
          hocKy: store.hocKy,
          selectedLopId: store.activeHomeroomLopId.isNotEmpty
              ? store.activeHomeroomLopId
              : null,
          force: true,
        ).timeout(const Duration(seconds: 10), onTimeout: () => {'ok': false}).then((res) {
          if (res['ok'] == true) store.ingestGvcnHomeroom(res);
        }),
      );
    }
    if (store.isGvbm || store.isToTruong || store.isGvcn || store.isAdmin || store.isBgh) {
      tasks.add(
        VnEduV2ApiService.fetchGvbmGradeAudit(
          controller,
          hocKy: store.hocKy,
          capHoc: store.capHoc,
          force: true,
        ).timeout(const Duration(seconds: 10), onTimeout: () => {'ok': false}).then((res) {
          if (res['ok'] == true) store.ingestGvbmAudit(res);
        }),
      );
    }
    if (tasks.isNotEmpty) {
      await Future.wait(tasks);
    }
    return 'Đã cập nhật xong dữ liệu mới nhất từ vnEdu theo vai trò ${store.shortRoles.isNotEmpty ? store.shortRoles.join(' • ') : 'hiện tại'}.';
  }

  /// Xây dựng toàn bộ 12 mảng dữ liệu báo cáo từ kho dữ liệu thực tế hiện có
  static List<ReportDispatchBlock> buildAllBlocks(
    ReportAppSnapshot snap,
    AppSharedDataStore store,
  ) {
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final school = store.effectiveSchoolName.isNotEmpty
        ? store.effectiveSchoolName
        : (snap.schoolName.isNotEmpty ? snap.schoolName : 'Nhà trường');
    final teacher = store.effectiveTeacherName.isNotEmpty
        ? store.effectiveTeacherName
        : (snap.teacherName.isNotEmpty ? snap.teacherName : 'Giáo viên');
    final namHoc = store.effectiveSchoolYear.isNotEmpty
        ? store.effectiveSchoolYear
        : snap.schoolYear;
    final hocKy = store.hocKyLabel;

    return <ReportDispatchBlock>[
      _buildSchoolOverviewBlock(
        snap: snap,
        store: store,
        school: school,
        namHoc: namHoc,
        hocKy: hocKy,
        dateStr: dateStr,
      ),
      _buildBghGradeProgressBlock(
        store: store,
        school: school,
        hocKy: hocKy,
        dateStr: dateStr,
      ),
      _buildBghApprovalsBlock(
        store: store,
        school: school,
        dateStr: dateStr,
      ),
      _buildStaffSalaryBlock(
        snap: snap,
        store: store,
        school: school,
      ),
      _buildBghLocksBlock(
        store: store,
        school: school,
        dateStr: dateStr,
      ),
      _buildGvcnAttendanceBlock(
        snap: snap,
        store: store,
        dateStr: dateStr,
      ),
      _buildGvcnConductBlock(
        snap: snap,
        store: store,
        hocKy: hocKy,
      ),
      _buildGvcnDisciplineBlock(
        store: store,
        hocKy: hocKy,
      ),
      _buildGvcnBoardingHealthBlock(
        snap: snap,
        store: store,
        dateStr: dateStr,
      ),
      _buildGvbmGradeBlock(
        snap: snap,
        store: store,
        teacher: teacher,
        hocKy: hocKy,
      ),
      _buildGvbmSdbKySoBlock(
        snap: snap,
        store: store,
        teacher: teacher,
      ),
      _buildGvbmLbgGiaoAnBlock(
        snap: snap,
        store: store,
        teacher: teacher,
      ),
    ];
  }

  static ReportDispatchBlock _buildSchoolOverviewBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String school,
    required String namHoc,
    required String hocKy,
    required String dateStr,
  }) {
    final totalStudents = store.cachedStudentTotal > 0
        ? store.cachedStudentTotal
        : snap.dashboard.students.length;
    final totalClasses = store.cachedClassTotal > 0
        ? store.cachedClassTotal
        : snap.dashboard.students
            .map((s) => s.lop.trim())
            .where((c) => c.isNotEmpty)
            .toSet()
            .length;
    final totalStaff = store.dsGvTbm.isNotEmpty
        ? store.dsGvTbm.length
        : snap.salaryStaff.length;
    final campuses = store.diemTruongList;
    final hasData =
        totalStudents > 0 || totalClasses > 0 || totalStaff > 0 || campuses.isNotEmpty;

    // Tính Nữ & Bán trú toàn trường từ danh sách học sinh đã đồng bộ (gom theo lớp để không đếm trùng)
    int schoolFemale = 0;
    int schoolBoarding = 0;
    if (snap.dashboard.students.isNotEmpty) {
      final byClass = <String, List<dynamic>>{};
      for (final s in snap.dashboard.students) {
        final key = s.lop.trim().isNotEmpty ? s.lop.trim() : '_';
        byClass.putIfAbsent(key, () => []).add(s);
      }
      for (final list in byClass.values) {
        final first = list.first;
        final int cf = first.classFemale as int;
        final int cb = first.classBoarding as int;
        schoolFemale += cf > 0
            ? cf
            : list.where((e) => (e.gioiTinh as String).toLowerCase().contains('nữ')).length;
        schoolBoarding += cb > 0
            ? cb
            : list.where((e) => e.isBoarding == true).length;
      }
    }

    final avgPerClass = (totalStudents > 0 && totalClasses > 0)
        ? (totalStudents / totalClasses).toStringAsFixed(1)
        : '';

    final sb = StringBuffer()
      ..writeln('🏫 TỔNG QUAN QUY MÔ TRƯỜNG ($dateStr)')
      ..writeln('• Đơn vị: $school (${store.capHocLabel}) — Năm học $namHoc ($hocKy)');
    if (hasData) {
      final scaleParts = <String>[];
      if (totalClasses > 0) scaleParts.add('$totalClasses lớp');
      if (totalStudents > 0) scaleParts.add('$totalStudents HS');
      if (avgPerClass.isNotEmpty) scaleParts.add('TB $avgPerClass HS/lớp');
      sb.writeln('• Quy mô: ${scaleParts.isNotEmpty ? scaleParts.join(' • ') : "chưa đồng bộ"}');
      if (totalStudents > 0 && (schoolFemale > 0 || schoolBoarding > 0)) {
        final subParts = <String>[];
        if (schoolFemale > 0) {
          subParts.add('Nữ: $schoolFemale (${_fmtPct(schoolFemale, totalStudents)})');
        }
        if (schoolBoarding > 0) {
          subParts.add('Bán trú: $schoolBoarding (${_fmtPct(schoolBoarding, totalStudents)})');
        }
        sb.writeln('• Cơ cấu HS: ${subParts.join(' • ')}');
      }
      sb.writeln(
          '• Đội ngũ CBGV: ${totalStaff > 0 ? "$totalStaff giáo viên/nhân sự" : "chưa đồng bộ"}');
      if (campuses.isNotEmpty) {
        final names = campuses
            .map((c) => (c['ten'] ?? c['ten_diem_truong'] ?? c['name'] ?? '').toString().trim())
            .where((e) => e.isNotEmpty)
            .take(6)
            .join(', ');
        sb.writeln(
            '• Điểm trường (${campuses.length}): ${names.isNotEmpty ? names : "${campuses.length} điểm"}');
      }
    } else {
      sb.writeln('• Chưa đồng bộ dữ liệu quy mô trường (chạm "Cập nhật vnEdu" để tải).');
    }

    final rows = <List<String>>[
      ['Đơn vị', school],
      ['Cấp học / Năm học', '${store.capHocLabel} • $namHoc ($hocKy)'],
      ['Tổng số lớp', totalClasses > 0 ? '$totalClasses' : 'Chưa đồng bộ'],
      [
        'Tổng số học sinh',
        totalStudents > 0
            ? '$totalStudents${avgPerClass.isNotEmpty ? " (TB $avgPerClass HS/lớp)" : ""}'
            : 'Chưa đồng bộ',
      ],
      if (totalStudents > 0 && schoolFemale > 0)
        ['Học sinh nữ', '$schoolFemale (${_fmtPct(schoolFemale, totalStudents)})'],
      if (totalStudents > 0 && schoolBoarding > 0)
        ['Học sinh bán trú', '$schoolBoarding (${_fmtPct(schoolBoarding, totalStudents)})'],
      ['Tổng số CBGV', totalStaff > 0 ? '$totalStaff' : 'Chưa đồng bộ'],
      ['Số điểm trường', campuses.isNotEmpty ? '${campuses.length}' : '—'],
    ];

    return ReportDispatchBlock(
      id: 'school_overview',
      title: 'Cơ cấu Trường, Điểm trường & Nhân sự',
      subtitle: 'Quy mô lớp, tổng HS, bình quân/lớp, tỷ lệ Nữ/Bán trú & đội ngũ CBGV',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {
        ReportRoleGroup.bgh,
        ReportRoleGroup.tcm,
        ReportRoleGroup.gvcn,
        ReportRoleGroup.gvbm,
      },
      hasData: hasData,
      kpiBadge: hasData
          ? '${totalClasses > 0 ? "$totalClasses lớp" : ""}${totalClasses > 0 && totalStudents > 0 ? " • " : ""}${totalStudents > 0 ? "$totalStudents HS" : "$totalStaff GV"}'
          : 'Chưa đồng bộ',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_school_overview',
        heading: 'QUY MÔ TRƯỜNG, LỚP, HỌC SINH VÀ ĐỘI NGŨ',
        body: hasData
            ? 'Tính đến ngày $dateStr ($hocKy, năm học $namHoc), $school (${store.capHocLabel}) duy trì quy mô ${totalClasses > 0 ? "$totalClasses lớp" : "ổn định"} với ${totalStudents > 0 ? "$totalStudents học sinh${avgPerClass.isNotEmpty ? " (bình quân $avgPerClass HS/lớp)" : ""}" : "học sinh theo phân bổ"} và ${totalStaff > 0 ? "$totalStaff cán bộ, giáo viên" : "đội ngũ cán bộ, giáo viên"}:'
            : 'Chưa đồng bộ dữ liệu quy mô trường lớp từ hệ thống vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Bảng tổng hợp quy mô $school ($namHoc)',
                  headers: const ['Chỉ tiêu thống kê', 'Số liệu thực tế'],
                  rows: rows,
                  colWeights: const [45, 55],
                ),
              ]
            : const [],
        phraseCategoryKey: 'mo_dau_can_cu',
      ),
      csvRows: [
        const ['Chỉ tiêu', 'Giá trị'],
        ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildBghGradeProgressBlock({
    required AppSharedDataStore store,
    required String school,
    required String hocKy,
    required String dateStr,
  }) {
    final bgh = store.bghDashboardData;
    final rawList = (bgh['tkNhapDiem'] is List) ? (bgh['tkNhapDiem'] as List) : const [];
    final items = rawList
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final hasData = items.isNotEmpty;

    final rows = <List<String>>[];
    int sumDaNhap = 0;
    int sumTong = 0;
    int sumThieu = 0;

    final sb = StringBuffer()
      ..writeln('📊 TIẾN ĐỘ NHẬP ĐIỂM TOÀN TRƯỜNG — $hocKy ($dateStr)')
      ..writeln('• Đơn vị: $school');

    if (hasData) {
      final previewLines = <String>[];
      for (int i = 0; i < items.length; i++) {
        final it = items[i];
        final ten = (it['ten_lop'] ??
                it['ten_mon'] ??
                it['ten_gv'] ??
                it['ten'] ??
                it['name'] ??
                'Mục ${i + 1}')
            .toString()
            .trim();
        final dnNum = _parseInt(it['da_nhap'] ?? it['so_da_nhap'] ?? it['completed']);
        final tongNum = _parseInt(it['tong'] ?? it['tong_so'] ?? it['total']);
        final thieuRaw = _parseInt(it['chua_nhap'] ?? it['con_thieu'] ?? it['missing']);
        final thieuNum = thieuRaw ??
            ((tongNum != null && dnNum != null) ? (tongNum - dnNum).clamp(0, tongNum) : null);

        if (dnNum != null) sumDaNhap += dnNum;
        if (tongNum != null) sumTong += tongNum;
        if (thieuNum != null) sumThieu += thieuNum;

        final pctStr = (dnNum != null && tongNum != null && tongNum > 0)
            ? _fmtPct(dnNum, tongNum)
            : (it['ty_le'] != null && it['ty_le'].toString().trim().isNotEmpty
                ? it['ty_le'].toString().trim()
                : '—');
        final dnStr = dnNum != null ? '$dnNum' : '—';
        final tongStr = tongNum != null ? '$tongNum' : '—';
        final thieuStr = thieuNum != null ? '$thieuNum' : '—';

        if (i < 30) {
          rows.add(['${i + 1}', ten, dnStr, tongStr, thieuStr, pctStr]);
        }
        if (i < 10) {
          previewLines.add(
              '  ${i + 1}. $ten: $dnStr/$tongStr ($pctStr)${thieuNum != null && thieuNum > 0 ? " • Thiếu $thieuNum" : ""}');
        }
      }

      if (sumTong > 0) {
        final overallPct = _fmtPct(sumDaNhap, sumTong);
        sb.writeln(
            '• Tổng tiến độ (${items.length} mục): Đã nhập $sumDaNhap/$sumTong ($overallPct) • Còn thiếu: $sumThieu');
        rows.add(['', 'TỔNG CỘNG (${items.length} mục)', '$sumDaNhap', '$sumTong', '$sumThieu', overallPct]);
      } else {
        sb.writeln('• Tổng số mục thống kê: ${items.length}');
      }
      for (final line in previewLines) {
        sb.writeln(line);
      }
      if (items.length > 10) {
        sb.writeln('  ... và ${items.length - 10} mục khác (xem đầy đủ trong file Word/Excel).');
      }
    } else {
      sb.writeln('• Chưa tải dữ liệu Giám sát BGH từ vnEdu (chạm "Cập nhật vnEdu" để tải).');
    }

    final overallBadge = sumTong > 0
        ? '${items.length} mục • ${_fmtPct(sumDaNhap, sumTong)}'
        : '${items.length} mục nhập điểm';

    return ReportDispatchBlock(
      id: 'bgh_grade_progress',
      title: 'Tiến độ nhập điểm toàn trường',
      subtitle: 'Tỷ lệ % hoàn thành nhập điểm, tổng đã nhập & còn thiếu toàn trường',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh, ReportRoleGroup.tcm},
      hasData: hasData,
      kpiBadge: hasData ? overallBadge : 'Chưa tải BGH',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_bgh_grade',
        heading: 'TIẾN ĐỘ NHẬP ĐIỂM TOÀN TRƯỜNG ($hocKy)',
        body: hasData
            ? (sumTong > 0
                ? 'Qua kiểm tra trực tiếp trên hệ thống vnEdu ngày $dateStr, toàn trường $school đã nhập $sumDaNhap/$sumTong cột điểm (đạt ${_fmtPct(sumDaNhap, sumTong)}, còn thiếu $sumThieu) theo bảng chi tiết sau:'
                : 'Qua kiểm tra trực tiếp trên hệ thống vnEdu ngày $dateStr, tình hình cập nhật điểm số của các lớp/bộ môn tại $school được tổng hợp như sau:')
            : 'Chưa đồng bộ dữ liệu tiến độ nhập điểm toàn trường từ vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Thống kê tiến độ nhập điểm toàn trường ($hocKy)',
                  headers: const ['STT', 'Lớp / Môn / GV', 'Đã nhập', 'Tổng', 'Thiếu', 'Tỷ lệ'],
                  rows: rows,
                  colWeights: const [7, 37, 14, 14, 13, 15],
                  numericCols: const {0, 2, 3, 4, 5},
                ),
              ]
            : const [],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['STT', 'Lớp / Môn / GV', 'Đã nhập', 'Tổng', 'Còn thiếu', 'Tỷ lệ hoàn thành'],
        ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildBghApprovalsBlock({
    required AppSharedDataStore store,
    required String school,
    required String dateStr,
  }) {
    final bgh = store.bghDashboardData;
    final hasBghSync = bgh.isNotEmpty;
    final pendingGa = (bgh['giaoAnChoDuyet'] is List)
        ? (bgh['giaoAnChoDuyet'] as List).length
        : store.giaoAnPendingReview;
    final pendingLbg = (bgh['lbgChoDuyet'] is List) ? (bgh['lbgChoDuyet'] as List).length : 0;
    final pendingScn = (bgh['soCnChoDuyet'] is List) ? (bgh['soCnChoDuyet'] as List).length : 0;
    final kySoBgh = store.kySoBghPending;
    final totalPending = pendingGa + pendingLbg + pendingScn + kySoBgh;
    final hasData = hasBghSync || store.giaoAnPendingReview > 0 || kySoBgh > 0;

    final rows = <List<String>>[
      ['Giáo án điện tử chờ duyệt', '$pendingGa', totalPending > 0 ? _fmtPct(pendingGa, totalPending) : '0.0%'],
      ['Lịch báo giảng chờ kiểm tra/duyệt', '$pendingLbg', totalPending > 0 ? _fmtPct(pendingLbg, totalPending) : '0.0%'],
      ['Sổ chủ nhiệm chờ phê duyệt', '$pendingScn', totalPending > 0 ? _fmtPct(pendingScn, totalPending) : '0.0%'],
      ['Sổ đầu bài / Học bạ chờ BGH ký số', '$kySoBgh', totalPending > 0 ? _fmtPct(kySoBgh, totalPending) : '0.0%'],
      ['TỔNG CỘNG HỒ SƠ CHỜ XỬ LÝ', '$totalPending', totalPending > 0 ? '100.0%' : 'Hoàn thành'],
    ];

    final sb = StringBuffer()
      ..writeln('✅ TIẾN ĐỘ PHÊ DUYỆT & KÝ SỐ HỒ SƠ CHUYÊN MÔN ($dateStr)')
      ..writeln('• Đơn vị: $school');
    if (hasData) {
      if (totalPending == 0) {
        sb.writeln('• Trạng thái: Đã phê duyệt & ký số đầy đủ 100% (0 hồ sơ tồn đọng).');
      } else {
        sb
          ..writeln('• Tổng hồ sơ đang chờ xử lý: $totalPending hồ sơ')
          ..writeln('• Giáo án chờ duyệt: $pendingGa (${_fmtPct(pendingGa, totalPending)})')
          ..writeln('• Lịch báo giảng chờ duyệt: $pendingLbg (${_fmtPct(pendingLbg, totalPending)})')
          ..writeln('• Sổ chủ nhiệm chờ duyệt: $pendingScn (${_fmtPct(pendingScn, totalPending)})')
          ..writeln('• Sổ chờ BGH ký số SmartCA: $kySoBgh (${_fmtPct(kySoBgh, totalPending)})');
      }
    } else {
      sb.writeln('• Chưa tải dữ liệu Giám sát BGH từ vnEdu (chạm "Cập nhật vnEdu" để tải).');
    }

    return ReportDispatchBlock(
      id: 'bgh_approvals',
      title: 'Phê duyệt Giáo án, LBG & Sổ chuyên môn',
      subtitle: 'Tổng hồ sơ tồn đọng chờ duyệt & tỷ trọng ký số thuộc thẩm quyền BGH/Tổ CM',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh, ReportRoleGroup.tcm},
      hasData: hasData,
      kpiBadge: hasData
          ? (totalPending == 0 ? 'Sạch hồ sơ (0 tồn)' : 'Chờ xử lý: $totalPending')
          : 'Chưa tải BGH',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_bgh_approvals',
        heading: 'CÔNG TÁC KIỂM TRA, PHÊ DUYỆT VÀ KÝ SỐ HỒ SƠ',
        body: hasData
            ? (totalPending == 0
                ? 'Tính đến ngày $dateStr, Ban Giám hiệu và các Tổ chuyên môn đã hoàn thành phê duyệt, ký số 100% hồ sơ điện tử phát sinh trên hệ thống vnEdu (không có hồ sơ tồn đọng).'
                : 'Tính đến ngày $dateStr, toàn trường hiện còn tổng cộng $totalPending hồ sơ chuyên môn đang chờ Ban Giám hiệu / Tổ chuyên môn phê duyệt và ký số trên vnEdu:')
            : 'Chưa đồng bộ dữ liệu phê duyệt hồ sơ từ phân hệ Giám sát BGH trên vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Tổng hợp hồ sơ chờ phê duyệt & ký số ($dateStr)',
                  headers: const ['Loại hồ sơ chuyên môn', 'Số lượng', 'Tỷ trọng'],
                  rows: rows,
                  colWeights: const [60, 20, 20],
                  numericCols: const {1, 2},
                ),
              ]
            : const [],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Loại hồ sơ', 'Số lượng chờ duyệt/ký', 'Tỷ trọng'],
        if (hasData) ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildStaffSalaryBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String school,
  }) {
    final staff = snap.salaryStaff;
    final dueSoon = staff.where((s) => s.isDueSoon).toList();
    final hasSalaryDetail = staff.isNotEmpty;
    final hasData = hasSalaryDetail || store.dsGvTbm.isNotEmpty;

    final rows = <List<String>>[];
    double sumCoef = 0;
    int sumSeniority = 0;
    if (hasSalaryDetail) {
      for (int i = 0; i < staff.length; i++) {
        final s = staff[i];
        sumCoef += s.coefficient;
        sumSeniority += s.seniorityPct;
        if (i < 40) {
          rows.add([
            '${i + 1}',
            s.name,
            s.department.isNotEmpty ? s.department : s.position,
            s.rankCode,
            s.coefficient.toStringAsFixed(2),
            '${s.seniorityPct}%',
            s.isDueSoon ? 'Sắp đến hạn' : 'Ổn định',
          ]);
        }
      }
    } else if (store.dsGvTbm.isNotEmpty) {
      for (int i = 0; i < store.dsGvTbm.length && i < 40; i++) {
        final g = store.dsGvTbm[i];
        rows.add([
          '${i + 1}',
          (g['ho_ten'] ?? g['ten'] ?? g['name'] ?? '').toString(),
          (g['to_cm'] ?? g['bo_mon'] ?? g['chuc_vu'] ?? '—').toString(),
          '—',
          '—',
          '—',
          'Đang công tác',
        ]);
      }
    }

    final totalStaff = hasSalaryDetail ? staff.length : store.dsGvTbm.length;
    final avgCoef = hasSalaryDetail ? (sumCoef / staff.length) : 0.0;
    final avgSeniority = hasSalaryDetail ? (sumSeniority / staff.length) : 0.0;

    final sb = StringBuffer()..writeln('👥 THỐNG KÊ NHÂN SỰ & CHẾ ĐỘ LƯƠNG — $school');
    if (hasSalaryDetail) {
      sb
        ..writeln('• Tổng số CBGVNV: $totalStaff đồng chí')
        ..writeln(
            '• Hệ số lương bình quân: ${avgCoef.toStringAsFixed(2)} • Thâm niên bình quân: ${avgSeniority.toStringAsFixed(1)}%')
        ..writeln(
            '• Sắp đến hạn nâng bậc/thâm niên: ${dueSoon.length}/$totalStaff (${_fmtPct(dueSoon.length, totalStaff)})');
      if (dueSoon.isNotEmpty) {
        sb.writeln('• Danh sách cần lưu ý: ${dueSoon.take(8).map((e) => e.name).join(', ')}');
      }
    } else if (store.dsGvTbm.isNotEmpty) {
      sb
        ..writeln('• Tổng số CBGV đồng bộ từ TBM: $totalStaff đồng chí')
        ..writeln(
            '• Hồ sơ hệ số lương/thâm niên: Chưa đồng bộ chi tiết (mở mục Lương & Chế độ để cập nhật).');
    } else {
      sb.writeln('• Chưa đồng bộ danh sách CBGV từ vnEdu (chạm "Cập nhật vnEdu" để tải).');
    }

    return ReportDispatchBlock(
      id: 'bgh_staff_salary',
      title: 'Nhân sự, Hạng bậc & Nâng lương/Thâm niên',
      subtitle: 'Tổng CBGV, hệ số lương/thâm niên bình quân & tỷ lệ sắp đến hạn nâng bậc',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh, ReportRoleGroup.tcm},
      hasData: hasData,
      kpiBadge: hasSalaryDetail
          ? '$totalStaff CBGV • Đến hạn: ${dueSoon.length} (${_fmtPct(dueSoon.length, totalStaff)})'
          : (hasData ? '$totalStaff CBGV' : 'Chưa đồng bộ'),
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_staff_salary',
        heading: 'TÌNH HÌNH ĐỘI NGŨ CÁN BỘ, GIÁO VIÊN VÀ CHẾ ĐỘ CHÍNH SÁCH',
        body: hasSalaryDetail
            ? 'Đội ngũ cán bộ, giáo viên hiện có $totalStaff đồng chí (hệ số lương bình quân ${avgCoef.toStringAsFixed(2)}, thâm niên bình quân ${avgSeniority.toStringAsFixed(1)}%); trong đó có ${dueSoon.length} đồng chí (${_fmtPct(dueSoon.length, totalStaff)}) sắp đến hạn xét nâng bậc lương/phụ cấp thâm niên nhà giáo.'
            : (hasData
                ? 'Đội ngũ cán bộ, giáo viên đã đồng bộ danh sách gồm $totalStaff đồng chí.'
                : 'Chưa đồng bộ dữ liệu nhân sự và chế độ lương từ hệ thống vnEdu.'),
        tables: rows.isNotEmpty
            ? [
                ReportTableData(
                  title: 'Danh sách đội ngũ CBGV & chế độ lương',
                  headers: const ['STT', 'Họ và tên', 'Tổ/Chức vụ', 'Mã hạng', 'Hệ số', 'TN', 'Ghi chú'],
                  rows: rows,
                  colWeights: const [7, 27, 20, 12, 10, 8, 16],
                  numericCols: const {0, 4, 5},
                ),
              ]
            : const [],
        phraseCategoryKey: 'mo_dau_can_cu',
      ),
      csvRows: [
        const ['STT', 'Họ và tên', 'Tổ/Chức vụ', 'Mã hạng', 'Hệ số', 'Thâm niên', 'Ghi chú'],
        ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildBghLocksBlock({
    required AppSharedDataStore store,
    required String school,
    required String dateStr,
  }) {
    final bgh = store.bghDashboardData;
    final locks = (bgh['locks'] is Map)
        ? Map<String, dynamic>.from(bgh['locks'] as Map)
        : const <String, dynamic>{};
    final hasData = locks.isNotEmpty;

    bool? parseLock(dynamic v) {
      if (v == null) return null;
      if (v == true || v == 1 || v == '1') return true;
      if (v == false || v == 0 || v == '0') return false;
      return null;
    }

    String lockLabel(bool? state) {
      if (state == null) return 'Chưa có thông tin';
      return state ? '🔒 Đang khóa' : '🔓 Đang mở';
    }

    final states = [
      parseLock(locks['so_diem'] ?? locks['diem']),
      parseLock(locks['diem_danh']),
      parseLock(locks['hanh_kiem']),
    ];
    final lockedCount = states.where((e) => e == true).length;
    final knownCount = states.where((e) => e != null).length;

    final rows = <List<String>>[
      ['Sổ điểm toàn trường', lockLabel(states[0])],
      ['Điểm danh chuyên cần', lockLabel(states[1])],
      ['Đánh giá Hạnh kiểm / Rèn luyện', lockLabel(states[2])],
    ];

    final sb = StringBuffer()
      ..writeln('🔐 TRẠNG THÁI KHÓA SỔ TOÀN TRƯỜNG ($dateStr)')
      ..writeln('• Đơn vị: $school');
    if (hasData) {
      if (knownCount > 0) {
        sb.writeln(
            '• Tỷ lệ sổ đã khóa: $lockedCount/$knownCount (${_fmtPct(lockedCount, knownCount)})');
      }
      for (final r in rows) {
        sb.writeln('• ${r[0]}: ${r[1]}');
      }
    } else {
      sb.writeln('• Chưa tải trạng thái khóa sổ từ phân hệ Giám sát BGH (chạm "Cập nhật vnEdu").');
    }

    return ReportDispatchBlock(
      id: 'bgh_locks_status',
      title: 'Trạng thái Khóa sổ toàn trường',
      subtitle: 'Tình trạng khóa/mở Sổ điểm, Điểm danh và Hạnh kiểm trên vnEdu',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hasData
          ? (knownCount > 0 ? 'Khóa $lockedCount/$knownCount sổ' : 'Đã đồng bộ')
          : 'Chưa tải BGH',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_bgh_locks',
        heading: 'CÔNG TÁC QUẢN LÝ KHÓA SỔ ĐIỆN TỬ TRÊN VNEDU',
        body: hasData
            ? 'Trạng thái khóa/mở các phân hệ sổ điện tử của $school tại thời điểm báo cáo ($dateStr)${knownCount > 0 ? " ($lockedCount/$knownCount sổ đang khóa — ${_fmtPct(lockedCount, knownCount)})" : ""}:'
            : 'Chưa đồng bộ trạng thái khóa sổ điện tử từ hệ thống vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Trạng thái khóa sổ điện tử ($dateStr)',
                  headers: const ['Phân hệ sổ điện tử', 'Trạng thái'],
                  rows: rows,
                  colWeights: const [65, 35],
                ),
              ]
            : const [],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Phân hệ', 'Trạng thái'],
        if (hasData) ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildGvcnAttendanceBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String dateStr,
  }) {
    final lopName = store.activeHomeroomLopName.isNotEmpty
        ? store.activeHomeroomLopName
        : (store.lopCnList.isNotEmpty
            ? (store.lopCnList.first['ten'] ?? store.lopCnList.first['ten_lop'] ?? 'Lớp CN')
                .toString()
            : 'Lớp chủ nhiệm');
    final classStudents = snap.dashboard.students
        .where((s) => s.lop.trim().toLowerCase() == lopName.trim().toLowerCase())
        .toList();
    final hsCount = store.homeroomStudents.isNotEmpty
        ? store.homeroomStudents.length
        : (classStudents.isNotEmpty
            ? (classStudents.first.classTotal > 0
                ? classStudents.first.classTotal
                : classStudents.length)
            : 0);
    final femaleCount = classStudents.isNotEmpty && classStudents.first.classFemale > 0
        ? classStudents.first.classFemale
        : classStudents.where((s) => s.gioiTinh.toLowerCase().contains('nữ')).length;
    final maleCount = (hsCount > 0 && femaleCount > 0 && hsCount >= femaleCount)
        ? (hsCount - femaleCount)
        : 0;
    final att = snap.attendanceHistory.where((a) => a.total > 0).toList();
    final hasData = hsCount > 0 || att.isNotEmpty;

    final rows = <List<String>>[];
    int sumAttTotal = 0;
    int sumAttPresent = 0;
    int sumAttAbsent = 0;
    for (int i = 0; i < att.length; i++) {
      final a = att[i];
      sumAttTotal += a.total;
      sumAttPresent += a.present;
      sumAttAbsent += a.absent;
      if (i < 20) {
        rows.add([
          a.dateLabel.trim().isNotEmpty ? a.dateLabel.trim() : dateStr,
          a.className,
          '${a.total}',
          '${a.present}',
          '${a.absent}',
          _fmtPct(a.present, a.total),
        ]);
      }
    }

    final avgAttPct = sumAttTotal > 0 ? _fmtPct(sumAttPresent, sumAttTotal) : '';
    if (att.length > 1 && sumAttTotal > 0) {
      rows.add([
        'Bình quân (${att.length} buổi)',
        lopName,
        '$sumAttTotal',
        '$sumAttPresent',
        '$sumAttAbsent',
        avgAttPct,
      ]);
    }

    final sb = StringBuffer()..writeln('📋 BÁO CÁO SĨ SỐ & CHUYÊN CẦN — $lopName ($dateStr)');
    if (hsCount > 0) {
      final genderStr = femaleCount > 0
          ? ' (Nữ: $femaleCount — ${_fmtPct(femaleCount, hsCount)}, Nam: $maleCount — ${_fmtPct(maleCount, hsCount)})'
          : '';
      sb.writeln('• Sĩ số lớp hiện tại: $hsCount học sinh$genderStr');
    } else if (att.isEmpty) {
      sb.writeln('• Chưa đồng bộ sĩ số và điểm danh lớp $lopName (chạm "Cập nhật vnEdu" để tải).');
    }
    if (att.isNotEmpty) {
      final latest = att.first;
      final rate = _fmtPct(latest.present, latest.total);
      final dLbl = latest.dateLabel.trim();
      final ctxLbl = dLbl.isNotEmpty ? '$dLbl — ${latest.className}' : latest.className;
      sb.writeln(
          '• Buổi điểm danh gần nhất ($ctxLbl): Có mặt ${latest.present}/${latest.total} ($rate), Vắng ${latest.absent}.');
      if (att.length > 1 && avgAttPct.isNotEmpty) {
        sb.writeln(
            '• Tỷ lệ chuyên cần bình quân (${att.length} buổi): $avgAttPct (tổng lượt vắng: $sumAttAbsent).');
      }
    } else if (hsCount > 0) {
      sb.writeln('• Điểm danh ngày: Chưa có lượt điểm danh nào được lưu cho ngày $dateStr.');
    }

    return ReportDispatchBlock(
      id: 'gvcn_attendance',
      title: 'Sĩ số & Điểm danh / Chuyên cần',
      subtitle: 'Sĩ số lớp chủ nhiệm, tỷ lệ Nam/Nữ và tỷ lệ duy trì chuyên cần bình quân',
      category: 'Học sinh & Chuyên cần',
      allowedRoles: const {ReportRoleGroup.gvcn, ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hsCount > 0
          ? '$lopName • $hsCount HS${avgAttPct.isNotEmpty ? " • CC $avgAttPct" : ""}'
          : (att.isNotEmpty ? '${att.length} buổi • $avgAttPct' : 'Chưa đồng bộ'),
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvcn_attendance',
        heading: 'SĨ SỐ VÀ TÌNH HÌNH CHUYÊN CẦN LỚP $lopName',
        body: hasData
            ? 'Tính đến ngày $dateStr, lớp $lopName duy trì sĩ số $hsCount học sinh${femaleCount > 0 ? " (trong đó có $femaleCount học sinh nữ, chiếm ${_fmtPct(femaleCount, hsCount)})" : ""}.${avgAttPct.isNotEmpty ? " Tỷ lệ chuyên cần bình quân đạt $avgAttPct qua ${att.length} buổi điểm danh." : ""}'
            : 'Chưa đồng bộ sĩ số và lịch sử điểm danh lớp $lopName từ hệ thống vnEdu.',
        tables: rows.isNotEmpty
            ? [
                ReportTableData(
                  title: 'Bảng tổng hợp chuyên cần lớp $lopName',
                  headers: const ['Ngày', 'Lớp', 'Sĩ số', 'Có mặt', 'Vắng', 'Tỷ lệ'],
                  rows: rows,
                  colWeights: const [20, 16, 14, 16, 14, 20],
                  numericCols: const {2, 3, 4, 5},
                ),
              ]
            : const [],
        phraseCategoryKey: 'chuyen_can_si_so',
      ),
      csvRows: [
        const ['Ngày', 'Lớp', 'Sĩ số', 'Có mặt', 'Vắng', 'Tỷ lệ chuyên cần'],
        if (rows.isNotEmpty) ...rows else if (hsCount > 0) [dateStr, lopName, '$hsCount', '—', '—', '—'],
      ],
    );
  }

  static ReportDispatchBlock _buildGvcnConductBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String hocKy,
  }) {
    final gvcn = store.gvcnHomeroomData;
    final lopName = store.activeHomeroomLopName.isNotEmpty ? store.activeHomeroomLopName : 'Lớp CN';
    final rawStudents = (gvcn['students'] is List)
        ? (gvcn['students'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : store.homeroomStudents;
    final students = rawStudents.isNotEmpty
        ? rawStudents
        : snap.dashboard.students
            .where((s) => s.lop.trim().toLowerCase() == lopName.trim().toLowerCase())
            .map((s) => <String, dynamic>{'ho_ten': s.hoTen, 'hanh_kiem': ''})
            .toList();

    int tot = 0, kha = 0, dat = 0, chuaDat = 0, chuaXep = 0;
    for (final s in students) {
      final hk = (s['hanh_kiem'] ?? s['ren_luyen'] ?? s['hk'] ?? '').toString().trim().toLowerCase();
      if (hk.contains('tốt') || hk == 't') {
        tot++;
      } else if (hk.contains('khá') || hk == 'k') {
        kha++;
      } else if (hk.contains('chưa đạt') || hk == 'cđ' || hk.contains('yếu')) {
        chuaDat++;
      } else if (hk.contains('đạt') || hk == 'đ' || hk.contains('tb')) {
        dat++;
      } else {
        chuaXep++;
      }
    }
    final total = students.length;
    final graded = tot + kha + dat + chuaDat;
    final hasConductData = graded > 0;

    final rows = <List<String>>[];
    if (hasConductData) {
      rows.addAll([
        ['Tốt', '$tot', _fmtPct(tot, graded)],
        ['Khá', '$kha', _fmtPct(kha, graded)],
        ['Đạt', '$dat', _fmtPct(dat, graded)],
        ['Chưa đạt', '$chuaDat', _fmtPct(chuaDat, graded)],
        ['Tổng Khá – Tốt', '${tot + kha}', _fmtPct(tot + kha, graded)],
        ['Đạt trở lên', '${tot + kha + dat}', _fmtPct(tot + kha + dat, graded)],
        if (chuaXep > 0) ['Chưa xếp loại', '$chuaXep', _fmtPct(chuaXep, total)],
      ]);
    }

    final sb = StringBuffer()..writeln('🎓 HẠNH KIỂM / RÈN LUYỆN (TT 22) — $lopName ($hocKy)');
    if (hasConductData) {
      sb
        ..writeln('• Sĩ số lớp: $total HS (Đã xếp loại: $graded/$total — ${_fmtPct(graded, total)})')
        ..writeln(
            '• Tốt: $tot (${_fmtPct(tot, graded)}) • Khá: $kha (${_fmtPct(kha, graded)}) • Đạt: $dat (${_fmtPct(dat, graded)}) • Chưa đạt: $chuaDat (${_fmtPct(chuaDat, graded)})')
        ..writeln(
            '• Tỷ lệ Khá – Tốt: ${tot + kha}/$graded (${_fmtPct(tot + kha, graded)}) • Đạt trở lên: ${tot + kha + dat}/$graded (${_fmtPct(tot + kha + dat, graded)})');
      if (chuaXep > 0) {
        sb.writeln('• Chưa xếp loại: $chuaXep HS (${_fmtPct(chuaXep, total)})');
      }
    } else if (total > 0) {
      sb.writeln(
          '• Sĩ số lớp: $total HS — Chưa có kết quả xếp loại Rèn luyện $hocKy từ vnEdu (chạm "Cập nhật vnEdu" để tải).');
    } else {
      sb.writeln('• Chưa đồng bộ danh sách & xếp loại Rèn luyện lớp $lopName (chạm "Cập nhật vnEdu").');
    }

    return ReportDispatchBlock(
      id: 'gvcn_conduct_tt22',
      title: 'Hạnh kiểm / Rèn luyện & Học bạ TT22',
      subtitle: 'Số lượng & tỷ lệ % Tốt / Khá / Đạt / Chưa đạt và tổng Khá–Tốt của lớp CN',
      category: 'Học sinh & Chuyên cần',
      allowedRoles: const {ReportRoleGroup.gvcn, ReportRoleGroup.bgh},
      hasData: hasConductData,
      kpiBadge: hasConductData
          ? '$graded/$total HS • Khá-Tốt ${_fmtPct(tot + kha, graded)}'
          : (total > 0 ? '$total HS • Chưa tải HK' : 'Chưa tải GVCN'),
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvcn_conduct',
        heading: 'KẾT QUẢ RÈN LUYỆN / HẠNH KIỂM HỌC SINH ($hocKy)',
        body: hasConductData
            ? 'Kết quả đánh giá mức rèn luyện của $graded/$total học sinh lớp $lopName trong $hocKy theo Thông tư 22/2021/TT-BGDĐT (tỷ lệ Khá – Tốt đạt ${_fmtPct(tot + kha, graded)}, Đạt trở lên ${_fmtPct(tot + kha + dat, graded)}):'
            : (total > 0
                ? 'Lớp $lopName hiện có $total học sinh; chưa đồng bộ kết quả xếp loại Rèn luyện $hocKy từ vnEdu.'
                : 'Chưa đồng bộ dữ liệu xếp loại Rèn luyện lớp $lopName từ vnEdu.'),
        tables: hasConductData
            ? [
                ReportTableData(
                  title: 'Thống kê xếp loại Rèn luyện lớp $lopName ($hocKy)',
                  headers: const ['Mức đánh giá', 'Số lượng', 'Tỷ lệ'],
                  rows: rows,
                  colWeights: const [46, 27, 27],
                  numericCols: const {1, 2},
                ),
              ]
            : const [],
        phraseCategoryKey: 'hanh_kiem_ren_luyen',
      ),
      csvRows: [
        const ['Mức đánh giá', 'Số lượng', 'Tỷ lệ'],
        ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildGvcnDisciplineBlock({
    required AppSharedDataStore store,
    required String hocKy,
  }) {
    final gvcn = store.gvcnHomeroomData;
    final kt = (gvcn['khenThuong'] is List) ? (gvcn['khenThuong'] as List) : const [];
    final kl = (gvcn['kyLuat'] is List) ? (gvcn['kyLuat'] as List) : const [];
    final lopName = store.activeHomeroomLopName.isNotEmpty ? store.activeHomeroomLopName : 'Lớp CN';
    final hasData = kt.isNotEmpty || kl.isNotEmpty;
    final totalEvents = kt.length + kl.length;

    final rows = <List<String>>[
      ['Khen thưởng / Tuyên dương', '${kt.length}', totalEvents > 0 ? _fmtPct(kt.length, totalEvents) : '—'],
      ['Kỷ luật / Nhắc nhở nề nếp', '${kl.length}', totalEvents > 0 ? _fmtPct(kl.length, totalEvents) : '—'],
    ];

    final sb = StringBuffer()..writeln('🏅 NỀ NẾP – KHEN THƯỞNG – KỶ LUẬT — $lopName ($hocKy)');
    if (hasData) {
      sb
        ..writeln(
            '• Lượt khen thưởng: ${kt.length}${totalEvents > 0 ? " (${_fmtPct(kt.length, totalEvents)})" : ""}')
        ..writeln(
            '• Lượt kỷ luật / vi phạm nề nếp: ${kl.length}${kl.isEmpty ? " (100% ổn định nề nếp)" : (totalEvents > 0 ? " (${_fmtPct(kl.length, totalEvents)})" : "")}');
    } else {
      sb.writeln('• Chưa có bản ghi Khen thưởng – Kỷ luật tổng hợp theo lớp $lopName (xem chi tiết từng HS trong mục Tra cứu học sinh hoặc Sổ Nề nếp trên vnEdu).');
    }

    return ReportDispatchBlock(
      id: 'gvcn_discipline_awards',
      title: 'Nề nếp – Khen thưởng – Kỷ luật',
      subtitle: 'Tổng hợp số lượt tuyên dương, khen thưởng và nhắc nhở vi phạm',
      category: 'Học sinh & Chuyên cần',
      allowedRoles: const {ReportRoleGroup.gvcn, ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hasData ? 'KT: ${kt.length} • KL: ${kl.length}' : 'Chưa tải GVCN',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvcn_discipline',
        heading: 'CÔNG TÁC NỀ NẾP, KHEN THƯỞNG VÀ KỶ LUẬT ($hocKy)',
        body: hasData
            ? 'Trong $hocKy, lớp $lopName ghi nhận ${kt.length} lượt khen thưởng/tuyên dương và ${kl.length} lượt nhắc nhở kỷ luật nề nếp trên hệ thống vnEdu.'
            : 'Chưa đồng bộ dữ liệu khen thưởng, kỷ luật lớp $lopName từ vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Tổng hợp Khen thưởng – Kỷ luật lớp $lopName',
                  headers: const ['Nội dung', 'Số lượt', 'Tỷ trọng'],
                  rows: rows,
                  colWeights: const [55, 22, 23],
                  numericCols: const {1, 2},
                ),
              ]
            : const [],
        phraseCategoryKey: 'hanh_kiem_ren_luyen',
      ),
      csvRows: [
        const ['Nội dung', 'Số lượt', 'Tỷ trọng'],
        if (hasData) ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildGvcnBoardingHealthBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String dateStr,
  }) {
    final gvcn = store.gvcnHomeroomData;
    final banTru = (gvcn['banTru'] is List) ? (gvcn['banTru'] as List) : const [];
    final sucKhoe = (gvcn['sucKhoe'] is List) ? (gvcn['sucKhoe'] as List) : const [];
    final lopName = store.activeHomeroomLopName.isNotEmpty ? store.activeHomeroomLopName : 'Lớp CN';
    final classStudents = snap.dashboard.students
        .where((s) => s.lop.trim().toLowerCase() == lopName.trim().toLowerCase())
        .toList();
    final hsCount = store.homeroomStudents.isNotEmpty
        ? store.homeroomStudents.length
        : (classStudents.isNotEmpty
            ? (classStudents.first.classTotal > 0
                ? classStudents.first.classTotal
                : classStudents.length)
            : 0);
    final boardingCount = banTru.isNotEmpty
        ? banTru.length
        : (classStudents.isNotEmpty
            ? (classStudents.first.classBoarding > 0
                ? classStudents.first.classBoarding
                : classStudents.where((s) => s.isBoarding).length)
            : 0);
    final hasData = gvcn.isNotEmpty || boardingCount > 0 || sucKhoe.isNotEmpty;

    final boardingPct = hsCount > 0 ? _fmtPct(boardingCount, hsCount) : '—';
    final healthPct = hsCount > 0 ? _fmtPct(sucKhoe.length, hsCount) : '—';

    final rows = <List<String>>[
      ['Học sinh đăng ký bán trú / suất ăn', '$boardingCount${hsCount > 0 ? "/$hsCount" : ""}', boardingPct],
      ['Hồ sơ theo dõi sức khỏe y tế', '${sucKhoe.length}${hsCount > 0 ? "/$hsCount" : ""}', healthPct],
    ];

    final sb = StringBuffer()
      ..writeln('🍱 BÁN TRÚ (BÁO ĂN) & Y TẾ HỌC ĐƯỜNG — $lopName ($dateStr)');
    if (hasData) {
      sb
        ..writeln(
            '• Số HS bán trú: $boardingCount${hsCount > 0 ? "/$hsCount em ($boardingPct)" : " em"}')
        ..writeln(
            '• Hồ sơ sức khỏe y tế: ${sucKhoe.length}${hsCount > 0 ? "/$hsCount hồ sơ ($healthPct)" : " hồ sơ"}');
    } else {
      sb.writeln('• Chưa tải dữ liệu Bán trú & Y tế học đường lớp $lopName (chạm "Cập nhật vnEdu").');
    }

    return ReportDispatchBlock(
      id: 'gvcn_boarding_health',
      title: 'Bán trú (Báo ăn) & Y tế học đường',
      subtitle: 'Số suất ăn bán trú, tỷ lệ % theo sĩ số lớp và hồ sơ sức khỏe học sinh',
      category: 'Học sinh & Chuyên cần',
      allowedRoles: const {ReportRoleGroup.gvcn, ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hasData
          ? 'Bán trú: $boardingCount${hsCount > 0 ? " ($boardingPct)" : ""} • Y tế: ${sucKhoe.length}'
          : 'Chưa tải GVCN',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvcn_boarding',
        heading: 'CÔNG TÁC BÁN TRÚ VÀ Y TẾ HỌC ĐƯỜNG',
        body: hasData
            ? 'Tính đến ngày $dateStr, lớp $lopName có $boardingCount${hsCount > 0 ? "/$hsCount học sinh ($boardingPct)" : " học sinh"} tham gia bán trú và ${sucKhoe.length}${hsCount > 0 ? "/$hsCount ($healthPct)" : ""} hồ sơ theo dõi y tế học đường đã được cập nhật trên vnEdu.'
            : 'Chưa đồng bộ dữ liệu bán trú và y tế học đường lớp $lopName từ vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Số liệu Bán trú & Y tế lớp $lopName ($dateStr)',
                  headers: const ['Hạng mục', 'Số lượng', 'Tỷ lệ / Sĩ số'],
                  rows: rows,
                  colWeights: const [55, 22, 23],
                  numericCols: const {1, 2},
                ),
              ]
            : const [],
        phraseCategoryKey: 'chuyen_can_si_so',
      ),
      csvRows: [
        const ['Hạng mục', 'Số lượng', 'Tỷ lệ'],
        if (hasData) ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildGvbmGradeBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String teacher,
    required String hocKy,
  }) {
    final stats = snap.gradeStats;
    final lopMon = store.lopMonDay;
    final hasData = stats.isNotEmpty || lopMon.isNotEmpty;

    final rows = <List<String>>[];
    final sb = StringBuffer()
      ..writeln('📝 BÁO CÁO CHẤT LƯỢNG & NHẬP ĐIỂM BỘ MÔN — $teacher ($hocKy)');

    int gradedClassCount = 0;
    int sumGraded = 0;
    int sumTotal = 0;
    int sumTot = 0;
    int sumKha = 0;
    int sumDat = 0;
    int sumChuaDat = 0;

    if (stats.isNotEmpty) {
      final gradedList = stats.where((g) => g.gradedCount > 0).toList();
      final ungradedList = stats.where((g) => g.gradedCount == 0).toList();
      gradedClassCount = gradedList.length;

      for (final g in stats) {
        sumGraded += g.gradedCount;
        sumTotal += g.totalStudents;
        sumTot += g.totCount;
        sumKha += g.khaCount;
        sumDat += g.datCount;
        sumChuaDat += g.chuaDatCount;
      }

      if (sumGraded > 0) {
        final passAll = sumTot + sumKha + sumDat;
        final ktAll = sumTot + sumKha;
        sb
          ..writeln(
              '• Tổng hợp chung ($gradedClassCount/${stats.length} lớp có điểm, $sumGraded/$sumTotal HS — ${_fmtPct(sumGraded, sumTotal)}):')
          ..writeln(
              '  - Đạt trở lên: $passAll/$sumGraded (${_fmtPct(passAll, sumGraded)}) • Khá–Tốt: $ktAll/$sumGraded (${_fmtPct(ktAll, sumGraded)})')
          ..writeln(
              '  - Chi tiết mức: Tốt $sumTot (${_fmtPct(sumTot, sumGraded)}) • Khá $sumKha (${_fmtPct(sumKha, sumGraded)}) • Đạt $sumDat (${_fmtPct(sumDat, sumGraded)}) • Chưa đạt $sumChuaDat (${_fmtPct(sumChuaDat, sumGraded)})');
      } else {
        sb.writeln(
            '• Hiện có ${stats.length} lớp/môn nhưng chưa có cột điểm tổng kết nào được nhập.');
      }

      for (final g in gradedList.take(25)) {
        final passPct = _fmtPct(g.totCount + g.khaCount + g.datCount, g.gradedCount);
        final ktPct = _fmtPct(g.totCount + g.khaCount, g.gradedCount);
        rows.add([
          g.className,
          g.subjectName,
          '${g.gradedCount}/${g.totalStudents}',
          '${g.totCount}',
          '${g.khaCount}',
          '${g.datCount}',
          '${g.chuaDatCount}',
          passPct,
        ]);
        sb.writeln(
            '• ${g.className} (${g.subjectName}): Đạt $passPct • Khá–Tốt $ktPct (T:${g.totCount}, K:${g.khaCount}, Đ:${g.datCount}, CĐ:${g.chuaDatCount})');
      }

      for (final g in ungradedList.take(25)) {
        rows.add([
          g.className,
          g.subjectName,
          '0/${g.totalStudents}',
          '—',
          '—',
          '—',
          '—',
          'Chưa chấm',
        ]);
      }
      if (ungradedList.isNotEmpty) {
        final names = ungradedList.take(8).map((g) => '${g.className} (${g.subjectName})').join(', ');
        sb.writeln(
            '• Chưa có điểm tổng kết (${ungradedList.length} lớp): $names${ungradedList.length > 8 ? ", ..." : ""}');
      }

      if (sumGraded > 0) {
        rows.add([
          'TỔNG',
          '$gradedClassCount/${stats.length} lớp',
          '$sumGraded/$sumTotal',
          '$sumTot',
          '$sumKha',
          '$sumDat',
          '$sumChuaDat',
          _fmtPct(sumTot + sumKha + sumDat, sumGraded),
        ]);
      }
    } else if (lopMon.isNotEmpty) {
      sb.writeln('• Phụ trách giảng dạy ${lopMon.length} lớp/môn (chưa tải điểm tổng kết):');
      for (final m in lopMon.take(15)) {
        final lop = (m['ten_lop'] ?? m['lop'] ?? '').toString();
        final mon = (m['ten_mon'] ?? m['mon'] ?? '').toString();
        rows.add([lop, mon, '—', '—', '—', '—', '—', 'Chưa tải']);
        sb.writeln('  - $lop: $mon');
      }
    } else {
      sb.writeln('• Chưa đồng bộ dữ liệu sổ điểm bộ môn (chạm "Cập nhật vnEdu" để tải).');
    }

    final badge = sumGraded > 0
        ? '$gradedClassCount/${stats.length} lớp • Đạt ${_fmtPct(sumTot + sumKha + sumDat, sumGraded)}'
        : (stats.isNotEmpty
            ? '${stats.length} lớp (chưa có điểm TK)'
            : (lopMon.isNotEmpty ? '${lopMon.length} lớp/môn' : 'Chưa đồng bộ'));

    return ReportDispatchBlock(
      id: 'gvbm_grade_audit',
      title: 'Tiến độ nhập điểm & Phổ điểm GVBM',
      subtitle: 'Tỷ lệ Đạt chung, Khá–Tốt & phổ điểm từng lớp giảng dạy (lọc riêng lớp chưa chấm)',
      category: 'Chuyên môn & Điểm số',
      allowedRoles: const {
        ReportRoleGroup.gvbm,
        ReportRoleGroup.tcm,
        ReportRoleGroup.bgh,
      },
      hasData: hasData,
      kpiBadge: badge,
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvbm_grade',
        heading: 'KẾT QUẢ GIẢNG DẠY VÀ NHẬP ĐIỂM BỘ MÔN ($hocKy)',
        body: sumGraded > 0
            ? 'Trong $hocKy, đồng chí $teacher đã hoàn thành nhập điểm $sumGraded/$sumTotal lượt học sinh (${_fmtPct(sumGraded, sumTotal)}) tại $gradedClassCount/${stats.length} lớp; tỷ lệ Đạt trở lên đạt ${_fmtPct(sumTot + sumKha + sumDat, sumGraded)} và Khá – Tốt đạt ${_fmtPct(sumTot + sumKha, sumGraded)}:'
            : 'Kết quả thực hiện chương trình và tình hình cập nhật sổ điểm bộ môn do đồng chí $teacher phụ trách trong $hocKy:',
        tables: rows.isNotEmpty
            ? [
                ReportTableData(
                  title: 'Thống kê chất lượng bộ môn ($hocKy)',
                  headers: const ['Lớp', 'Môn', 'Đã chấm', 'Tốt', 'Khá', 'Đạt', 'CĐ', '% Đạt'],
                  rows: rows,
                  colWeights: const [12, 22, 14, 9, 9, 9, 9, 16],
                  numericCols: const {2, 3, 4, 5, 6, 7},
                ),
              ]
            : const [],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Lớp', 'Môn', 'Đã chấm', 'Tốt', 'Khá', 'Đạt', 'Chưa đạt', 'Tỷ lệ đạt'],
        ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildGvbmSdbKySoBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String teacher,
  }) {
    final unsignedSdb = store.unsignedSdbCount;
    final kySoGvbm = store.kySoGvbmPending;
    final kySoGvcn = store.kySoGvcnReady;
    final signedSdb = snap.dashboard.signedSlotKeys.length;
    final totalSdb = signedSdb + unsignedSdb;
    final totalKySoPending = kySoGvbm + kySoGvcn;
    final hasData = totalSdb > 0 || totalKySoPending > 0;
    final signedPct = totalSdb > 0 ? _fmtPct(signedSdb, totalSdb) : '—';

    final rows = <List<String>>[
      ['Tiết Sổ đầu bài đã ký / ghi nhận', '$signedSdb', signedPct],
      ['Tiết Sổ đầu bài chưa ký', '$unsignedSdb', totalSdb > 0 ? _fmtPct(unsignedSdb, totalSdb) : '—'],
      ['Sổ chờ ký số SmartCA (GVBM)', '$kySoGvbm', kySoGvbm == 0 ? 'Đã hoàn thành' : 'Cần ký'],
      ['Sổ sẵn sàng ký (GVCN)', '$kySoGvcn', kySoGvcn == 0 ? 'Đã hoàn thành' : 'Chờ ký'],
    ];

    final sb = StringBuffer()..writeln('✍️ TÌNH HÌNH SỔ ĐẦU BÀI & KÝ SỐ SMARTCA — $teacher');
    if (hasData) {
      sb
        ..writeln('• Tiến độ ký Sổ đầu bài: $signedSdb/$totalSdb tiết (đạt $signedPct)${unsignedSdb > 0 ? " • Còn chưa ký: $unsignedSdb tiết" : " — Đủ 100%"}')
        ..writeln(
            '• Ký số SmartCA: ${totalKySoPending == 0 ? "Đã hoàn thành (0 sổ tồn đọng)" : "GVBM chờ ký ($kySoGvbm) • GVCN sẵn sàng ký ($kySoGvcn)"}');
    } else {
      sb.writeln('• Chưa đồng bộ dữ liệu Sổ đầu bài & Ký số SmartCA (chạm "Cập nhật vnEdu").');
    }

    return ReportDispatchBlock(
      id: 'gvbm_sdb_kyso',
      title: 'Sổ đầu bài & Ký số SmartCA',
      subtitle: 'Tỷ lệ % tiết SĐB đã ký, số tiết còn thiếu và tiến độ ký số SmartCA',
      category: 'Hồ sơ & Ký số',
      allowedRoles: const {
        ReportRoleGroup.gvbm,
        ReportRoleGroup.tcm,
        ReportRoleGroup.bgh,
      },
      hasData: hasData,
      kpiBadge: hasData
          ? (totalSdb > 0 ? 'SĐB $signedPct ($signedSdb/$totalSdb)' : 'Chờ ký: $totalKySoPending')
          : 'Chưa đồng bộ',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvbm_sdb',
        heading: 'THỰC HIỆN QUY CHẾ SỔ ĐẦU BÀI VÀ KÝ SỐ ĐIỆN TỬ',
        body: hasData
            ? 'Tính đến thời điểm báo cáo, đồng chí $teacher đã ghi nhận và ký $signedSdb/$totalSdb tiết Sổ đầu bài (đạt $signedPct, còn chưa ký $unsignedSdb tiết); hồ sơ chờ ký số SmartCA gồm $kySoGvbm sổ GVBM và $kySoGvcn sổ GVCN:'
            : 'Chưa đồng bộ dữ liệu Sổ đầu bài và ký số SmartCA từ hệ thống vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Thống kê Sổ đầu bài & Ký số ($teacher)',
                  headers: const ['Chỉ tiêu theo dõi', 'Số lượng', 'Tỷ lệ / Trạng thái'],
                  rows: rows,
                  colWeights: const [55, 20, 25],
                  numericCols: const {1, 2},
                ),
              ]
            : const [],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Chỉ tiêu', 'Số lượng', 'Tỷ lệ / Trạng thái'],
        if (hasData) ...rows,
      ],
    );
  }

  static ReportDispatchBlock _buildGvbmLbgGiaoAnBlock({
    required ReportAppSnapshot snap,
    required AppSharedDataStore store,
    required String teacher,
  }) {
    final lessons = store.lessonsCount > 0 ? store.lessonsCount : snap.dashboard.lessons.length;
    final gaUnsigned = store.giaoAnUnsignedGv;
    final gaPending = store.giaoAnPendingReview;
    final gaTotalAction = gaUnsigned + gaPending;
    final hasData = lessons > 0 || gaTotalAction > 0;

    final rows = <List<String>>[
      ['Tổng số tiết Lịch báo giảng / TKB đã đồng bộ', '$lessons', lessons > 0 ? 'Đã đồng bộ' : 'Chưa có'],
      ['Giáo án điện tử chưa ký số GV', '$gaUnsigned', gaUnsigned == 0 ? 'Hoàn thành' : 'Cần ký số'],
      ['Giáo án đang chờ Tổ/BGH duyệt', '$gaPending', gaPending == 0 ? 'Đã duyệt đủ' : 'Đang chờ duyệt'],
    ];

    final sb = StringBuffer()..writeln('📅 LỊCH BÁO GIẢNG & GIÁO ÁN ĐIỆN TỬ — $teacher');
    if (hasData) {
      sb.writeln('• Số tiết LBG/TKB đã đồng bộ: $lessons tiết');
      if (gaTotalAction == 0) {
        sb.writeln('• Giáo án điện tử: Đã ký số & trình duyệt đầy đủ (0 tồn đọng).');
      } else {
        sb
          ..writeln('• Giáo án chưa ký số GV: $gaUnsigned')
          ..writeln('• Giáo án đang chờ Tổ/BGH duyệt: $gaPending');
      }
    } else {
      sb.writeln('• Chưa đồng bộ Lịch báo giảng & Giáo án điện tử (chạm "Cập nhật vnEdu").');
    }

    return ReportDispatchBlock(
      id: 'gvbm_lbg_giaoan',
      title: 'Lịch báo giảng (LBG) & Giáo án điện tử',
      subtitle: 'Tổng số tiết LBG/TKB đã lên và trạng thái ký/duyệt giáo án điện tử',
      category: 'Hồ sơ & Ký số',
      allowedRoles: const {
        ReportRoleGroup.gvbm,
        ReportRoleGroup.tcm,
        ReportRoleGroup.bgh,
      },
      hasData: hasData,
      kpiBadge: hasData
          ? '$lessons tiết${gaTotalAction > 0 ? " • GA tồn: $gaTotalAction" : " • GA đủ 100%"}'
          : 'Chưa đồng bộ',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvbm_lbg',
        heading: 'THỰC HIỆN LỊCH BÁO GIẢNG VÀ HỒ SƠ GIÁO ÁN ĐIỆN TỬ',
        body: hasData
            ? 'Đồng chí $teacher đã đồng bộ $lessons tiết Lịch báo giảng/TKB; tình trạng hồ sơ Giáo án điện tử: ${gaTotalAction == 0 ? "đã ký số và phê duyệt đầy đủ, không có tồn đọng" : "còn $gaUnsigned giáo án chưa ký số và $gaPending giáo án chờ duyệt"}:'
            : 'Chưa đồng bộ dữ liệu Lịch báo giảng và Giáo án điện tử từ vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Thống kê LBG & Giáo án ($teacher)',
                  headers: const ['Nội dung hồ sơ', 'Số lượng', 'Trạng thái'],
                  rows: rows,
                  colWeights: const [55, 20, 25],
                  numericCols: const {1},
                ),
              ]
            : const [],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Nội dung hồ sơ', 'Số lượng', 'Trạng thái'],
        if (hasData) ...rows,
      ],
    );
  }

  /// Tạo bản tin tổng hợp sạch đẹp (dán thẳng Zalo / Email / SLL) từ các mảng dữ liệu đã chọn
  static String buildZaloSummaryText(
    List<ReportDispatchBlock> selected, {
    required AppSharedDataStore store,
    String customTitle = '',
    String fallbackSchoolName = '',
  }) {
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final rawSchool = store.effectiveSchoolName.trim().isNotEmpty
        ? store.effectiveSchoolName.trim()
        : (fallbackSchoolName.trim().isNotEmpty
            ? fallbackSchoolName.trim()
            : store.detectedSchoolName.trim());
    final school = rawSchool.isNotEmpty ? rawSchool.toUpperCase() : 'NHÀ TRƯỜNG';
    final sender = store.effectiveTeacherName.isNotEmpty
        ? store.effectiveTeacherName
        : 'Cán bộ / Giáo viên';
    final roleLine = store.shortRoles.isNotEmpty ? ' (${store.shortRoles.join(' / ')})' : '';
    final headerTitle = customTitle.trim().isNotEmpty
        ? customTitle.trim().toUpperCase()
        : (selected.length == 1
            ? selected.first.title.toUpperCase()
            : 'BÁO CÁO TỔNG HỢP SỐ LIỆU');

    final sb = StringBuffer()
      ..writeln('📌 $headerTitle')
      ..writeln('🏫 $school — Ngày $dateStr')
      ..writeln('👤 Người báo cáo: $sender$roleLine')
      ..writeln('────────────────────');
    for (int i = 0; i < selected.length; i++) {
      if (i > 0) sb.writeln('');
      sb.writeln(selected[i].plainSummary);
    }
    sb
      ..writeln('────────────────────')
      ..writeln('Trân trọng báo cáo!');
    return sb.toString().trim();
  }

  /// Gộp các mảng dữ liệu đã chọn thành 1 văn bản hành chính chuẩn Nghị định 30/2020/NĐ-CP
  static SavedReportDraft buildCombinedDecree30Draft(
    List<ReportDispatchBlock> selected, {
    required ReportHeaderConfig baseHeader,
    required AppSharedDataStore store,
    required ReportRoleGroup activeRole,
    String customTitle = '',
  }) {
    final extractTitle = customTitle.trim().isNotEmpty
        ? customTitle.trim()
        : (selected.length == 1
            ? 'Về việc ${selected.first.title.toLowerCase()}'
            : 'Tổng hợp số liệu công tác (${selected.length} nội dung)');

    final sections = <ReportSectionDraft>[];
    const romans = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII'];
    for (int i = 0; i < selected.length; i++) {
      final prefix = i < romans.length ? '${romans[i]}. ' : '${i + 1}. ';
      final base = selected[i].section;
      sections.add(
        base.copyWith(
          heading: '$prefix${base.heading}',
        ),
      );
    }

    final signerAuth = activeRole == ReportRoleGroup.bgh
        ? 'HIỆU TRƯỞNG'
        : (activeRole == ReportRoleGroup.tcm
            ? 'TỔ TRƯỞNG CHUYÊN MÔN'
            : (activeRole == ReportRoleGroup.gvcn
                ? 'GIÁO VIÊN CHỦ NHIỆM'
                : 'NGƯỜI BÁO CÁO'));

    final header = baseHeader.copyWith(
      issuingOrg: store.effectiveSchoolName.isNotEmpty
          ? store.effectiveSchoolName.toUpperCase()
          : baseHeader.issuingOrg,
      schoolYear: store.effectiveSchoolYear.isNotEmpty
          ? store.effectiveSchoolYear
          : baseHeader.schoolYear,
      periodLabel: store.hocKyLabel,
      titleType: 'BÁO CÁO',
      docTypeAbbr: 'BC',
      extractTitle: extractTitle,
      signerAuthority: signerAuth,
      signerName: store.effectiveTeacherName.isNotEmpty
          ? store.effectiveTeacherName
          : baseHeader.signerName,
    );

    return SavedReportDraft(
      id: 'quick_${DateTime.now().millisecondsSinceEpoch}',
      templateId: 'quick_dispatch_combined',
      roleGroup: activeRole,
      name: extractTitle,
      header: header,
      openingParagraph:
          'Thực hiện kế hoạch nhiệm vụ năm học ${header.schoolYear}, căn cứ dữ liệu cập nhật trực tiếp trên hệ thống quản lý nhà trường vnEdu, báo cáo tổng hợp tình hình thực hiện các nội dung như sau:',
      sections: sections,
      closingParagraph:
          'Trên đây là báo cáo tổng hợp số liệu thực tế. Kính trình cấp trên xem xét, chỉ đạo thực hiện./.',
    );
  }

  /// Xuất file Word (.docx chuẩn NĐ 30/2020) trực tiếp từ các mảng đã chọn
  static Future<String> exportBlocksDocx(
    List<ReportDispatchBlock> selected, {
    required ReportHeaderConfig baseHeader,
    required AppSharedDataStore store,
    required ReportRoleGroup activeRole,
    String customTitle = '',
  }) async {
    final draft = buildCombinedDecree30Draft(
      selected,
      baseHeader: baseHeader,
      store: store,
      activeRole: activeRole,
      customTitle: customTitle,
    );
    return ReportDocxExportService.exportReportDocx(draft);
  }

  /// Xuất file bảng số liệu Excel (.csv UTF-8 BOM mở chuẩn tiếng Việt trên Excel) và mở chia sẻ
  static Future<String> exportBlocksCsv(
    List<ReportDispatchBlock> selected, {
    required AppSharedDataStore store,
    String customTitle = '',
  }) async {
    String esc(String cell) {
      final clean = cell.replaceAll('\r', ' ').replaceAll('\n', ' ');
      if (clean.contains(',') || clean.contains('"')) {
        return '"${clean.replaceAll('"', '""')}"';
      }
      return clean;
    }

    final sb = StringBuffer();
    final school = store.effectiveSchoolName.isNotEmpty ? store.effectiveSchoolName : 'Nhà trường';
    sb.writeln(esc('BÁO CÁO SỐ LIỆU — $school'));
    sb.writeln('');
    for (final b in selected) {
      sb.writeln(esc('=== ${b.title.toUpperCase()} ==='));
      for (final r in b.csvRows) {
        sb.writeln(r.map(esc).join(','));
      }
      sb.writeln('');
    }

    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final rawName = customTitle.trim().isNotEmpty ? customTitle.trim() : 'BaoCao_SoLieu';
    final safe = rawName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final path = '${dir.path}/${safe}_$stamp.csv';
    final file = File(path);
    // UTF-8 BOM (EF BB BF) so Microsoft Excel opens Vietnamese cleanly
    final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(sb.toString())];
    await file.writeAsBytes(bytes, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/csv')],
      subject: customTitle.trim().isNotEmpty ? customTitle.trim() : 'Bảng số liệu báo cáo',
    );
    return path;
  }

  /// Chia sẻ trực tiếp bản tin tổng hợp sang Zalo / Messenger / Email
  static Future<void> shareZaloSummary(String text, {String? subject}) async {
    await Share.share(text, subject: subject);
  }
}
