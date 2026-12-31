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
/// - Chia sẻ tin nhắn Zalo / Email, Xuất Word (.docx chuẩn NĐ 30), Xuất Excel (.csv UTF-8 BOM)
/// - Đồng bộ số liệu sống trực tiếp từ vnEdu 1 chạm theo đúng quyền vai trò
class ReportQuickDispatchService {
  ReportQuickDispatchService._();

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
      // Nếu chưa nhận diện vai trò từ vnEdu, cho xem mặc định GVBM & GVCN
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

    final blocks = <ReportDispatchBlock>[];

    // 1. Cơ cấu Trường, Điểm trường & Nhân sự
    blocks.add(_buildSchoolOverviewBlock(
      snap: snap,
      store: store,
      school: school,
      namHoc: namHoc,
      hocKy: hocKy,
      dateStr: dateStr,
    ));

    // 2. BGH/TCM: Tiến độ nhập điểm toàn trường
    blocks.add(_buildBghGradeProgressBlock(
      store: store,
      school: school,
      hocKy: hocKy,
      dateStr: dateStr,
    ));

    // 3. BGH/TCM: Tiến độ phê duyệt Giáo án, LBG, Sổ CN & KHCN
    blocks.add(_buildBghApprovalsBlock(
      store: store,
      school: school,
      dateStr: dateStr,
    ));

    // 4. BGH/TCM: Nhân sự & Lương / Thâm niên
    blocks.add(_buildStaffSalaryBlock(
      snap: snap,
      store: store,
      school: school,
    ));

    // 5. BGH: Trạng thái Khóa sổ & Quản trị hệ thống
    blocks.add(_buildBghLocksBlock(
      store: store,
      school: school,
      dateStr: dateStr,
    ));

    // 6. GVCN: Sĩ số lớp chủ nhiệm & Điểm danh / Chuyên cần
    blocks.add(_buildGvcnAttendanceBlock(
      snap: snap,
      store: store,
      dateStr: dateStr,
    ));

    // 7. GVCN: Hạnh kiểm / Rèn luyện & Nhận xét Học bạ TT22
    blocks.add(_buildGvcnConductBlock(
      snap: snap,
      store: store,
      hocKy: hocKy,
    ));

    // 8. GVCN: Nề nếp – Khen thưởng – Kỷ luật
    blocks.add(_buildGvcnDisciplineBlock(
      store: store,
      hocKy: hocKy,
    ));

    // 9. GVCN: Bán trú (Báo ăn) & Y tế học đường
    blocks.add(_buildGvcnBoardingHealthBlock(
      snap: snap,
      store: store,
      dateStr: dateStr,
    ));

    // 10. GVBM: Tiến độ nhập điểm, Phổ điểm & Thiếu cột điểm
    blocks.add(_buildGvbmGradeBlock(
      snap: snap,
      store: store,
      teacher: teacher,
      hocKy: hocKy,
    ));

    // 11. GVBM: Sổ đầu bài, Ký số SmartCA & Thống kê tiết dạy
    blocks.add(_buildGvbmSdbKySoBlock(
      snap: snap,
      store: store,
      teacher: teacher,
    ));

    // 12. GVBM: Lịch báo giảng (LBG), TKB & Giáo án điện tử
    blocks.add(_buildGvbmLbgGiaoAnBlock(
      snap: snap,
      store: store,
      teacher: teacher,
    ));

    return blocks;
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
    final hasData = totalStudents > 0 || totalClasses > 0 || totalStaff > 0 || campuses.isNotEmpty;

    final sb = StringBuffer()
      ..writeln('🏫 TỔNG QUAN QUY MÔ TRƯỜNG ($dateStr)')
      ..writeln('• Đơn vị: $school (${store.capHocLabel}) — Năm học $namHoc ($hocKy)')
      ..writeln('• Quy mô: ${totalClasses > 0 ? "$totalClasses lớp" : "chưa đồng bộ"} • ${totalStudents > 0 ? "$totalStudents học sinh" : "chưa đồng bộ HS"}')
      ..writeln('• Đội ngũ CBGV: ${totalStaff > 0 ? "$totalStaff giáo viên/nhân sự" : "chưa đồng bộ"}');
    if (campuses.isNotEmpty) {
      final names = campuses
          .map((c) => (c['ten'] ?? c['ten_diem_truong'] ?? c['name'] ?? '').toString().trim())
          .where((e) => e.isNotEmpty)
          .take(6)
          .join(', ');
      sb.writeln('• Điểm trường (${campuses.length}): ${names.isNotEmpty ? names : "${campuses.length} điểm"}');
    }

    final rows = <List<String>>[
      ['Đơn vị', school],
      ['Cấp học / Năm học', '${store.capHocLabel} • $namHoc ($hocKy)'],
      ['Tổng số lớp', totalClasses > 0 ? '$totalClasses' : '—'],
      ['Tổng số học sinh', totalStudents > 0 ? '$totalStudents' : '—'],
      ['Tổng số CBGV', totalStaff > 0 ? '$totalStaff' : '—'],
      ['Số điểm trường', campuses.isNotEmpty ? '${campuses.length}' : '—'],
    ];

    return ReportDispatchBlock(
      id: 'school_overview',
      title: 'Cơ cấu Trường, Điểm trường & Nhân sự',
      subtitle: 'Quy mô lớp, tổng học sinh, đội ngũ CBGV và danh sách điểm trường',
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
        body:
            'Tính đến ngày $dateStr ($hocKy, năm học $namHoc), $school (${store.capHocLabel}) duy trì ổn định quy mô trường lớp, đội ngũ cán bộ giáo viên và các điểm trường trực thuộc theo bảng tổng hợp sau:',
        tables: [
          ReportTableData(
            title: 'Bảng tổng hợp quy mô $school ($namHoc)',
            headers: const ['Chỉ tiêu thống kê', 'Số liệu thực tế'],
            rows: rows,
            colWeights: const [45, 55],
          ),
        ],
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
    final sb = StringBuffer()
      ..writeln('📊 TIẾN ĐỘ NHẬP ĐIỂM TOÀN TRƯỜNG — $hocKy ($dateStr)')
      ..writeln('• Đơn vị: $school');

    if (hasData) {
      sb.writeln('• Tổng số mục thống kê: ${items.length}');
      for (int i = 0; i < items.length && i < 25; i++) {
        final it = items[i];
        final ten = (it['ten_lop'] ?? it['ten_mon'] ?? it['ten_gv'] ?? it['ten'] ?? it['name'] ?? 'Mục ${i + 1}')
            .toString()
            .trim();
        final daNhap = (it['da_nhap'] ?? it['so_da_nhap'] ?? it['completed'] ?? it['ty_le'] ?? '—')
            .toString()
            .trim();
        final tong = (it['tong'] ?? it['tong_so'] ?? it['total'] ?? '—').toString().trim();
        final thieu = (it['chua_nhap'] ?? it['con_thieu'] ?? it['missing'] ?? '—').toString().trim();
        rows.add(['${i + 1}', ten, daNhap, tong, thieu]);
        if (i < 10) {
          sb.writeln('  ${i + 1}. $ten: Đã nhập $daNhap / $tong (Thiếu: $thieu)');
        }
      }
      if (items.length > 10) {
        sb.writeln('  ... và ${items.length - 10} mục khác (xem đầy đủ trong file Word/Excel).');
      }
    } else {
      sb.writeln('• Chưa tải dữ liệu Giám sát BGH. Hãy chạm "Cập nhật từ vnEdu" ở trên.');
    }

    return ReportDispatchBlock(
      id: 'bgh_grade_progress',
      title: 'Tiến độ nhập điểm toàn trường',
      subtitle: 'Tổng hợp số cột đã nhập, còn thiếu theo lớp/môn/GV toàn trường',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh, ReportRoleGroup.tcm},
      hasData: hasData,
      kpiBadge: hasData ? '${items.length} mục nhập điểm' : 'Chưa tải BGH',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_bgh_grade',
        heading: 'TIẾN ĐỘ NHẬP ĐIỂM TOÀN TRƯỜNG ($hocKy)',
        body: hasData
            ? 'Qua kiểm tra trực tiếp trên hệ thống vnEdu ngày $dateStr, tình hình cập nhật điểm số của các lớp/bộ môn tại $school được tổng hợp như sau:'
            : 'Chưa đồng bộ dữ liệu tiến độ nhập điểm toàn trường từ vnEdu.',
        tables: hasData
            ? [
                ReportTableData(
                  title: 'Thống kê tiến độ nhập điểm toàn trường ($hocKy)',
                  headers: const ['STT', 'Lớp / Môn / GV', 'Đã nhập', 'Tổng', 'Còn thiếu'],
                  rows: rows,
                  colWeights: const [8, 44, 16, 16, 16],
                  numericCols: const {0, 2, 3, 4},
                ),
              ]
            : const [],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['STT', 'Lớp / Môn / GV', 'Đã nhập', 'Tổng', 'Còn thiếu'],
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
    final pendingGa = (bgh['giaoAnChoDuyet'] is List) ? (bgh['giaoAnChoDuyet'] as List).length : store.giaoAnPendingReview;
    final pendingLbg = (bgh['lbgChoDuyet'] is List) ? (bgh['lbgChoDuyet'] as List).length : 0;
    final pendingScn = (bgh['soCnChoDuyet'] is List) ? (bgh['soCnChoDuyet'] as List).length : 0;
    final kySoBgh = store.kySoBghPending;
    final hasData = bgh.isNotEmpty || store.giaoAnPendingReview > 0 || kySoBgh > 0;

    final rows = <List<String>>[
      ['Giáo án điện tử chờ duyệt', '$pendingGa'],
      ['Lịch báo giảng chờ kiểm tra/duyệt', '$pendingLbg'],
      ['Sổ chủ nhiệm chờ phê duyệt', '$pendingScn'],
      ['Sổ đầu bài / Học bạ chờ BGH ký số', '$kySoBgh'],
    ];

    final sb = StringBuffer()
      ..writeln('✅ TIẾN ĐỘ PHÊ DUYỆT & KÝ SỐ HỒ SƠ CHUYÊN MÔN ($dateStr)')
      ..writeln('• Đơn vị: $school')
      ..writeln('• Giáo án chờ duyệt: $pendingGa')
      ..writeln('• Lịch báo giảng chờ duyệt: $pendingLbg')
      ..writeln('• Sổ chủ nhiệm chờ duyệt: $pendingScn')
      ..writeln('• Sổ chờ BGH ký số SmartCA: $kySoBgh');

    return ReportDispatchBlock(
      id: 'bgh_approvals',
      title: 'Phê duyệt Giáo án, LBG & Sổ chuyên môn',
      subtitle: 'Thống kê hồ sơ chờ duyệt và ký số thuộc thẩm quyền BGH / Tổ CM',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh, ReportRoleGroup.tcm},
      hasData: hasData,
      kpiBadge: hasData
          ? 'GA:$pendingGa • LBG:$pendingLbg • Ký:$kySoBgh'
          : 'Chưa tải BGH',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_bgh_approvals',
        heading: 'CÔNG TÁC KIỂM TRA, PHÊ DUYỆT VÀ KÝ SỐ HỒ SƠ',
        body:
            'Tính đến ngày $dateStr, tình hình tiếp nhận, phê duyệt giáo án điện tử, lịch báo giảng, sổ chủ nhiệm và ký số hồ sơ điện tử của Ban Giám hiệu / Tổ chuyên môn như sau:',
        tables: [
          ReportTableData(
            title: 'Tổng hợp hồ sơ chờ phê duyệt & ký số ($dateStr)',
            headers: const ['Loại hồ sơ chuyên môn', 'Số lượng đang chờ'],
            rows: rows,
            colWeights: const [70, 30],
            numericCols: const {1},
          ),
        ],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Loại hồ sơ', 'Số lượng chờ duyệt/ký'],
        ...rows,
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
    final hasData = staff.isNotEmpty || store.dsGvTbm.isNotEmpty;

    final rows = <List<String>>[];
    if (staff.isNotEmpty) {
      for (int i = 0; i < staff.length && i < 40; i++) {
        final s = staff[i];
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

    final sb = StringBuffer()
      ..writeln('👥 THỐNG KÊ NHÂN SỰ & CHẾ ĐỘ LƯƠNG — $school')
      ..writeln('• Tổng số CBGV ghi nhận: ${rows.length}')
      ..writeln('• Sắp đến hạn nâng bậc/thâm niên: ${dueSoon.length} đồng chí');
    if (dueSoon.isNotEmpty) {
      sb.writeln('• Danh sách cần lưu ý: ${dueSoon.take(8).map((e) => e.name).join(', ')}');
    }

    return ReportDispatchBlock(
      id: 'bgh_staff_salary',
      title: 'Nhân sự, Hạng bậc & Nâng lương/Thâm niên',
      subtitle: 'Danh sách CBGV, tổ chuyên môn, hệ số và cảnh báo đến hạn nâng lương',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh, ReportRoleGroup.tcm},
      hasData: hasData,
      kpiBadge: hasData
          ? '${rows.length} CBGV${dueSoon.isNotEmpty ? " • ${dueSoon.length} đến hạn" : ""}'
          : 'Chưa đồng bộ',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_staff_salary',
        heading: 'TÌNH HÌNH ĐỘI NGŨ CÁN BỘ, GIÁO VIÊN VÀ CHẾ ĐỘ CHÍNH SÁCH',
        body:
            'Đội ngũ cán bộ, giáo viên hiện có ${rows.length} đồng chí; trong đó có ${dueSoon.length} đồng chí sắp đến hạn xét nâng bậc lương/phụ cấp thâm niên nhà giáo.',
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
    final locks = (bgh['locks'] is Map) ? Map<String, dynamic>.from(bgh['locks'] as Map) : const <String, dynamic>{};
    final hasData = locks.isNotEmpty || bgh.isNotEmpty;

    String lockLabel(dynamic v) {
      if (v == null) return 'Chưa rõ';
      if (v == true || v == 1 || v == '1') return '🔒 Đang khóa';
      return '🔓 Đang mở';
    }

    final rows = <List<String>>[
      ['Sổ điểm toàn trường', lockLabel(locks['so_diem'] ?? locks['diem'])],
      ['Điểm danh chuyên cần', lockLabel(locks['diem_danh'])],
      ['Đánh giá Hạnh kiểm / Rèn luyện', lockLabel(locks['hanh_kiem'])],
    ];

    final sb = StringBuffer()
      ..writeln('🔐 TRẠNG THÁI KHÓA SỔ TOÀN TRƯỜNG ($dateStr)')
      ..writeln('• Đơn vị: $school');
    for (final r in rows) {
      sb.writeln('• ${r[0]}: ${r[1]}');
    }

    return ReportDispatchBlock(
      id: 'bgh_locks_status',
      title: 'Trạng thái Khóa sổ toàn trường',
      subtitle: 'Tình trạng khóa/mở Sổ điểm, Điểm danh và Hạnh kiểm trên vnEdu',
      category: 'Quản trị & Toàn trường',
      allowedRoles: const {ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hasData ? 'Đã đồng bộ' : 'Chưa tải BGH',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_bgh_locks',
        heading: 'CÔNG TÁC QUẢN LÝ KHÓA SỔ ĐIỆN TỬ TRÊN VNEDU',
        body:
            'Trạng thái khóa/mở các phân hệ sổ điện tử của $school tại thời điểm báo cáo ($dateStr):',
        tables: [
          ReportTableData(
            title: 'Trạng thái khóa sổ điện tử ($dateStr)',
            headers: const ['Phân hệ sổ điện tử', 'Trạng thái'],
            rows: rows,
            colWeights: const [65, 35],
          ),
        ],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Phân hệ', 'Trạng thái'],
        ...rows,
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
            ? (store.lopCnList.first['ten'] ?? store.lopCnList.first['ten_lop'] ?? 'Lớp CN').toString()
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
        : classStudents
            .where((s) => s.gioiTinh.toLowerCase().contains('nữ'))
            .length;
    final att = snap.attendanceHistory.where((a) => a.total > 0).toList();
    final hasData = hsCount > 0 || att.isNotEmpty;

    final rows = <List<String>>[];
    for (int i = 0; i < att.length && i < 20; i++) {
      final a = att[i];
      final rate = '${((a.present * 100.0) / a.total).toStringAsFixed(1)}%';
      rows.add([
        a.dateLabel.trim().isNotEmpty ? a.dateLabel.trim() : dateStr,
        a.className,
        '${a.total}',
        '${a.present}',
        '${a.absent}',
        rate,
      ]);
    }

    final sb = StringBuffer()
      ..writeln('📋 BÁO CÁO SĨ SỐ & CHUYÊN CẦN — $lopName ($dateStr)')
      ..writeln(
          '• Sĩ số lớp hiện tại: ${hsCount > 0 ? "$hsCount học sinh${femaleCount > 0 ? " (Nữ: $femaleCount)" : ""}" : "chưa đồng bộ"}');
    if (att.isNotEmpty) {
      final latest = att.first;
      final rate = ((latest.present * 100.0) / latest.total).toStringAsFixed(1);
      final dLbl = latest.dateLabel.trim();
      final ctxLbl = dLbl.isNotEmpty ? '$dLbl — ${latest.className}' : latest.className;
      sb.writeln('• Buổi điểm danh gần nhất ($ctxLbl): Có mặt ${latest.present}/${latest.total} ($rate%), Vắng ${latest.absent}.');
    } else if (hsCount > 0) {
      sb.writeln('• Điểm danh ngày: Chưa ghi nhận buổi điểm danh mới hôm nay.');
    }

    return ReportDispatchBlock(
      id: 'gvcn_attendance',
      title: 'Sĩ số & Điểm danh / Chuyên cần',
      subtitle: 'Sĩ số lớp chủ nhiệm, có mặt/vắng và tỷ lệ duy trì chuyên cần',
      category: 'Học sinh & Chuyên cần',
      allowedRoles: const {ReportRoleGroup.gvcn, ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hsCount > 0
          ? '$lopName • $hsCount HS'
          : (att.isNotEmpty ? '${att.length} buổi ĐD' : 'Chưa đồng bộ'),
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvcn_attendance',
        heading: 'SĨ SỐ VÀ TÌNH HÌNH CHUYÊN CẦN LỚP $lopName',
        body:
            'Tính đến ngày $dateStr, lớp $lopName duy trì sĩ số $hsCount học sinh. Tình hình chuyên cần qua các buổi điểm danh gần nhất được tổng hợp dưới đây:',
        tables: rows.isNotEmpty
            ? [
                ReportTableData(
                  title: 'Bảng tổng hợp chuyên cần gần nhất',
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
        if (rows.isNotEmpty) ...rows else [dateStr, lopName, '$hsCount', '—', '—', '—'],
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
        ? (gvcn['students'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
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
    final hasData = total > 0;
    String pct(int n) => total > 0 ? '${((n * 100.0) / total).toStringAsFixed(1)}%' : '0%';

    final rows = <List<String>>[
      ['Tốt', '$tot', pct(tot)],
      ['Khá', '$kha', pct(kha)],
      ['Đạt', '$dat', pct(dat)],
      ['Chưa đạt', '$chuaDat', pct(chuaDat)],
      if (chuaXep > 0) ['Chưa xếp loại', '$chuaXep', pct(chuaXep)],
    ];

    final sb = StringBuffer()
      ..writeln('🎓 HẠNH KIỂM / RÈN LUYỆN (TT 22) — $lopName ($hocKy)')
      ..writeln('• Sĩ số: $total HS')
      ..writeln('• Tốt: $tot (${pct(tot)}) • Khá: $kha (${pct(kha)}) • Đạt: $dat (${pct(dat)}) • Chưa đạt: $chuaDat (${pct(chuaDat)})');
    if (chuaXep > 0) {
      sb.writeln('• Chưa xếp loại: $chuaXep HS');
    }

    return ReportDispatchBlock(
      id: 'gvcn_conduct_tt22',
      title: 'Hạnh kiểm / Rèn luyện & Học bạ TT22',
      subtitle: 'Thống kê số lượng & tỷ lệ Tốt / Khá / Đạt / Chưa đạt của lớp chủ nhiệm',
      category: 'Học sinh & Chuyên cần',
      allowedRoles: const {ReportRoleGroup.gvcn, ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hasData ? '$total HS • Tốt: $tot' : 'Chưa tải GVCN',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvcn_conduct',
        heading: 'KẾT QUẢ RÈN LUYỆN / HẠNH KIỂM HỌC SINH ($hocKy)',
        body:
            'Kết quả đánh giá mức rèn luyện của $total học sinh lớp $lopName trong $hocKy theo Thông tư 22/2021/TT-BGDĐT:',
        tables: hasData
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
    final hasData = gvcn.isNotEmpty;

    final rows = <List<String>>[
      ['Khen thưởng / Tuyên dương', '${kt.length}'],
      ['Kỷ luật / Nhắc nhở nề nếp', '${kl.length}'],
    ];

    final sb = StringBuffer()
      ..writeln('🏅 NỀ NẾP – KHEN THƯỞNG – KỶ LUẬT — $lopName ($hocKy)')
      ..writeln('• Lượt khen thưởng: ${kt.length}')
      ..writeln('• Lượt kỷ luật / vi phạm nề nếp: ${kl.length}');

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
        body:
            'Trong $hocKy, lớp $lopName ghi nhận ${kt.length} lượt khen thưởng/tuyên dương và ${kl.length} lượt nhắc nhở kỷ luật nề nếp trên hệ thống vnEdu.',
        tables: [
          ReportTableData(
            title: 'Tổng hợp Khen thưởng – Kỷ luật lớp $lopName',
            headers: const ['Nội dung', 'Số lượt ghi nhận'],
            rows: rows,
            colWeights: const [65, 35],
            numericCols: const {1},
          ),
        ],
        phraseCategoryKey: 'hanh_kiem_ren_luyen',
      ),
      csvRows: [
        const ['Nội dung', 'Số lượt'],
        ...rows,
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
    final boardingCount = banTru.isNotEmpty
        ? banTru.length
        : (classStudents.isNotEmpty ? classStudents.first.classBoarding : 0);
    final hasData = boardingCount > 0 || sucKhoe.isNotEmpty;

    final rows = <List<String>>[
      ['Học sinh đăng ký bán trú / suất ăn', '$boardingCount'],
      ['Hồ sơ theo dõi sức khỏe y tế', '${sucKhoe.length}'],
    ];

    final sb = StringBuffer()
      ..writeln('🍱 BÁN TRÚ (BÁO ĂN) & Y TẾ HỌC ĐƯỜNG — $lopName ($dateStr)')
      ..writeln('• Số HS bán trú: $boardingCount em')
      ..writeln('• Hồ sơ sức khỏe y tế: ${sucKhoe.length} hồ sơ');

    return ReportDispatchBlock(
      id: 'gvcn_boarding_health',
      title: 'Bán trú (Báo ăn) & Y tế học đường',
      subtitle: 'Số suất ăn bán trú trong ngày và theo dõi sức khỏe học sinh',
      category: 'Học sinh & Chuyên cần',
      allowedRoles: const {ReportRoleGroup.gvcn, ReportRoleGroup.bgh},
      hasData: hasData,
      kpiBadge: hasData ? 'Bán trú: $boardingCount • Y tế: ${sucKhoe.length}' : 'Chưa tải GVCN',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvcn_boarding',
        heading: 'CÔNG TÁC BÁN TRÚ VÀ Y TẾ HỌC ĐƯỜNG',
        body:
            'Tính đến ngày $dateStr, lớp $lopName có $boardingCount học sinh tham gia bán trú và ${sucKhoe.length} hồ sơ theo dõi y tế học đường đã được cập nhật trên vnEdu.',
        tables: [
          ReportTableData(
            title: 'Số liệu Bán trú & Y tế lớp $lopName ($dateStr)',
            headers: const ['Hạng mục', 'Số lượng'],
            rows: rows,
            colWeights: const [70, 30],
            numericCols: const {1},
          ),
        ],
        phraseCategoryKey: 'chuyen_can_si_so',
      ),
      csvRows: [
        const ['Hạng mục', 'Số lượng'],
        ...rows,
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

    if (stats.isNotEmpty) {
      for (final g in stats.take(25)) {
        rows.add([
          g.className,
          g.subjectName,
          '${g.gradedCount}/${g.totalStudents}',
          '${g.totCount}',
          '${g.khaCount}',
          '${g.datCount}',
          '${g.chuaDatCount}',
          '${g.passRate.toStringAsFixed(1)}%',
        ]);
        if (g.gradedCount == 0) {
          sb.writeln('• ${g.className} (${g.subjectName}): Chưa có điểm tổng kết');
        } else {
          sb.writeln(
              '• ${g.className} (${g.subjectName}): Đạt ${g.passRate.toStringAsFixed(1)}% (T:${g.totCount}, K:${g.khaCount}, Đ:${g.datCount}, CĐ:${g.chuaDatCount})');
        }
      }
    } else if (lopMon.isNotEmpty) {
      sb.writeln('• Phụ trách giảng dạy ${lopMon.length} lớp/môn:');
      for (final m in lopMon.take(15)) {
        final lop = (m['ten_lop'] ?? m['lop'] ?? '').toString();
        final mon = (m['ten_mon'] ?? m['mon'] ?? '').toString();
        rows.add([lop, mon, '—', '—', '—', '—', '—', '—']);
        sb.writeln('  - $lop: $mon');
      }
    } else {
      sb.writeln('• Chưa đồng bộ dữ liệu sổ điểm bộ môn.');
    }

    return ReportDispatchBlock(
      id: 'gvbm_grade_audit',
      title: 'Tiến độ nhập điểm & Phổ điểm GVBM',
      subtitle: 'Tỷ lệ đạt, phổ điểm Tốt/Khá/Đạt/Chưa đạt theo từng lớp giảng dạy',
      category: 'Chuyên môn & Điểm số',
      allowedRoles: const {
        ReportRoleGroup.gvbm,
        ReportRoleGroup.tcm,
        ReportRoleGroup.bgh,
      },
      hasData: hasData,
      kpiBadge: stats.isNotEmpty
          ? '${stats.length} lớp có phổ điểm'
          : (lopMon.isNotEmpty ? '${lopMon.length} lớp/môn' : 'Chưa đồng bộ'),
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvbm_grade',
        heading: 'KẾT QUẢ GIẢNG DẠY VÀ NHẬP ĐIỂM BỘ MÔN ($hocKy)',
        body:
            'Kết quả thực hiện chương trình và chất lượng học tập bộ môn do đồng chí $teacher phụ trách trong $hocKy:',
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
    final hasData = signedSdb > 0 || unsignedSdb > 0 || kySoGvbm > 0 || kySoGvcn > 0;

    final rows = <List<String>>[
      ['Tiết Sổ đầu bài đã ghi nhận', '$signedSdb'],
      ['Tiết Sổ đầu bài chưa ký', '$unsignedSdb'],
      ['Sổ chờ ký số SmartCA (GVBM)', '$kySoGvbm'],
      ['Sổ sẵn sàng ký (GVCN)', '$kySoGvcn'],
    ];

    final sb = StringBuffer()
      ..writeln('✍️ TÌNH HÌNH SỔ ĐẦU BÀI & KÝ SỐ SMARTCA — $teacher')
      ..writeln('• Tiết SĐB đã ghi nhận: $signedSdb')
      ..writeln('• Tiết SĐB chưa ký: $unsignedSdb')
      ..writeln('• Sổ chờ ký số SmartCA: GVBM ($kySoGvbm) • GVCN ($kySoGvcn)');

    return ReportDispatchBlock(
      id: 'gvbm_sdb_kyso',
      title: 'Sổ đầu bài & Ký số SmartCA',
      subtitle: 'Số tiết SĐB đã ký, còn thiếu chữ ký và tiến độ ký số SmartCA',
      category: 'Hồ sơ & Ký số',
      allowedRoles: const {
        ReportRoleGroup.gvbm,
        ReportRoleGroup.tcm,
        ReportRoleGroup.bgh,
      },
      hasData: hasData,
      kpiBadge: hasData ? 'SĐB: $signedSdb • Chưa ký: $unsignedSdb' : 'Chưa đồng bộ',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvbm_sdb',
        heading: 'THỰC HIỆN QUY CHẾ SỔ ĐẦU BÀI VÀ KÝ SỐ ĐIỆN TỬ',
        body:
            'Tình hình ghi chép sổ đầu bài và thực hiện ký số SmartCA của đồng chí $teacher tính đến thời điểm báo cáo:',
        tables: [
          ReportTableData(
            title: 'Thống kê Sổ đầu bài & Ký số ($teacher)',
            headers: const ['Chỉ tiêu theo dõi', 'Số lượng'],
            rows: rows,
            colWeights: const [70, 30],
            numericCols: const {1},
          ),
        ],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Chỉ tiêu', 'Số lượng'],
        ...rows,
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
    final hasData = lessons > 0 || gaUnsigned > 0 || gaPending > 0;

    final rows = <List<String>>[
      ['Tổng số tiết Lịch báo giảng / TKB đã đồng bộ', '$lessons'],
      ['Giáo án điện tử chưa ký số GV', '$gaUnsigned'],
      ['Giáo án đang chờ Tổ/BGH duyệt', '$gaPending'],
    ];

    final sb = StringBuffer()
      ..writeln('📅 LỊCH BÁO GIẢNG & GIÁO ÁN ĐIỆN TỬ — $teacher')
      ..writeln('• Số tiết LBG/TKB đã đồng bộ: $lessons tiết')
      ..writeln('• Giáo án chưa ký số: $gaUnsigned')
      ..writeln('• Giáo án đang chờ duyệt: $gaPending');

    return ReportDispatchBlock(
      id: 'gvbm_lbg_giaoan',
      title: 'Lịch báo giảng (LBG) & Giáo án điện tử',
      subtitle: 'Tiến độ lên LBG, thời khóa biểu và tình trạng ký/duyệt giáo án',
      category: 'Hồ sơ & Ký số',
      allowedRoles: const {
        ReportRoleGroup.gvbm,
        ReportRoleGroup.tcm,
        ReportRoleGroup.bgh,
      },
      hasData: hasData,
      kpiBadge: hasData ? '$lessons tiết • GA chưa ký: $gaUnsigned' : 'Chưa đồng bộ',
      plainSummary: sb.toString().trim(),
      section: ReportSectionDraft(
        id: 'sec_gvbm_lbg',
        heading: 'THỰC HIỆN LỊCH BÁO GIẢNG VÀ HỒ SƠ GIÁO ÁN ĐIỆN TỬ',
        body:
            'Tình hình cập nhật Lịch báo giảng và ký duyệt Giáo án điện tử của đồng chí $teacher:',
        tables: [
          ReportTableData(
            title: 'Thống kê LBG & Giáo án ($teacher)',
            headers: const ['Nội dung hồ sơ', 'Số lượng'],
            rows: rows,
            colWeights: const [70, 30],
            numericCols: const {1},
          ),
        ],
        phraseCategoryKey: 'ket_qua_giang_day',
      ),
      csvRows: [
        const ['Nội dung hồ sơ', 'Số lượng'],
        ...rows,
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
