import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/report_builder_models.dart';
import '../models/timetable_builder_models.dart';
import 'account_vault_service.dart';
import 'extension_storage_service.dart';
import 'offline_cache_service.dart';
import 'timetable_solver_service.dart';

class GradebookClassStat {
  final String className;
  final String subjectName;
  final String semester;
  final int totalStudents;
  final int gradedCount;
  final int totCount;
  final int khaCount;
  final int datCount;
  final int chuaDatCount;
  final double avgScore;

  const GradebookClassStat({
    required this.className,
    required this.subjectName,
    required this.semester,
    required this.totalStudents,
    required this.gradedCount,
    required this.totCount,
    required this.khaCount,
    required this.datCount,
    required this.chuaDatCount,
    required this.avgScore,
  });

  double get passRate => gradedCount == 0
      ? 0
      : ((totCount + khaCount + datCount) * 100.0) / gradedCount;
}

class SalaryStaffSummaryItem {
  final String name;
  final String position;
  final String department;
  final String rankCode;
  final double coefficient;
  final int seniorityPct;
  final bool isDueSoon;

  const SalaryStaffSummaryItem({
    required this.name,
    required this.position,
    required this.department,
    required this.rankCode,
    required this.coefficient,
    required this.seniorityPct,
    required this.isDueSoon,
  });
}

class AttendanceHistoryStat {
  final String className;
  final String dateLabel;
  final int total;
  final int present;
  final int absent;

  const AttendanceHistoryStat({
    required this.className,
    required this.dateLabel,
    required this.total,
    required this.present,
    required this.absent,
  });
}

/// Bản chụp toàn bộ dữ liệu thực tế hiện có trong ứng dụng để tự động điền báo cáo
class ReportAppSnapshot {
  final String schoolName;
  final String teacherName;
  final String schoolYear;
  final String hocKy;
  final OfflineDashboardData dashboard;
  final SavedTimetableBatch? latestTkb;
  final List<GradebookClassStat> gradeStats;
  final List<SalaryStaffSummaryItem> salaryStaff;
  final double baseSalary;
  final int weeklyQuota;
  final List<AttendanceHistoryStat> attendanceHistory;

  const ReportAppSnapshot({
    required this.schoolName,
    required this.teacherName,
    required this.schoolYear,
    required this.hocKy,
    required this.dashboard,
    required this.latestTkb,
    required this.gradeStats,
    required this.salaryStaff,
    required this.baseSalary,
    required this.weeklyQuota,
    required this.attendanceHistory,
  });

  int get totalStudents => dashboard.students.length;

  int get totalClasses {
    if (dashboard.students.isNotEmpty) {
      return dashboard.students
          .map((s) => s.lop.trim())
          .where((l) => l.isNotEmpty)
          .toSet()
          .length;
    }
    return latestTkb?.classes.length ?? 0;
  }

  int get totalStaff {
    if (salaryStaff.isNotEmpty) return salaryStaff.length;
    if (latestTkb != null) {
      return latestTkb!.teachers.where((t) => !t.isPlaceholder).length;
    }
    return 0;
  }

  List<String> get availableSourceBadges {
    final out = <String>[];
    if (totalStudents > 0) {
      out.add('$totalStudents HS / $totalClasses lớp');
    }
    if (totalStaff > 0) {
      out.add('$totalStaff CBGVNV');
    }
    if (latestTkb != null && latestTkb!.teachers.isNotEmpty) {
      out.add('TKB ${latestTkb!.classes.length} lớp');
    }
    if (gradeStats.isNotEmpty) {
      out.add('${gradeStats.length} bảng điểm');
    }
    if (dashboard.lessons.isNotEmpty) {
      out.add('${dashboard.lessons.length} tiết LBG');
    }
    if (dashboard.kySoGvcnTotalCount > 0 ||
        dashboard.kySoGvbmPendingCount > 0 ||
        dashboard.giaoAnUnsignedGvCount > 0 ||
        dashboard.giaoAnPendingReviewCount > 0) {
      out.add('Ký số & Giáo án');
    }
    if (attendanceHistory.isNotEmpty) {
      out.add('${attendanceHistory.length} lượt điểm danh');
    }
    return out;
  }
}

class ReportDataAggregator {
  static const String _kDefaultHeaderKey = 'dnt_report_header_default_v1';
  static const String _kSavedReportsKey = 'dnt_admin_reports_v1';

  /// Danh mục 16 mẫu báo cáo chuẩn hành chính theo 4 nhóm vai trò
  static const List<ReportTemplateInfo> templates = [
    // === NHÓM 1: BAN GIÁM HIỆU (7 mẫu) ===
    ReportTemplateInfo(
      id: 'bgh_so_ket_hk',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Sơ kết Học kỳ',
      subtitle: 'Toàn diện quy mô, đội ngũ, chuyên môn, chất lượng, ký số',
      legalBasis: 'TT 15/2026/TT-BGDĐT, TT 22/2021/TT-BGDĐT, NĐ 30/2020/NĐ-CP',
      autoDataSources: ['Sĩ số & Học sinh', 'Đội ngũ CBGVNV', 'Bảng điểm', 'Ký số & Giáo án'],
    ),
    ReportTemplateInfo(
      id: 'bgh_tong_ket_nam',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Tổng kết Năm học',
      subtitle: 'Tổng kết kết quả thực hiện nhiệm vụ năm học toàn trường',
      legalBasis: 'TT 15/2026/TT-BGDĐT, Luật Nhà giáo 73/2025/QH15',
      autoDataSources: ['Sĩ số & Học sinh', 'Đội ngũ CBGVNV', 'Bảng điểm', 'TKB & PCCM'],
    ),
    ReportTemplateInfo(
      id: 'bgh_cong_tac_thang',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Công tác Tháng / Tuần',
      subtitle: 'Tổng hợp nề nếp, chuyên cần, ký số SĐB, duyệt giáo án định kỳ',
      legalBasis: 'TT 15/2026/TT-BGDĐT, NĐ 30/2020/NĐ-CP',
      autoDataSources: ['Sĩ số & Điểm danh', 'Ký số SĐB', 'Duyệt Giáo án', 'Lịch báo giảng'],
    ),
    ReportTemplateInfo(
      id: 'bgh_si_so_chuyen_can',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Quy mô, Sĩ số & Chuyên cần toàn trường',
      subtitle: 'Bảng thống kê chi tiết từng lớp: Tổng HS, Nữ, Dân tộc, Bán trú',
      legalBasis: 'TT 15/2026/TT-BGDĐT',
      autoDataSources: ['Danh sách Học sinh toàn trường', 'Lịch sử Điểm danh'],
    ),
    ReportTemplateInfo(
      id: 'bgh_pccm_tkb_thua_thieu',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo PCCM, TKB & Chế độ Dạy thêm giờ',
      subtitle: 'Bảng định mức, số tiết thực dạy, thừa/thiếu giờ theo TT 99/2026',
      legalBasis: 'TT 99/2026/TT-BGDĐT, TT 21/2025/TT-BGDĐT, NĐ 161/2026/NĐ-CP',
      autoDataSources: ['Tạo TKB & PCCM', 'Định mức & Lương cơ sở'],
    ),
    ReportTemplateInfo(
      id: 'bgh_ho_so_chuyen_doi_so',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Chuyển đổi số, Ký số & Hồ sơ điện tử',
      subtitle: 'Thống kê tiến độ ký số SĐB, Học bạ, Giáo án & Lịch báo giảng',
      legalBasis: 'TT 15/2026/TT-BGDĐT (Điều 3 - Chuyển đổi số)',
      autoDataSources: ['Ký số SĐB/Học bạ', 'Quản lý Giáo án', 'Lịch báo giảng', 'Cảnh báo chưa ký'],
    ),
    ReportTemplateInfo(
      id: 'bgh_doi_ngu_luong_che_do',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Đội ngũ CBGVNV, Nâng bậc lương & Phụ cấp',
      subtitle: 'Cơ cấu chức vụ, hệ số lương, thâm niên & danh sách đến hạn',
      legalBasis: 'Luật Nhà giáo 73/2025/QH15, NĐ 161/2026/NĐ-CP',
      autoDataSources: ['Lương & Chế độ (CBGVNV)', 'TKB Giáo viên'],
    ),
    ReportTemplateInfo(
      id: 'bgh_khai_giang_dau_nam',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Khai giảng & Ổn định đầu năm học',
      subtitle: 'Tình hình tuyển sinh, biên chế lớp, sách giáo khoa & nề nếp đầu năm',
      legalBasis: 'TT 15/2026/TT-BGDĐT, NĐ 30/2020/NĐ-CP',
      autoDataSources: ['Sĩ số & Học sinh', 'Đội ngũ CBGVNV'],
    ),
    ReportTemplateInfo(
      id: 'bgh_ban_tru_chinh_sach',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Công tác Bán trú & Chế độ chính sách HS',
      subtitle: 'Thống kê HS dân tộc, bán trú, nuôi dưỡng, ATTP & chế độ hỗ trợ',
      legalBasis: 'TT 15/2026/TT-BGDĐT, Quy định chế độ HS bán trú',
      autoDataSources: ['Danh sách HS Bán trú / Dân tộc'],
    ),
    ReportTemplateInfo(
      id: 'bgh_pho_cap_giao_duc',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Công tác Phổ cập giáo dục & Xóa mù chữ',
      subtitle: 'Kết quả điều tra phổ cập, huy động độ tuổi & duy trì sĩ số',
      legalBasis: 'TT 15/2026/TT-BGDĐT, NĐ 20/2014/NĐ-CP',
      autoDataSources: ['Sĩ số & Học sinh toàn trường'],
    ),
    ReportTemplateInfo(
      id: 'bgh_kiem_tra_noi_bo',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Công tác Kiểm tra nội bộ trường học',
      subtitle: 'Kết quả KTNB chuyên môn, hồ sơ điện tử, giáo án, SĐB & tài chính',
      legalBasis: 'TT 15/2026/TT-BGDĐT, Quy chế KTNB trường học',
      autoDataSources: ['Ký số SĐB', 'Quản lý Giáo án', 'Lịch báo giảng'],
    ),
    ReportTemplateInfo(
      id: 'bgh_to_chuc_kiem_tra_thi',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Tổ chức Kiểm tra định kỳ / Kỳ thi',
      subtitle: 'Công tác ra đề, coi thi, chấm thi & thống kê phổ điểm toàn trường',
      legalBasis: 'TT 22/2021/TT-BGDĐT, Quy chế kiểm tra đánh giá',
      autoDataSources: ['Sổ điểm giáo viên', 'Sĩ số học sinh'],
    ),
    ReportTemplateInfo(
      id: 'bgh_an_toan_pccc_blhd',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo An toàn trường học, PCCC, ATGT & Phòng chống BLHĐ',
      subtitle: 'Công tác tuyên truyền, ký cam kết, phòng chống đuối nước & an ninh',
      legalBasis: 'TT 15/2026/TT-BGDĐT (Điều 3), NĐ 80/2017/NĐ-CP',
      autoDataSources: ['Quy mô lớp & học sinh'],
    ),
    ReportTemplateInfo(
      id: 'bgh_csvc_thiet_bi_tv',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Thực trạng Cơ sở vật chất, Thiết bị & Thư viện',
      subtitle: 'Hiện trạng phòng học, phòng bộ môn, thiết bị tối thiểu & đề xuất đầu tư',
      legalBasis: 'TT 15/2026/TT-BGDĐT, TT 13/2020/TT-BGDĐT',
      autoDataSources: ['Quy mô lớp học'],
    ),
    ReportTemplateInfo(
      id: 'bgh_tai_chinh_xhh',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Công khai Tài chính & Xã hội hóa giáo dục',
      subtitle: 'Tình hình thu chi, thực hiện quy chế công khai & vận động tài trợ',
      legalBasis: 'TT 09/2024/TT-BGDĐT (Quy chế công khai), TT 16/2018/TT-BGDĐT',
      autoDataSources: ['Quy mô lớp & học sinh'],
    ),
    ReportTemplateInfo(
      id: 'bgh_thi_dua_khen_thuong',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Tổng kết Thi đua, Khen thưởng & Đánh giá viên chức',
      subtitle: 'Kết quả phong trào thi đua, sáng kiến kinh nghiệm & đề nghị khen thưởng',
      legalBasis: 'Luật Thi đua, khen thưởng, Luật Nhà giáo 73/2025/QH15',
      autoDataSources: ['Danh sách CBGVNV'],
    ),
    ReportTemplateInfo(
      id: 'bgh_kiem_dinh_chuan_qg',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Kiểm định chất lượng & Xây dựng Trường chuẩn QG',
      subtitle: 'Tiến độ tự đánh giá 5 tiêu chuẩn, minh chứng & lộ trình công nhận',
      legalBasis: 'TT 18/2018/TT-BGDĐT, TT 15/2026/TT-BGDĐT',
      autoDataSources: ['Sĩ số & Đội ngũ CBGVNV'],
    ),
    ReportTemplateInfo(
      id: 'bgh_tet_le_truc_truong',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Báo cáo Tình hình trực Tết / Nghỉ lễ & An ninh trường học',
      subtitle: 'Phân công trực lãnh đạo/bảo vệ, an toàn PCCC & sĩ số sau kỳ nghỉ',
      legalBasis: 'Công văn chỉ đạo trực Tết/Lễ của UBND & Sở GD&ĐT',
      autoDataSources: ['Sĩ số & Đội ngũ'],
    ),

    // === NHÓM 2: TỔ CHUYÊN MÔN (4 mẫu) ===
    ReportTemplateInfo(
      id: 'tcm_so_ket_tong_ket',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Sơ kết / Tổng kết Tổ chuyên môn',
      subtitle: 'Tổng hợp hoạt động chuyên môn, PCCM, hồ sơ & chất lượng tổ',
      legalBasis: 'TT 15/2026/TT-BGDĐT, CV 5512/BGDĐT-GDTrH',
      autoDataSources: ['TKB & PCCM', 'Quản lý Giáo án', 'Bảng điểm'],
    ),
    ReportTemplateInfo(
      id: 'tcm_sinh_hoat_chuyen_mon',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Sinh hoạt chuyên môn định kỳ / NCBH',
      subtitle: 'Kết quả SHCM 2 lần/tháng, dự giờ nghiên cứu bài học, chuyên đề',
      legalBasis: 'TT 15/2026/TT-BGDĐT, CV 5512/BGDĐT-GDTrH',
      autoDataSources: ['Lịch báo giảng', 'Quản lý Giáo án'],
    ),
    ReportTemplateInfo(
      id: 'tcm_kiem_tra_ho_so',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Kiểm tra Hồ sơ, Giáo án & LBG của Tổ',
      subtitle: 'Tình hình nộp/duyệt giáo án, cảnh báo PPCT & tiết SĐB chưa ký',
      legalBasis: 'TT 15/2026/TT-BGDĐT',
      autoDataSources: ['Quản lý Giáo án', 'Lịch báo giảng & PPCT', 'Tiết SĐB chưa ký'],
    ),
    ReportTemplateInfo(
      id: 'tcm_chat_luong_bo_mon',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Chất lượng bộ môn & Kiểm tra đánh giá',
      subtitle: 'Bảng thống kê Tốt/Khá/Đạt/Chưa đạt & ĐTB các lớp trong tổ',
      legalBasis: 'TT 22/2021/TT-BGDĐT',
      autoDataSources: ['Sổ điểm giáo viên'],
    ),
    ReportTemplateInfo(
      id: 'tcm_boi_duong_hsg_phu_dao',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Bồi dưỡng HSG & Phụ đạo học sinh chưa đạt',
      subtitle: 'Phân loại đối tượng HS, tiến độ bồi dưỡng mũi nhọn & kèm HS yếu',
      legalBasis: 'TT 22/2021/TT-BGDĐT, Kế hoạch chuyên môn trường',
      autoDataSources: ['Sổ điểm giáo viên'],
    ),
    ReportTemplateInfo(
      id: 'tcm_du_gio_thao_giang',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Kết quả Dự giờ, Thao giảng & Hội giảng cấp Tổ',
      subtitle: 'Tổng hợp số tiết dự giờ, xếp loại tiết dạy & rút kinh nghiệm chuyên môn',
      legalBasis: 'TT 15/2026/TT-BGDĐT, CV 5512/BGDĐT-GDTrH',
      autoDataSources: ['Đội ngũ GV trong TKB'],
    ),
    ReportTemplateInfo(
      id: 'tcm_day_thay_thuc_hien_ct',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Thực hiện chương trình, Dạy thay & Dạy bù của Tổ',
      subtitle: 'Theo dõi tiến độ tuần học, phân công dạy thay & thừa thiếu giờ tổ',
      legalBasis: 'TT 99/2026/TT-BGDĐT, TT 21/2025/TT-BGDĐT',
      autoDataSources: ['TKB & PCCM', 'Lịch báo giảng'],
    ),
    ReportTemplateInfo(
      id: 'tcm_stem_doi_moi_ppdh',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Báo cáo Giáo dục STEM/STEAM, Năng lực số & Đổi mới PPDH',
      subtitle: 'Kết quả tổ chức bài học STEM, ứng dụng AI & học liệu số trong tổ',
      legalBasis: 'TT 15/2026/TT-BGDĐT (Điều 3), CV 3089/BGDĐT-GDTrH',
      autoDataSources: ['Danh sách môn & lớp'],
    ),

    // === NHÓM 3: GIÁO VIÊN CHỦ NHIỆM (3 mẫu) ===
    ReportTemplateInfo(
      id: 'gvcn_so_ket_lop',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Báo cáo Sơ kết / Tổng kết công tác Chủ nhiệm lớp',
      subtitle: 'Sĩ số, chuyên cần, nề nếp, kết quả học tập & rèn luyện lớp',
      legalBasis: 'TT 15/2026/TT-BGDĐT, TT 22/2021/TT-BGDĐT',
      autoDataSources: ['Danh sách HS lớp', 'Sơ kết GVCN', 'Sổ điểm'],
    ),
    ReportTemplateInfo(
      id: 'gvcn_si_so_chuyen_can',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Báo cáo Sĩ số, Điểm danh & Chuyên cần lớp',
      subtitle: 'Tổng hợp biến động sĩ số, lịch sử điểm danh & giải pháp duy trì',
      legalBasis: 'TT 15/2026/TT-BGDĐT',
      autoDataSources: ['Sĩ số lớp', 'Lịch sử Điểm danh'],
    ),
    ReportTemplateInfo(
      id: 'gvcn_tinh_hinh_tuan_thang',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Báo cáo Tình hình lớp chủ nhiệm (Tuần / Tháng)',
      subtitle: 'Sơ kết tuần/tháng gửi BGH & thông báo Ban đại diện CMHS',
      legalBasis: 'TT 15/2026/TT-BGDĐT',
      autoDataSources: ['Sơ kết GVCN', 'Sĩ số lớp'],
    ),
    ReportTemplateInfo(
      id: 'gvcn_hop_phu_huynh',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Báo cáo Tình hình lớp phục vụ Họp Cha mẹ học sinh',
      subtitle: 'Thông báo sĩ số, rèn luyện, học tập & phương hướng phối hợp CMHS',
      legalBasis: 'TT 15/2026/TT-BGDĐT, TT 55/2011/TT-BGDĐT',
      autoDataSources: ['Sĩ số lớp', 'Bảng điểm lớp'],
    ),
    ReportTemplateInfo(
      id: 'gvcn_hs_nguy_co_bo_hoc',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Báo cáo Rà soát & Vận động HS có nguy cơ bỏ học',
      subtitle: 'Danh sách HS vắng nhiều ngày, nguyên nhân & biện pháp vận động ra lớp',
      legalBasis: 'TT 15/2026/TT-BGDĐT (Giáo dục bắt buộc TH & THCS)',
      autoDataSources: ['Sĩ số lớp', 'Lịch sử Điểm danh'],
    ),
    ReportTemplateInfo(
      id: 'gvcn_ban_giao_he_an_toan',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Báo cáo Giáo dục đạo đức, An toàn & Bàn giao HS sinh hoạt hè',
      subtitle: 'Tổng kết rèn luyện, phòng chống đuối nước & bàn giao về địa phương',
      legalBasis: 'TT 15/2026/TT-BGDĐT',
      autoDataSources: ['Sĩ số lớp'],
    ),

    // === NHÓM 4: GIÁO VIÊN BỘ MÔN (2 mẫu) ===
    ReportTemplateInfo(
      id: 'gvbm_chat_luong_mon',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Báo cáo Chất lượng giảng dạy bộ môn',
      subtitle: 'Bảng thống kê điểm chi tiết từng lớp phụ trách & giải pháp',
      legalBasis: 'TT 22/2021/TT-BGDĐT',
      autoDataSources: ['Sổ điểm giáo viên'],
    ),
    ReportTemplateInfo(
      id: 'gvbm_tien_do_chuong_trinh',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Báo cáo Thực hiện chương trình, LBG & SĐB cá nhân',
      subtitle: 'Thống kê số tiết đã dạy theo lớp/môn, trạng thái ký SĐB & PPCT',
      legalBasis: 'TT 15/2026/TT-BGDĐT, TT 99/2026/TT-BGDĐT',
      autoDataSources: ['Lịch báo giảng', 'Cảnh báo SĐB chưa ký'],
    ),
    ReportTemplateInfo(
      id: 'gvbm_on_tap_phu_dao',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Báo cáo Phụ đạo HS chưa đạt & Bồi dưỡng HS năng khiếu',
      subtitle: 'Thống kê nhóm HS cần kèm cặp, tiến bộ sau phụ đạo & giải pháp',
      legalBasis: 'TT 22/2021/TT-BGDĐT',
      autoDataSources: ['Sổ điểm giáo viên'],
    ),
    ReportTemplateInfo(
      id: 'gvbm_tu_danh_gia_vien_chuc',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Báo cáo Tự đánh giá, Xếp loại viên chức & Chuẩn nghề nghiệp',
      subtitle: 'Tự kiểm điểm thực hiện nhiệm vụ năm học, số tiết & kết quả giảng dạy',
      legalBasis: 'Luật Nhà giáo 73/2025/QH15, NĐ 90/2020/NĐ-CP',
      autoDataSources: ['Lịch báo giảng', 'Sổ điểm giáo viên'],
    ),
  ];

  static Future<ReportHeaderConfig> loadDefaultHeader() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kDefaultHeaderKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final map = jsonDecode(raw);
        if (map is Map) {
          return ReportHeaderConfig.fromJson(Map<String, dynamic>.from(map));
        }
      }
    } catch (_) {}
    return ReportHeaderConfig();
  }

  static Future<void> saveDefaultHeader(ReportHeaderConfig header) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDefaultHeaderKey, jsonEncode(header.toJson()));
  }

  static Future<List<SavedReportDraft>> loadSavedDrafts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kSavedReportsKey) ?? '';
      final list = SavedReportDraft.decodeList(raw);
      list.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      return list;
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveDraft(SavedReportDraft draft) async {
    final drafts = await loadSavedDrafts();
    draft.updatedAtMs = DateTime.now().millisecondsSinceEpoch;
    drafts.removeWhere((d) => d.id == draft.id);
    drafts.insert(0, draft);
    if (drafts.length > 50) {
      drafts.removeRange(50, drafts.length);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSavedReportsKey, SavedReportDraft.encodeList(drafts));
  }

  static Future<void> deleteDraft(String id) async {
    final drafts = await loadSavedDrafts();
    drafts.removeWhere((d) => d.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSavedReportsKey, SavedReportDraft.encodeList(drafts));
  }

  /// Thu thập đồng thời mọi dữ liệu thực tế hiện có trên thiết bị
  static Future<ReportAppSnapshot> collectAppSnapshot() async {
    final prefs = await SharedPreferences.getInstance();
    final dashboard = await OfflineCacheService(ExtensionStorageService()).loadDashboardData();
    final batches = await TimetableSolverService.loadBatches();
    final tkbDraft = await TimetableSolverService.loadDraft();
    SavedTimetableBatch? latestTkb;
    if (batches.isNotEmpty) {
      latestTkb = batches.firstWhere(
        (b) => b.isApplied,
        orElse: () => batches.first,
      );
    } else {
      latestTkb = tkbDraft;
    }

    // 1. Đọc cache Lương & Chế độ
    String schoolName = '';
    final salaryStaff = <SalaryStaffSummaryItem>[];
    final baseSalary =
        prefs.getDouble('salary_allowance_base_salary_v1') ?? 2530000;
    final weeklyQuota = prefs.getInt('salary_allowance_weekly_quota_v1') ?? 20;
    try {
      final rawSalary = prefs.getString('salary_allowance_staff_cache_v1');
      if (rawSalary != null && rawSalary.trim().isNotEmpty) {
        final dec = jsonDecode(rawSalary);
        if (dec is Map) {
          schoolName = (dec['schoolName'] ?? '').toString().trim();
          final staffList = dec['staff'];
          if (staffList is List) {
            for (final e in staffList) {
              if (e is Map) {
                salaryStaff.add(SalaryStaffSummaryItem(
                  name: (e['name'] ?? e['hoTen'] ?? '').toString().trim(),
                  position:
                      (e['position'] ?? e['chucVu'] ?? 'Giáo viên').toString().trim(),
                  department: (e['department'] ?? e['toChuyenMon'] ?? '').toString().trim(),
                  rankCode: (e['rankCode'] ?? e['maNgach'] ?? '').toString().trim(),
                  coefficient: (e['coefficient'] as num?)?.toDouble() ??
                      (e['heSoLuong'] as num?)?.toDouble() ??
                      0,
                  seniorityPct: (e['seniorityPct'] as num?)?.toInt() ??
                      (e['thamNien'] as num?)?.toInt() ??
                      0,
                  isDueSoon: e['isDueSoon'] == true,
                ));
              }
            }
          }
        }
      }
    } catch (_) {}

    // 2. Quét toàn bộ Sổ điểm giáo viên đã lưu
    final gradeStats = <GradebookClassStat>[];
    for (final k in prefs.getKeys()) {
      if (!k.startsWith('teacher_gradebook_sheet_v1_')) continue;
      try {
        final raw = prefs.getString(k);
        if (raw == null || raw.trim().isEmpty) continue;
        final dec = jsonDecode(raw);
        if (dec is! Map) continue;
        final cls = (dec['className'] ?? '').toString().trim();
        final subj = (dec['subjectName'] ?? '').toString().trim();
        final sem = (dec['semester'] ?? 'HK1').toString().trim();
        final rows = (dec['rows'] is List) ? (dec['rows'] as List) : const [];
        if (cls.isEmpty || subj.isEmpty || rows.isEmpty) continue;

        int graded = 0;
        int tot = 0;
        int kha = 0;
        int dat = 0;
        int chuaDat = 0;
        double sumAvg = 0;
        for (final r in rows) {
          if (r is! Map) continue;
          final scores = <double>[];
          double weightedSum = 0;
          int weightTotal = 0;
          if (r['tx'] is List) {
            for (final t in (r['tx'] as List)) {
              final v = double.tryParse(t.toString().replaceAll(',', '.').trim());
              if (v != null && v >= 0 && v <= 10) {
                scores.add(v);
                weightedSum += v;
                weightTotal += 1;
              }
            }
          }
          final gk = double.tryParse(
              (r['gk'] ?? '').toString().replaceAll(',', '.').trim());
          if (gk != null && gk >= 0 && gk <= 10) {
            weightedSum += gk * 2;
            weightTotal += 2;
          }
          final ck = double.tryParse(
              (r['ck'] ?? '').toString().replaceAll(',', '.').trim());
          if (ck != null && ck >= 0 && ck <= 10) {
            weightedSum += ck * 3;
            weightTotal += 3;
          }
          if (weightTotal > 0) {
            final dtb = weightedSum / weightTotal;
            graded++;
            sumAvg += dtb;
            if (dtb >= 8.0) {
              tot++;
            } else if (dtb >= 6.5) {
              kha++;
            } else if (dtb >= 5.0) {
              dat++;
            } else {
              chuaDat++;
            }
          }
        }
        gradeStats.add(GradebookClassStat(
          className: cls,
          subjectName: subj,
          semester: sem,
          totalStudents: rows.length,
          gradedCount: graded,
          totCount: tot,
          khaCount: kha,
          datCount: dat,
          chuaDatCount: chuaDat,
          avgScore: graded == 0 ? 0 : sumAvg / graded,
        ));
      } catch (_) {}
    }
    gradeStats.sort((a, b) {
      final c = a.subjectName.compareTo(b.subjectName);
      return c != 0 ? c : a.className.compareTo(b.className);
    });

    // 3. Đọc lịch sử Sĩ số / Điểm danh
    final attendanceHistory = <AttendanceHistoryStat>[];
    try {
      final rawHist = prefs.getString('dnt_student_count_history_v1');
      if (rawHist != null && rawHist.trim().isNotEmpty) {
        final dec = jsonDecode(rawHist);
        if (dec is List) {
          for (final item in dec.take(20)) {
            if (item is Map) {
              final total = (item['expected'] as num?)?.toInt() ??
                  (item['total'] as num?)?.toInt() ??
                  0;
              final present = (item['present'] as num?)?.toInt() ??
                  (item['detected'] as num?)?.toInt() ??
                  0;
              final absent = (total - present).clamp(0, 999);
              attendanceHistory.add(AttendanceHistoryStat(
                className: (item['className'] ?? 'Lớp').toString(),
                dateLabel: (item['timeLabel'] ?? item['date'] ?? '').toString(),
                total: total,
                present: present,
                absent: absent,
              ));
            }
          }
        }
      }
    } catch (_) {}

    // 4. Tên GV fallback từ AccountVaultService
    String teacherName = dashboard.teacherName.trim();
    if (teacherName.isEmpty) {
      try {
        final accs = await AccountVaultService().loadAccounts();
        if (accs.isNotEmpty) {
          teacherName = accs.first.label.trim();
        }
      } catch (_) {}
    }

    final now = DateTime.now();
    final defaultYear = now.month >= 8
        ? '${now.year} - ${now.year + 1}'
        : '${now.year - 1} - ${now.year}';
    final schoolYear = dashboard.schoolYear.trim().isNotEmpty
        ? dashboard.schoolYear.trim()
        : defaultYear;
    final hocKy = dashboard.hocKy == '2' ? 'Học kỳ II' : 'Học kỳ I';

    return ReportAppSnapshot(
      schoolName: schoolName,
      teacherName: teacherName,
      schoolYear: schoolYear,
      hocKy: hocKy,
      dashboard: dashboard,
      latestTkb: latestTkb,
      gradeStats: gradeStats,
      salaryStaff: salaryStaff,
      baseSalary: baseSalary,
      weeklyQuota: weeklyQuota,
      attendanceHistory: attendanceHistory,
    );
  }

  /// Tạo bảng Quy mô - Sĩ số toàn trường theo từng lớp từ dữ liệu thực tế
  static ReportTableData? _buildSchoolEnrollmentTable(ReportAppSnapshot snap) {
    if (snap.dashboard.students.isEmpty) return null;
    final byClass = <String, List<StudentEntry>>{};
    for (final s in snap.dashboard.students) {
      final key = s.lop.trim().isEmpty ? 'Chưa rõ lớp' : s.lop.trim();
      byClass.putIfAbsent(key, () => []).add(s);
    }
    final sortedClasses = byClass.keys.toList()..sort();
    final rows = <List<String>>[];
    int stt = 1;
    int sumAll = 0;
    int sumFemale = 0;
    int sumEthnic = 0;
    int sumBoarding = 0;

    for (final cls in sortedClasses) {
      final list = byClass[cls]!;
      final total = list.length;
      final female = list.where((s) {
        final g = s.gioiTinh.trim().toLowerCase();
        return g == 'nữ' || g == 'nu' || g == 'f' || g == '0';
      }).length;
      final ethnic = list.where((s) {
        final dt = s.danToc.trim().toLowerCase();
        return dt.isNotEmpty && dt != 'kinh';
      }).length;
      final boarding = list.where((s) => s.isBoarding).length;
      sumAll += total;
      sumFemale += female;
      sumEthnic += ethnic;
      sumBoarding += boarding;
      rows.add([
        '$stt',
        cls,
        '$total',
        '$female',
        '$ethnic',
        '$boarding',
        '',
      ]);
      stt++;
    }
    rows.add([
      '',
      'TỔNG CỘNG (${sortedClasses.length} lớp)',
      '$sumAll',
      '$sumFemale',
      '$sumEthnic',
      '$sumBoarding',
      '',
    ]);

    return ReportTableData(
      title: 'Bảng tổng hợp quy mô lớp học và sĩ số học sinh toàn trường',
      headers: const ['STT', 'Lớp', 'Tổng HS', 'Nữ', 'Dân tộc', 'Bán trú', 'Ghi chú'],
      rows: rows,
      colWeights: const [8, 20, 12, 11, 12, 12, 25],
      numericCols: const {0, 2, 3, 4, 5},
      footnote: 'Số liệu tự động tổng hợp từ dữ liệu học sinh đã đồng bộ trên hệ thống vnEdu.',
    );
  }

  /// Tạo bảng Phân công chuyên môn & Số tiết thực dạy từ TKB Builder
  static ReportTableData? _buildTeacherWorkloadTable(ReportAppSnapshot snap) {
    final tkb = snap.latestTkb;
    if (tkb == null || tkb.teachers.isEmpty) return null;
    final realTeachers = tkb.teachers.where((t) => !t.isPlaceholder).toList();
    if (realTeachers.isEmpty) return null;

    final periodsByTeacher = <String, int>{};
    if (tkb.entries.isNotEmpty) {
      for (final e in tkb.entries) {
        if (e.teacherId.isEmpty) continue;
        periodsByTeacher[e.teacherId] = (periodsByTeacher[e.teacherId] ?? 0) + 1;
      }
    } else {
      for (final a in tkb.assignments) {
        final clsCount = a.classIds.isNotEmpty
            ? a.classIds.length
            : tkb.classes.where((c) => a.grade.isEmpty || c.grade == a.grade).length;
        periodsByTeacher[a.teacherId] =
            (periodsByTeacher[a.teacherId] ?? 0) + a.periodsPerWeek * clsCount;
      }
    }

    final rows = <List<String>>[];
    int stt = 1;
    int totalAssigned = 0;
    for (final t in realTeachers) {
      final assigned = periodsByTeacher[t.id] ?? 0;
      totalAssigned += assigned;
      final quota = t.standardPeriodsPerWeek > 0
          ? t.standardPeriodsPerWeek
          : (t.schoolRole == 'principal'
              ? 2
              : t.schoolRole == 'vice_principal'
                  ? 4
                  : snap.weeklyQuota);
      final diff = assigned - quota;
      final diffStr = diff > 0 ? '+$diff' : '$diff';
      rows.add([
        '$stt',
        t.name,
        t.mainSubject.isNotEmpty ? t.mainSubject : (t.department.isNotEmpty ? t.department : '......'),
        '$quota',
        '$assigned',
        diffStr,
      ]);
      stt++;
    }
    rows.add([
      '',
      'TỔNG CỘNG (${realTeachers.length} GV)',
      '',
      '',
      '$totalAssigned',
      '',
    ]);

    return ReportTableData(
      title: 'Bảng tổng hợp phân công chuyên môn và định mức tiết dạy (${tkb.name})',
      headers: const ['STT', 'Họ và tên GV', 'Môn / Tổ', 'Định mức', 'Thực dạy', 'Thừa/Thiếu'],
      rows: rows,
      colWeights: const [8, 30, 22, 13, 13, 14],
      numericCols: const {0, 3, 4, 5},
      footnote:
          'Định mức tham chiếu theo Thông tư 99/2026/TT-BGDĐT; trần thanh toán dạy thêm giờ tối đa 200 tiết/năm học theo Thông tư 21/2025/TT-BGDĐT.',
    );
  }

  /// Tạo bảng Thống kê Chất lượng bộ môn từ Sổ điểm giáo viên
  static ReportTableData? _buildGradebookSummaryTable(ReportAppSnapshot snap) {
    if (snap.gradeStats.isEmpty) return null;
    final rows = <List<String>>[];
    int stt = 1;
    int sumHs = 0;
    int sumTot = 0;
    int sumKha = 0;
    int sumDat = 0;
    int sumCd = 0;
    for (final g in snap.gradeStats) {
      sumHs += g.totalStudents;
      sumTot += g.totCount;
      sumKha += g.khaCount;
      sumDat += g.datCount;
      sumCd += g.chuaDatCount;
      rows.add([
        '$stt',
        '${g.className} - ${g.subjectName}',
        '${g.totalStudents}',
        '${g.totCount}',
        '${g.khaCount}',
        '${g.datCount}',
        '${g.chuaDatCount}',
        g.gradedCount > 0 ? g.avgScore.toStringAsFixed(1) : '...',
      ]);
      stt++;
    }
    rows.add([
      '',
      'TỔNG CỘNG',
      '$sumHs',
      '$sumTot',
      '$sumKha',
      '$sumDat',
      '$sumCd',
      '',
    ]);

    return ReportTableData(
      title: 'Bảng thống kê kết quả học tập các lớp đã tổng hợp trên Sổ điểm',
      headers: const ['STT', 'Lớp - Môn', 'Sĩ số', 'Tốt', 'Khá', 'Đạt', 'CĐ', 'ĐTB'],
      rows: rows,
      colWeights: const [7, 29, 10, 10, 10, 10, 10, 14],
      numericCols: const {0, 2, 3, 4, 5, 6, 7},
      footnote: 'Xếp loại tham chiếu theo Thông tư 22/2021/TT-BGDĐT (Tốt ≥ 8,0; Khá ≥ 6,5; Đạt ≥ 5,0; CĐ < 5,0).',
    );
  }

  /// Tạo bảng Đội ngũ CBGVNV & Hệ số lương
  static ReportTableData? _buildStaffSalaryTable(ReportAppSnapshot snap) {
    if (snap.salaryStaff.isEmpty) return null;
    final rows = <List<String>>[];
    int stt = 1;
    for (final s in snap.salaryStaff) {
      rows.add([
        '$stt',
        s.name.isEmpty ? '......' : s.name,
        s.position.isEmpty ? 'Giáo viên' : s.position,
        s.rankCode.isEmpty ? '......' : s.rankCode,
        s.coefficient > 0 ? s.coefficient.toStringAsFixed(2) : '......',
        s.seniorityPct > 0 ? '${s.seniorityPct}%' : '......',
        s.isDueSoon ? 'Đến hạn nâng bậc' : '',
      ]);
      stt++;
    }
    return ReportTableData(
      title: 'Bảng tổng hợp đội ngũ cán bộ, giáo viên, nhân viên',
      headers: const ['STT', 'Họ và tên', 'Chức vụ', 'Mã ngạch', 'HSL', 'Thâm niên', 'Ghi chú'],
      rows: rows,
      colWeights: const [7, 26, 17, 13, 10, 11, 16],
      numericCols: const {0, 4, 5},
      footnote:
          'Mức lương cơ sở áp dụng: ${_formatMoney(snap.baseSalary)} đồng/tháng theo Nghị định 161/2026/NĐ-CP.',
    );
  }

  /// Tạo bảng Tiến độ Lịch báo giảng cá nhân (GVBM)
  static ReportTableData? _buildPersonalLbgTable(ReportAppSnapshot snap) {
    if (snap.dashboard.lessons.isEmpty) return null;
    final counts = <String, int>{};
    for (final l in snap.dashboard.lessons) {
      final key = '${l.lop.trim()} | ${l.mon.trim()}';
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final keys = counts.keys.toList()..sort();
    final rows = <List<String>>[];
    int stt = 1;
    int total = 0;
    for (final k in keys) {
      final parts = k.split(' | ');
      final c = counts[k] ?? 0;
      total += c;
      rows.add(['$stt', parts.first, parts.length > 1 ? parts[1] : '', '$c', 'Đúng tiến độ']);
      stt++;
    }
    rows.add(['', 'TỔNG SỐ TIẾT ĐÃ LÊN LỊCH', '', '$total', '']);
    return ReportTableData(
      title: 'Bảng thống kê số tiết thực hiện theo Lịch báo giảng',
      headers: const ['STT', 'Lớp', 'Môn học', 'Số tiết', 'Đánh giá'],
      rows: rows,
      colWeights: const [9, 18, 31, 14, 28],
      numericCols: const {0, 3},
    );
  }

  static String _formatMoney(double v) {
    final s = v.round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final fromEnd = s.length - i;
      buf.write(s[i]);
      if (fromEnd > 1 && fromEnd % 3 == 1) buf.write('.');
    }
    return buf.toString();
  }

  /// Sinh hoàn chỉnh một bản nháp Báo cáo chuẩn Nghị định 30/2020/NĐ-CP cho mẫu bất kỳ
  static SavedReportDraft generateDraft({
    required ReportTemplateInfo template,
    required ReportAppSnapshot snap,
    required ReportHeaderConfig baseHeader,
  }) {
    final now = DateTime.now();
    final schoolNameUpper = snap.schoolName.isNotEmpty
        ? snap.schoolName.toUpperCase()
        : baseHeader.issuingOrg;
    final teacherName = snap.teacherName.isNotEmpty
        ? snap.teacherName
        : baseHeader.signerName;

    // Thiết lập tiêu đề & thể thức theo từng vai trò
    String governing = baseHeader.governingOrg;
    String issuing = schoolNameUpper;
    String abbr = baseHeader.orgAbbr;
    String signerRole = baseHeader.signerAuthority;
    List<String> kinhGui = List<String>.from(baseHeader.kinhGui);
    List<String> noiNhan = List<String>.from(baseHeader.noiNhan);

    switch (template.roleGroup) {
      case ReportRoleGroup.bgh:
        if (baseHeader.schoolLevel == 'THPT') {
          governing = governing.contains('XÃ')
              ? 'SỞ GIÁO DỤC VÀ ĐÀO TẠO ...'
              : governing;
        }
        signerRole = 'HIỆU TRƯỞNG';
        kinhGui = baseHeader.schoolLevel == 'THPT'
            ? ['Sở Giáo dục và Đào tạo ...']
            : ['Ủy ban nhân dân xã ... (qua Phòng Văn hóa - Xã hội)'];
        noiNhan = ['Như trên', 'Lưu: VT, CM'];
        break;
      case ReportRoleGroup.tcm:
        governing = schoolNameUpper;
        issuing = 'TỔ CHUYÊN MÔN ...';
        abbr = 'TCM';
        signerRole = 'TỔ TRƯỞNG CHUYÊN MÔN';
        kinhGui = ['Ban Giám hiệu $schoolNameUpper'];
        noiNhan = ['Ban Giám hiệu (để báo cáo)', 'Lưu: Hồ sơ TCM'];
        break;
      case ReportRoleGroup.gvcn:
        governing = schoolNameUpper;
        final lop = snap.dashboard.soKetLopName.trim().isNotEmpty
            ? 'LỚP ${snap.dashboard.soKetLopName.trim().toUpperCase()}'
            : 'LỚP ...';
        issuing = lop;
        abbr = 'GVCN';
        signerRole = 'GIÁO VIÊN CHỦ NHIỆM';
        kinhGui = ['Ban Giám hiệu $schoolNameUpper'];
        noiNhan = ['Ban Giám hiệu', 'Lưu: Hồ sơ chủ nhiệm'];
        break;
      case ReportRoleGroup.gvbm:
        governing = schoolNameUpper;
        issuing = 'TỔ CHUYÊN MÔN ...';
        abbr = 'GVBM';
        signerRole = 'GIÁO VIÊN BỘ MÔN';
        kinhGui = ['Ban Giám hiệu $schoolNameUpper', 'Tổ chuyên môn ...'];
        noiNhan = ['Như trên', 'Lưu: Cá nhân'];
        break;
    }

    final extract = _buildExtractTitle(template, snap);
    final header = baseHeader.copyWith(
      governingOrg: governing,
      issuingOrg: issuing,
      orgAbbr: abbr,
      reportDate: now,
      schoolYear: snap.schoolYear,
      periodLabel: snap.hocKy,
      titleType: 'BÁO CÁO',
      extractTitle: extract,
      kinhGui: kinhGui,
      signerAuthority: signerRole,
      signerName: teacherName,
      noiNhan: noiNhan,
    );

    final opening = _buildOpening(template, snap);
    final sections = _buildSections(template, snap);
    final closing = template.roleGroup == ReportRoleGroup.bgh
        ? 'Trên đây là nội dung báo cáo của nhà trường. Kính trình cấp có thẩm quyền xem xét, tổng hợp và tiếp tục quan tâm chỉ đạo để nhà trường hoàn thành thắng lợi nhiệm vụ năm học ${snap.schoolYear}./.'
        : 'Trên đây là nội dung báo cáo kết quả thực hiện nhiệm vụ. Kính trình Ban Giám hiệu xem xét, cho ý kiến chỉ đạo./.';

    return SavedReportDraft(
      id: 'rep_${template.id}_${now.millisecondsSinceEpoch}',
      templateId: template.id,
      roleGroup: template.roleGroup,
      name: '${template.name} (${snap.schoolYear})',
      header: header,
      openingParagraph: opening,
      sections: sections,
      closingParagraph: closing,
    );
  }

  static String _buildExtractTitle(
      ReportTemplateInfo template, ReportAppSnapshot snap) {
    final sy = snap.schoolYear;
    final hk = snap.hocKy;
    final now = DateTime.now();
    switch (template.id) {
      case 'bgh_so_ket_hk':
        return 'Sơ kết $hk năm học $sy';
      case 'bgh_tong_ket_nam':
        return 'Tổng kết thực hiện nhiệm vụ năm học $sy';
      case 'bgh_cong_tac_thang':
        return 'Kết quả thực hiện công tác tháng ${now.month}/${now.year} và phương hướng nhiệm vụ tháng tiếp theo';
      case 'bgh_si_so_chuyen_can':
        return 'Tình hình quy mô trường lớp, sĩ số và công tác duy trì chuyên cần học sinh năm học $sy';
      case 'bgh_pccm_tkb_thua_thieu':
        return 'Tình hình phân công chuyên môn, thực hiện định mức tiết dạy và chế độ dạy thêm giờ năm học $sy';
      case 'bgh_ho_so_chuyen_doi_so':
        return 'Kết quả triển khai chuyển đổi số, ký số và quản lý hồ sơ giáo dục điện tử năm học $sy';
      case 'bgh_doi_ngu_luong_che_do':
        return 'Tình hình đội ngũ cán bộ, giáo viên, nhân viên và thực hiện chế độ nâng bậc lương, phụ cấp năm học $sy';
      case 'tcm_so_ket_tong_ket':
        return 'Sơ kết công tác Tổ chuyên môn $hk năm học $sy';
      case 'tcm_sinh_hoat_chuyen_mon':
        return 'Kết quả sinh hoạt tổ chuyên môn định kỳ tháng ${now.month}/${now.year}';
      case 'tcm_kiem_tra_ho_so':
        return 'Kết quả kiểm tra hồ sơ chuyên môn, kế hoạch bài dạy và lịch báo giảng tháng ${now.month}/${now.year}';
      case 'tcm_chat_luong_bo_mon':
        return 'Đánh giá chất lượng bộ môn $hk năm học $sy';
      case 'gvcn_so_ket_lop':
        final lop = snap.dashboard.soKetLopName.trim().isNotEmpty
            ? 'lớp ${snap.dashboard.soKetLopName.trim()}'
            : 'lớp ......';
        return 'Sơ kết công tác chủ nhiệm $lop - $hk năm học $sy';
      case 'gvcn_si_so_chuyen_can':
        return 'Tình hình sĩ số, điểm danh và duy trì chuyên cần học sinh tháng ${now.month}/${now.year}';
      case 'gvcn_tinh_hinh_tuan_thang':
        return 'Tình hình nề nếp, học tập và rèn luyện của lớp chủ nhiệm tháng ${now.month}/${now.year}';
      case 'gvbm_chat_luong_mon':
        return 'Kết quả giảng dạy và chất lượng bộ môn $hk năm học $sy';
      case 'gvbm_tien_do_chuong_trinh':
        return 'Tình hình thực hiện chương trình, lịch báo giảng và sổ đầu bài cá nhân năm học $sy';
      case 'bgh_khai_giang_dau_nam':
        return 'Tình hình tổ chức Lễ Khai giảng và ổn định nền nếp đầu năm học $sy';
      case 'bgh_ban_tru_chinh_sach':
        return 'Kết quả công tác quản lý học sinh bán trú và thực hiện chế độ chính sách năm học $sy';
      case 'bgh_pho_cap_giao_duc':
        return 'Kết quả thực hiện công tác phổ cập giáo dục và xóa mù chữ năm ${now.year}';
      case 'bgh_kiem_tra_noi_bo':
        return 'Kết quả công tác kiểm tra nội bộ trường học $hk năm học $sy';
      case 'bgh_to_chuc_kiem_tra_thi':
        return 'Kết quả tổ chức kiểm tra định kỳ $hk năm học $sy';
      case 'bgh_an_toan_pccc_blhd':
        return 'Kết quả công tác xây dựng trường học an toàn, phòng chống bạo lực học đường, ATGT và PCCC năm học $sy';
      case 'bgh_csvc_thiet_bi_tv':
        return 'Thực trạng cơ sở vật chất, trang thiết bị dạy học và hoạt động thư viện năm học $sy';
      case 'bgh_tai_chinh_xhh':
        return 'Công khai tình hình tài chính và công tác xã hội hóa giáo dục năm học $sy';
      case 'bgh_thi_dua_khen_thuong':
        return 'Tổng kết công tác thi đua, khen thưởng và đánh giá, xếp loại viên chức năm học $sy';
      case 'bgh_kiem_dinh_chuan_qg':
        return 'Tiến độ thực hiện công tác kiểm định chất lượng giáo dục và xây dựng trường đạt chuẩn quốc gia năm học $sy';
      case 'bgh_tet_le_truc_truong':
        return 'Tình hình tổ chức trực bảo vệ, bảo đảm an ninh trật tự dịp nghỉ lễ, Tết và ổn định sĩ số sau kỳ nghỉ';
      case 'tcm_boi_duong_hsg_phu_dao':
        return 'Kết quả công tác bồi dưỡng học sinh giỏi và phụ đạo học sinh chưa đạt $hk năm học $sy';
      case 'tcm_du_gio_thao_giang':
        return 'Kết quả công tác dự giờ, thăm lớp và thao giảng chuyên đề $hk năm học $sy';
      case 'tcm_day_thay_thuc_hien_ct':
        return 'Tình hình thực hiện chương trình, bố trí dạy thay, dạy bù của Tổ chuyên môn tháng ${now.month}/${now.year}';
      case 'tcm_stem_doi_moi_ppdh':
        return 'Kết quả triển khai giáo dục STEM/STEAM, năng lực số và đổi mới phương pháp dạy học năm học $sy';
      case 'gvcn_hop_phu_huynh':
        return 'Tình hình học tập, rèn luyện của lớp phục vụ Hội nghị Cha mẹ học sinh $hk năm học $sy';
      case 'gvcn_hs_nguy_co_bo_hoc':
        return 'Rà soát danh sách và kết quả vận động học sinh có nguy cơ bỏ học năm học $sy';
      case 'gvcn_ban_giao_he_an_toan':
        return 'Công tác giáo dục đạo đức, kỹ năng an toàn và bàn giao học sinh về sinh hoạt hè năm học $sy';
      case 'gvbm_on_tap_phu_dao':
        return 'Kết quả phụ đạo học sinh chưa đạt và bồi dưỡng học sinh năng khiếu bộ môn $hk năm học $sy';
      case 'gvbm_tu_danh_gia_vien_chuc':
        return 'Tự đánh giá, xếp loại chất lượng viên chức và chuẩn nghề nghiệp giáo viên năm học $sy';
      default:
        return '${template.name} năm học $sy';
    }
  }

  static String _buildOpening(
      ReportTemplateInfo template, ReportAppSnapshot snap) {
    final sy = snap.schoolYear;
    switch (template.id) {
      case 'bgh_pccm_tkb_thua_thieu':
        return 'Căn cứ Luật Nhà giáo số 73/2025/QH15; Thông tư số 99/2026/TT-BGDĐT ngày 30/11/2026 của Bộ Giáo dục và Đào tạo quy định chế độ làm việc đối với giáo viên phổ thông; Thông tư số 21/2025/TT-BGDĐT ngày 23/9/2025 quy định chế độ trả tiền lương dạy thêm giờ và Nghị định số 161/2026/NĐ-CP quy định mức lương cơ sở (${_formatMoney(snap.baseSalary)} đồng/tháng), nhà trường báo cáo tình hình phân công chuyên môn và thực hiện chế độ làm việc năm học $sy như sau:';
      case 'bgh_doi_ngu_luong_che_do':
        return 'Căn cứ Luật Nhà giáo số 73/2025/QH15 và Nghị định số 161/2026/NĐ-CP của Chính phủ quy định mức lương cơ sở (${_formatMoney(snap.baseSalary)} đồng/tháng), nhà trường báo cáo tình hình đội ngũ cán bộ, giáo viên, nhân viên và thực hiện chế độ lương, phụ cấp năm học $sy như sau:';
      case 'tcm_so_ket_tong_ket':
      case 'tcm_sinh_hoat_chuyen_mon':
      case 'tcm_kiem_tra_ho_so':
      case 'tcm_chat_luong_bo_mon':
        return 'Thực hiện Kế hoạch giáo dục nhà trường năm học $sy, Thông tư số 15/2026/TT-BGDĐT ban hành Điều lệ trường phổ thông và Công văn số 5512/BGDĐT-GDTrH, Tổ chuyên môn kính báo cáo Ban Giám hiệu kết quả triển khai nhiệm vụ như sau:';
      case 'gvcn_so_ket_lop':
      case 'gvcn_si_so_chuyen_can':
      case 'gvcn_tinh_hinh_tuan_thang':
        return 'Thực hiện Kế hoạch công tác chủ nhiệm lớp năm học $sy của nhà trường, Giáo viên chủ nhiệm kính báo cáo tình hình sĩ số, chuyên cần, nề nếp, kết quả học tập và rèn luyện của lớp như sau:';
      case 'gvbm_chat_luong_mon':
      case 'gvbm_tien_do_chuong_trinh':
        return 'Thực hiện Kế hoạch dạy học năm học $sy và Thông tư số 22/2021/TT-BGDĐT quy định về đánh giá học sinh, cá nhân giáo viên kính báo cáo Ban Giám hiệu và Tổ chuyên môn kết quả thực hiện nhiệm vụ như sau:';
      default:
        return 'Thực hiện Thông tư số 15/2026/TT-BGDĐT ngày 24/3/2026 của Bộ trưởng Bộ Giáo dục và Đào tạo ban hành Điều lệ trường phổ thông và Kế hoạch thực hiện nhiệm vụ năm học $sy, nhà trường báo cáo kết quả triển khai các mặt công tác như sau:';
    }
  }

  static List<ReportSectionDraft> _buildSections(
      ReportTemplateInfo template, ReportAppSnapshot snap) {
    final enrollTable = _buildSchoolEnrollmentTable(snap);
    final workloadTable = _buildTeacherWorkloadTable(snap);
    final gradeTable = _buildGradebookSummaryTable(snap);
    final staffTable = _buildStaffSalaryTable(snap);
    final lbgTable = _buildPersonalLbgTable(snap);

    final hsSummary = snap.totalStudents > 0
        ? 'Toàn trường hiện có ${snap.totalClasses} lớp với tổng số ${snap.totalStudents} học sinh.'
        : 'Toàn trường có ...... lớp với tổng số ...... học sinh (trong đó nữ: ...... em; dân tộc thiểu số: ...... em; bán trú: ...... em).';

    final staffSummary = snap.totalStaff > 0
        ? 'Tổng số cán bộ, giáo viên, nhân viên hiện có: ${snap.totalStaff} người.'
        : 'Tổng số cán bộ, giáo viên, nhân viên: ...... người (trong đó CBQL: ......; Giáo viên: ......; Nhân viên: ......).';

    final kySoSummary = _buildKySoSummaryText(snap);

    switch (template.id) {
      // 1 & 2: Sơ kết HK / Tổng kết năm học BGH
      case 'bgh_so_ket_hk':
      case 'bgh_tong_ket_nam':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. ĐẶC ĐIỂM TÌNH HÌNH',
            phraseCategoryKey: 'dac_diem_thuan_loi',
            body:
                '1. Quy mô trường lớp và đội ngũ\n- $hsSummary\n- $staffSummary\n- Cơ sở vật chất, phòng học và thiết bị dạy học: ......\n2. Thuận lợi\n- Nhận được sự quan tâm chỉ đạo sát sao của cấp ủy Đảng, chính quyền địa phương và sự phối hợp tích cực của cha mẹ học sinh.\n- Tập thể cán bộ, giáo viên, nhân viên đoàn kết, tâm huyết, nghiêm túc chấp hành kỷ cương, nề nếp trường học.\n3. Khó khăn\n- Cơ sở vật chất, thiết bị dạy học một số môn còn hạn chế; đời sống của một bộ phận gia đình học sinh còn khó khăn.',
            tables: enrollTable != null ? [enrollTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ THỰC HIỆN CÁC NHIỆM VỤ TRỌNG TÂM',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '1. Công tác quản lý, chỉ đạo và thực hiện chương trình\n- Nhà trường tổ chức thực hiện nghiêm túc kế hoạch giáo dục theo Chương trình GDPT 2018, bảo đảm dạy đủ, đúng phân phối chương trình.\n- Duy trì nề nếp sinh hoạt tổ chuyên môn tối thiểu 02 lần/tháng gắn với đổi mới phương pháp dạy học, giáo dục STEM và kiểm tra đánh giá theo Thông tư 22/2021/TT-BGDĐT.\n2. Công tác duy trì sĩ số và giáo dục đạo đức, kỹ năng sống\n- Tỷ lệ duy trì sĩ số đạt: ......%; tỷ lệ chuyên cần bình quân đạt: ......%.\n- Làm tốt công tác giáo dục đạo đức, an toàn giao thông, phòng chống bạo lực học đường và chăm lo học sinh bán trú.\n3. Kết quả chất lượng giáo dục (Học tập & Rèn luyện)\n- Kết quả học tập: Mức Tốt: ...... em (......%); Khá: ...... em (......%); Đạt: ...... em (......%); Chưa đạt: ...... em (......%).\n- Kết quả rèn luyện: Mức Tốt: ...... em (......%); Khá: ...... em (......%); Đạt: ...... em (......%); Chưa đạt: ...... em (......%).\n4. Chuyển đổi số và quản lý hồ sơ điện tử\n$kySoSummary',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. ĐÁNH GIÁ CHUNG, TỒN TẠI VÀ NGUYÊN NHÂN',
            phraseCategoryKey: 'ton_tai_han_che',
            body:
                '1. Ưu điểm nổi bật\n- Kỷ cương, nền nếp dạy và học được giữ vững; các chỉ tiêu cơ bản bám sát kế hoạch năm học đề ra.\n2. Tồn tại, hạn chế\n- Chất lượng giáo dục giữa các lớp, bộ môn còn chưa thật sự đồng đều; còn một bộ phận nhỏ học sinh chưa tự giác học tập.\n- ......',
          ),
          ReportSectionDraft(
            id: 'sec_4',
            heading: 'IV. PHƯƠNG HƯỚNG, NHIỆM VỤ TRỌNG TÂM THỜI GIAN TỚI',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '1. Tiếp tục đẩy mạnh công tác duy trì sĩ số, nâng cao tỷ lệ chuyên cần và chất lượng giáo dục đại trà, mũi nhọn.\n2. Tăng cường kiểm tra nội bộ, đổi mới sinh hoạt chuyên môn theo nghiên cứu bài học và chuẩn hóa 100% hồ sơ ký số trên vnEdu.\n3. Bảo đảm đầy đủ, kịp thời chế độ chính sách đối với đội ngũ nhà giáo và học sinh theo quy định.',
          ),
          ReportSectionDraft(
            id: 'sec_5',
            heading: 'V. KIẾN NGHỊ, ĐỀ XUẤT',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Đề nghị cấp ủy, chính quyền địa phương và cơ quan quản lý cấp trên tiếp tục quan tâm đầu tư cơ sở vật chất, trang thiết bị dạy học và hỗ trợ công tác vận động học sinh ra lớp.\n- ......',
          ),
        ];

      // 3: Báo cáo Công tác Tháng / Tuần
      case 'bgh_cong_tac_thang':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TÌNH HÌNH SĨ SỐ, CHUYÊN CẦN VÀ NỀ NẾP',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- $hsSummary\n- Tình hình chuyên cần và điểm danh trong kỳ: ${snap.attendanceHistory.isNotEmpty ? "đã ghi nhận ${snap.attendanceHistory.length} lượt kiểm tra sĩ số" : "......"}.\n- Nề nếp dạy và học, trực ban, vệ sinh trường lớp được duy trì ổn định.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ CÔNG TÁC CHUYÊN MÔN & HỒ SƠ ĐIỆN TỬ',
            phraseCategoryKey: 'ho_so_chuyen_doi_so',
            body:
                '- Thực hiện chương trình và Thời khóa biểu: Đảm bảo đúng tiến độ tuần học; công tác bố trí dạy thay, dạy bù thực hiện kịp thời.\n- Tình hình hồ sơ điện tử, ký số Sổ đầu bài và duyệt Giáo án:\n$kySoSummary',
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. TỒN TẠI VÀ BIỆN PHÁP KHẮC PHỤC',
            phraseCategoryKey: 'ton_tai_han_che',
            body:
                '- Tiếp tục đôn đốc các trường hợp hoàn thiện ký số hồ sơ và rà soát học sinh vắng học không phép.\n- ......',
          ),
          ReportSectionDraft(
            id: 'sec_4',
            heading: 'IV. NHIỆM VỤ TRỌNG TÂM KỲ TIẾP THEO',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '1. Duy trì nghiêm túc nền nếp chuyên môn, sinh hoạt tổ chuyên môn và kiểm tra định kỳ theo kế hoạch.\n2. Hoàn thành đúng hạn các loại báo cáo, dữ liệu ngành và hồ sơ ký số trên vnEdu.\n3. ......',
          ),
        ];

      // 4: Quy mô, Sĩ số & Chuyên cần
      case 'bgh_si_so_chuyen_can':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THỐNG KÊ QUY MÔ TRƯỜNG LỚP VÀ SĨ SỐ HỌC SINH',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- $hsSummary\n- Số học sinh chuyển đến: ...... em; số học sinh chuyển đi: ...... em; số học sinh bỏ học: ...... em.\n- Tỷ lệ duy trì sĩ số so với đầu năm học đạt: ......%.',
            tables: enrollTable != null ? [enrollTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. TÌNH HÌNH CHUYÊN CẦN VÀ GIẢI PHÁP DUY TRÌ SĨ SỐ',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- Nhà trường tổ chức điểm danh hằng ngày, nắm bắt kịp thời nguyên nhân vắng học của từng em để phối hợp cùng gia đình, trưởng bản và các đoàn thể vận động học sinh ra lớp.\n- Đối với học sinh bán trú, duy trì tốt chế độ chăm sóc, tự học buổi tối và bảo đảm an toàn.',
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. KIẾN NGHỊ, ĐỀ XUẤT',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Đề nghị Ủy ban nhân dân xã và các thôn/bản tiếp tục phối hợp chặt chẽ trong công tác tuyên truyền, vận động học sinh đi học chuyên cần.\n- ......',
          ),
        ];

      // 5: PCCM, TKB & Dạy thêm giờ
      case 'bgh_pccm_tkb_thua_thieu':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CĂN CỨ XÂY DỰNG ĐỊNH MỨC VÀ PHÂN CÔNG CHUYÊN MÔN',
            phraseCategoryKey: 'doi_ngu_che_do_gio',
            body:
                '- Áp dụng định mức tiết dạy theo Thông tư số 99/2026/TT-BGDĐT (Tiểu học: 24 tiết/tuần; THCS: 20 tiết/tuần; THPT: 18 tiết/tuần; Hiệu trưởng: 02 tiết/tuần; Phó Hiệu trưởng: 04 tiết/tuần; giảm trừ GVCN: 04 tiết, Tổ trưởng: 03 tiết, Tổ phó: 01 tiết).\n- Áp dụng cách tính tiền lương dạy thêm giờ theo Thông tư số 21/2025/TT-BGDĐT (tổng số tiết dạy thêm giờ được thanh toán không quá 200 tiết/năm học/nhà giáo) và mức lương cơ sở ${_formatMoney(snap.baseSalary)} đồng/tháng theo Nghị định số 161/2026/NĐ-CP.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ PHÂN CÔNG CHUYÊN MÔN VÀ THỪA/THIẾU GIỜ',
            phraseCategoryKey: 'doi_ngu_che_do_gio',
            body: workloadTable != null
                ? '- Tổng hợp chi tiết định mức và số tiết thực dạy của từng giáo viên theo đợt TKB hiện hành tại bảng dưới đây:'
                : '- Chưa có dữ liệu đợt TKB trong ứng dụng. Số liệu tổng hợp (điền bổ sung): Tổng số GV: ......; Tổng số tiết thực dạy/tuần: ......; Số tiết thừa giờ dự kiến: ...... tiết.',
            tables: workloadTable != null ? [workloadTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. ĐỀ XUẤT, KIẾN NGHỊ',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Đề nghị cơ quan có thẩm quyền xem xét phê duyệt phương án phân công chuyên môn và bố trí kinh phí thanh toán tiền lương dạy thêm giờ đúng quy định cho đội ngũ giáo viên.\n- ......',
          ),
        ];

      // 6: Chuyển đổi số, Ký số & Hồ sơ điện tử
      case 'bgh_ho_so_chuyen_doi_so':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TÌNH HÌNH TRIỂN KHAI HỒ SƠ ĐIỆN TỬ VÀ KÝ SỐ',
            phraseCategoryKey: 'ho_so_chuyen_doi_so',
            body:
                '- 100% cán bộ quản lý, giáo viên sử dụng hệ thống vnEdu trong quản lý dạy học, sổ điểm, học bạ số, sổ đầu bài điện tử, lịch báo giảng và kế hoạch bài dạy.\n$kySoSummary',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. TỒN TẠI VÀ GIẢI PHÁP HOÀN THIỆN',
            phraseCategoryKey: 'ton_tai_han_che',
            body:
                '- Tiếp tục rà soát, nhắc nhở cá nhân còn chậm ký số sổ đầu bài hoặc nộp kế hoạch bài dạy hoàn thiện trước thời hạn cuối tuần/tháng.\n- Tăng cường hỗ trợ kỹ thuật và bảo đảm hạ tầng mạng ổn định phục vụ chuyển đổi số toàn diện.',
          ),
        ];

      // 7: Đội ngũ CBGVNV, Nâng bậc lương & Phụ cấp
      case 'bgh_doi_ngu_luong_che_do':
        final dueCount = snap.salaryStaff.where((e) => e.isDueSoon).length;
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THỰC TRẠNG ĐỘI NGŨ CÁN BỘ, GIÁO VIÊN, NHÂN VIÊN',
            phraseCategoryKey: 'doi_ngu_che_do_gio',
            body:
                '- $staffSummary\n- Mức lương cơ sở hiện áp dụng: ${_formatMoney(snap.baseSalary)} đồng/tháng theo Nghị định 161/2026/NĐ-CP.\n- Số cán bộ, giáo viên dự kiến đến hạn nâng bậc lương / phụ cấp thâm niên trong kỳ: ${snap.salaryStaff.isNotEmpty ? "$dueCount người" : "...... người"}.',
            tables: staffTable != null ? [staffTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CÔNG TÁC THỰC HIỆN CHẾ ĐỘ CHÍNH SÁCH VÀ ĐỀ XUẤT',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Nhà trường thực hiện rà soát công khai, minh bạch, lập đầy đủ hồ sơ đề nghị giải quyết chế độ nâng bậc lương thường xuyên, nâng bậc lương trước thời hạn và phụ cấp thâm niên nhà giáo đúng quy định.\n- Kiến nghị: ......',
          ),
        ];

      // 8: Tổ CM - Sơ kết / Tổng kết
      case 'tcm_so_ket_tong_ket':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. ĐẶC ĐIỂM TÌNH HÌNH TỔ CHUYÊN MÔN',
            phraseCategoryKey: 'dac_diem_thuan_loi',
            body:
                '- Tổng số thành viên trong tổ: ...... đồng chí (Đảng viên: ......; Trình độ chuẩn/trên chuẩn: ......).\n- Các môn học phụ trách: ......\n- Thuận lợi & Khó khăn: ......',
            tables: workloadTable != null ? [workloadTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ THỰC HIỆN NHIỆM VỤ CHUYÊN MÔN',
            phraseCategoryKey: 'sinh_hoat_to_chuyen_mon',
            body:
                '1. Thực hiện chương trình và sinh hoạt chuyên môn\n- Duy trì sinh hoạt tổ chuyên môn định kỳ 02 lần/tháng; tổ chức ...... chuyên đề / tiết dạy minh họa nghiên cứu bài học.\n2. Kiểm tra hồ sơ chuyên môn, giáo án & lịch báo giảng\n$kySoSummary\n3. Chất lượng bộ môn\n- Tổng hợp kết quả kiểm tra đánh giá các lớp phụ trách:',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. TỒN TẠI, PHƯƠNG HƯỚNG VÀ ĐỀ XUẤT',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Tồn tại: ......\n- Phương hướng thời gian tới: Tập trung nâng cao chất lượng đại trà, phụ đạo học sinh chưa đạt và bồi dưỡng học sinh năng khiếu.\n- Đề xuất với Ban Giám hiệu: ......',
          ),
        ];

      // 9: Tổ CM - Sinh hoạt chuyên môn định kỳ
      case 'tcm_sinh_hoat_chuyen_mon':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CÔNG TÁC TỔ CHỨC SINH HOẠT CHUYÊN MÔN',
            phraseCategoryKey: 'sinh_hoat_to_chuyen_mon',
            body:
                '- Số buổi sinh hoạt chuyên môn đã tổ chức trong tháng: 02 buổi (đạt 100% kế hoạch).\n- Thành phần tham dự: ...... / ...... thành viên (vắng: ......, lý do: ......).\n- Chủ đề sinh hoạt / Nghiên cứu bài học: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ THẢO LUẬN, DỰ GIỜ VÀ RÚT KINH NGHIỆM',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Số tiết dự giờ, thao giảng trong kỳ: ...... tiết (xếp loại Giỏi: ......; Khá: ......).\n- Những nội dung chuyên môn đã thống nhất điều chỉnh về phương pháp dạy học, phân phối chương trình và kiểm tra đánh giá: ......\n- Tình hình hồ sơ giáo án, lịch báo giảng của tổ:\n$kySoSummary',
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. KẾ HOẠCH SINH HOẠT KỲ TỚI',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Nội dung trọng tâm kỳ tới: ......\n- Phân công giáo viên dạy minh họa / chuẩn bị chuyên đề: ......',
          ),
        ];

      // 10: Tổ CM - Kiểm tra hồ sơ, Giáo án & LBG
      case 'tcm_kiem_tra_ho_so':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. KẾT QUẢ KIỂM TRA HỒ SƠ CHUYÊN MÔN TRONG TỔ',
            phraseCategoryKey: 'ho_so_chuyen_doi_so',
            body:
                '- Nội dung kiểm tra: Kế hoạch giáo dục cá nhân, Kế hoạch bài dạy (Giáo án ký số), Lịch báo giảng và Sổ đầu bài điện tử.\n$kySoSummary',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NHẬN XÉT, ĐÁNH GIÁ VÀ BIỆN PHÁP ĐÔN ĐỐC',
            phraseCategoryKey: 'ton_tai_han_che',
            body:
                '- Ưu điểm: Đa số giáo viên nộp kế hoạch bài dạy và cập nhật lịch báo giảng đúng tiến độ.\n- Hạn chế cần khắc phục: Nhắc nhở các đồng chí còn thiếu tiết ký sổ đầu bài hoặc giáo án cần chỉnh sửa bổ sung hoàn thành trước ngày ....../....../......',
          ),
        ];

      // 11: Tổ CM - Chất lượng bộ môn
      case 'tcm_chat_luong_bo_mon':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THỐNG KÊ CHẤT LƯỢNG BỘ MÔN',
            phraseCategoryKey: 'chat_luong_giao_duc',
            body: gradeTable != null
                ? '- Kết quả đánh giá học sinh các lớp đã nhập điểm trên Sổ điểm giáo viên được tổng hợp tại bảng sau:'
                : '- Chưa có dữ liệu bảng điểm trong Sổ điểm giáo viên. Số liệu tổng hợp (điền bổ sung): Tổng số HS: ......; Tốt: ......; Khá: ......; Đạt: ......; Chưa đạt: ......',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. PHÂN TÍCH NGUYÊN NHÂN VÀ GIẢI PHÁP NÂNG CAO CHẤT LƯỢNG',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Nguyên nhân đạt được & hạn chế: ......\n- Giải pháp thời gian tới: Phân loại sát nhóm học sinh chưa đạt để tổ chức phụ đạo, tăng cường luyện tập thực hành và đổi mới câu hỏi kiểm tra đánh giá.',
          ),
        ];

      // 12, 13, 14: GVCN
      case 'gvcn_so_ket_lop':
      case 'gvcn_si_so_chuyen_can':
      case 'gvcn_tinh_hinh_tuan_thang':
        final lop = snap.dashboard.soKetLopName.trim();
        final lopStudents = lop.isNotEmpty
            ? snap.dashboard.students
                .where((s) => s.lop.trim().toLowerCase() == lop.toLowerCase())
                .toList()
            : <StudentEntry>[];
        final lopFemaleCount = lopStudents
            .where((s) =>
                s.gioiTinh.toLowerCase().contains('nữ') ||
                s.gioiTinh.toLowerCase() == 'nu')
            .length;
        final lopBoardingCount = lopStudents.where((s) => s.isBoarding).length;
        final lopInfo = lopStudents.isNotEmpty
            ? 'Lớp $lop có tổng số ${lopStudents.length} học sinh (Nữ: $lopFemaleCount em; Bán trú: $lopBoardingCount em).'
            : 'Lớp ...... có tổng số ...... học sinh (Nữ: ...... em; Dân tộc: ...... em; Bán trú: ...... em).';
        final soKetNote = snap.dashboard.soKetMissingWeekLabels.isNotEmpty
            ? 'Các tuần chưa hoàn thiện sơ kết GVCN: ${snap.dashboard.soKetMissingWeekLabels.join(', ')}.'
            : 'Đã theo dõi, cập nhật đầy đủ sơ kết nề nếp các tuần trong kỳ.';
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TÌNH HÌNH SĨ SỐ VÀ CHUYÊN CẦN CỦA LỚP',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- $lopInfo\n- Tổng số lượt nghỉ học trong kỳ: ...... (Có phép: ......; Không phép: ......). Tỷ lệ chuyên cần đạt: ......%.\n- $soKetNote',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ RÈN LUYỆN, NỀ NẾP VÀ HỌC TẬP',
            phraseCategoryKey: 'cong_tac_chu_nhiem',
            body:
                '1. Về nề nếp, đạo đức và phong trào thi đua\n- Đa số học sinh chấp hành tốt nội quy trường lớp, tham gia tích cực các hoạt động tập thể, giữ gìn vệ sinh và an toàn trường học.\n2. Về kết quả học tập\n- Mức Tốt: ...... em; Khá: ...... em; Đạt: ...... em; Chưa đạt: ...... em.\n- Học sinh tiêu biểu cần biểu dương: ......\n- Học sinh cần quan tâm, phối hợp gia đình hỗ trợ: ......',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. BIỆN PHÁP PHỐI HỢP VÀ PHƯƠNG HƯỚNG KỲ TỚI',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '1. Duy trì chặt chẽ việc điểm danh đầu buổi và thông tin kịp thời với cha mẹ học sinh.\n2. Phát huy vai trò Ban cán sự lớp và mô hình "Đôi bạn cùng tiến" giúp đỡ học sinh chưa đạt.\n3. Đề xuất với Ban Giám hiệu (nếu có): ......',
          ),
        ];

      // 15: GVBM - Chất lượng môn
      case 'gvbm_chat_luong_mon':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THỐNG KÊ CHẤT LƯỢNG BỘ MÔN PHỤ TRÁCH',
            phraseCategoryKey: 'chat_luong_giao_duc',
            body: gradeTable != null
                ? '- Kết quả đánh giá học sinh các lớp phụ trách được tổng hợp tự động từ Sổ điểm giáo viên:'
                : '- Các lớp giảng dạy: ......; Tổng số học sinh: ......; Mức Tốt: ......; Khá: ......; Đạt: ......; Chưa đạt: ......',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NHẬN XÉT VÀ GIẢI PHÁP NÂNG CAO CHẤT LƯỢNG',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Nhận xét ưu điểm và hạn chế của học sinh trong quá trình học tập bộ môn: ......\n- Giải pháp kỳ tới: Tăng cường hướng dẫn tự học, giao bài tập phân hóa và kèm cặp trực tiếp các em chưa đạt yêu cầu.',
          ),
        ];

      // === 11 MẪU BGH MỞ RỘNG ===
      case 'bgh_khai_giang_dau_nam':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CÔNG TÁC CHUẨN BỊ VÀ TỔ CHỨC LỄ KHAI GIẢNG',
            phraseCategoryKey: 'pho_cap_tuyen_sinh',
            body:
                '- Nhà trường đã hoàn thành vệ sinh khuôn viên, tu sửa cơ sở vật chất, trang trí khánh tiết và tổ chức Lễ Khai giảng trang trọng, an toàn, tạo không khí phấn khởi cho giáo viên và học sinh.\n- Công tác vận động học sinh ra lớp và đảm bảo sách giáo khoa, đồ dùng học tập: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. QUY MÔ TRƯỜNG LỚP, SĨ SỐ VÀ ĐỘI NGŨ ĐẦU NĂM HỌC',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- $hsSummary\n- $staffSummary\n- Đã hoàn tất phân công chuyên môn, ban hành Thời khóa biểu chính thức và ổn định nền nếp dạy học từ tuần đầu tiên.',
            tables: enrollTable != null ? [enrollTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. KHÓ KHĂN VÀ KIẾN NGHỊ ĐẦU NĂM HỌC',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Khó khăn về đội ngũ / cơ sở vật chất / thiết bị dạy học: ......\n- Kiến nghị, đề xuất với cấp trên: ......',
          ),
        ];

      case 'bgh_ban_tru_chinh_sach':
        final totalBoarding =
            snap.dashboard.students.where((s) => s.isBoarding).length;
        final totalEthnic = snap.dashboard.students.where((s) {
          final dt = s.danToc.trim().toLowerCase();
          return dt.isNotEmpty && dt != 'kinh';
        }).length;
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. QUY MÔ HỌC SINH BÁN TRÚ VÀ ĐỐI TƯỢNG HƯỞNG CHÍNH SÁCH',
            phraseCategoryKey: 'ban_tru_chinh_sach',
            body:
                '- $hsSummary\n- Số học sinh dân tộc thiểu số: ${snap.totalStudents > 0 ? "$totalEthnic em" : "...... em"}; Số học sinh ở bán trú tại trường: ${snap.totalStudents > 0 ? "$totalBoarding em" : "...... em"}.\n- Công tác rà soát, lập danh sách đề nghị hưởng chế độ tiền ăn, nhà ở, gạo và chi phí học tập được thực hiện công khai, đúng đối tượng.',
            tables: enrollTable != null ? [enrollTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CÔNG TÁC QUẢN LÝ NUÔI DƯỠNG, ATTP VÀ TỰ HỌC BUỔI TỐI',
            phraseCategoryKey: 'ban_tru_chinh_sach',
            body:
                '- Bếp ăn tập thể thực hiện nghiêm quy trình bếp một chiều, kiểm thực 3 bước, lưu mẫu thức ăn 24 giờ và công khai thực đơn hằng ngày; không để xảy ra ngộ độc thực phẩm.\n- Duy trì phân công giáo viên trực quản lý khu bán trú, hướng dẫn học sinh tự học buổi tối và rèn luyện kỹ năng sống.',
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. TỒN TẠI VÀ KIẾN NGHỊ',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Khó khăn về nhà ở bán trú, nước sinh hoạt, trang thiết bị bếp ăn: ......\n- Kiến nghị: ......',
          ),
        ];

      case 'bgh_pho_cap_giao_duc':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. KẾT QUẢ ĐIỀU TRA VÀ HUY ĐỘNG ĐỐI TƯỢNG PHỔ CẬP',
            phraseCategoryKey: 'pho_cap_tuyen_sinh',
            body:
                '- $hsSummary\n- Số trẻ trong độ tuổi phổ cập trên địa bàn: ......; Số huy động ra lớp: ...... (đạt ......%).\n- Tỷ lệ học sinh hoàn thành chương trình / tốt nghiệp THCS đạt: ......%; Tỷ lệ thanh thiếu niên 15-18 tuổi có bằng tốt nghiệp THCS đạt: ......%.',
            tables: enrollTable != null ? [enrollTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CÔNG TÁC CẬP NHẬT HỒ SƠ PHỔ CẬP VÀ GIẢI PHÁP DUY TRÌ',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- Cập nhật đầy đủ phiếu điều tra và số liệu lên hệ thống phần mềm Phổ cập giáo dục - Xóa mù chữ khớp với CSDL ngành.\n- Phối hợp chặt chẽ với UBND xã, các thôn/bản vận động học sinh có nguy cơ nghỉ học tiếp tục đến trường.',
          ),
        ];

      case 'bgh_kiem_tra_noi_bo':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. KẾT QUẢ THỰC HIỆN KẾ HOẠCH KIỂM TRA NỘI BỘ',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Kiểm tra toàn diện hoạt động sư phạm nhà giáo: ...... đồng chí (Xếp loại Tốt: ......; Khá: ......; Đạt: ......).\n- Kiểm tra chuyên đề hồ sơ chuyên môn, giáo án điện tử, lịch báo giảng và sổ đầu bài:\n$kySoSummary\n- Kiểm tra công tác tài chính, tài sản, thư viện, thiết bị và bán trú: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NHẬN XÉT, XỬ LÝ SAU KIỂM TRA VÀ KẾ HOẠCH TIẾP THEO',
            phraseCategoryKey: 'ton_tai_han_che',
            body:
                '- Ưu điểm nổi bật: ......\n- Tồn tại đã yêu cầu khắc phục và thời hạn hoàn thành: ......\n- Trọng tâm kiểm tra nội bộ kỳ tới: ......',
          ),
        ];

      case 'bgh_to_chuc_kiem_tra_thi':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CÔNG TÁC CHUẨN BỊ, RA ĐỀ VÀ COI THI, CHẤM THI',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Nhà trường đã ban hành Quyết định thành lập Hội đồng ra đề, coi thi, chấm thi; phổ biến quy chế đầy đủ tới 100% cán bộ, giáo viên và học sinh.\n- Đề kiểm tra được xây dựng đúng ma trận, bản đặc tả theo Thông tư 22/2021/TT-BGDĐT, bảo mật tuyệt đối.\n- Số phòng thi: ...... phòng; Tổng số thí sinh dự thi: ...... / ...... (vắng: ......, lý do: ......). Quá trình coi thi diễn ra nghiêm túc, an toàn, không có trường hợp vi phạm quy chế.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ PHỔ ĐIỂM VÀ ĐÁNH GIÁ CHẤT LƯỢNG',
            phraseCategoryKey: 'chat_luong_giao_duc',
            body: gradeTable != null
                ? '- Tổng hợp kết quả điểm kiểm tra từ Sổ điểm giáo viên:'
                : '- Thống kê phổ điểm chung toàn trường: Mức Tốt (≥ 8,0): ......%; Khá (6,5–7,9): ......%; Đạt (5,0–6,4): ......%; Chưa đạt (< 5,0): ......%.',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. BIỆN PHÁP ĐIỀU CHỈNH DẠY HỌC SAU KIỂM TRA',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Chỉ đạo các tổ chuyên môn phân tích lỗi sai phổ biến của học sinh, tổ chức phụ đạo nhóm học sinh chưa đạt và điều chỉnh phương pháp ôn tập sát thực tế.',
          ),
        ];

      case 'bgh_an_toan_pccc_blhd':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CÔNG TÁC TUYÊN TRUYỀN, PHÒNG CHỐNG BẠO LỰC HỌC ĐƯỜNG & ATGT',
            phraseCategoryKey: 'an_toan_pccc_yte',
            body:
                '- 100% học sinh và cha mẹ học sinh ký cam kết chấp hành Luật Giao thông đường bộ, phòng chống bạo lực học đường, phòng chống ma túy, thuốc lá điện tử, đuối nước và sử dụng mạng xã hội an toàn.\n- Số buổi tuyên truyền, sinh hoạt chuyên đề đã tổ chức: ...... buổi; Không để xảy ra vụ việc bạo lực học đường hoặc mất an toàn nghiêm trọng.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CÔNG TÁC PHÒNG CHÁY CHỮA CHÁY, Y TẾ VÀ AN NINH TRƯỜNG HỌC',
            phraseCategoryKey: 'an_toan_pccc_yte',
            body:
                '- Rà soát định kỳ hệ thống điện, bình chữa cháy, phương án thoát nạn; phối hợp với Trạm Y tế xã theo dõi sức khỏe, phòng chống dịch bệnh cho học sinh.\n- Phối hợp chặt chẽ với Công an xã bảo đảm an ninh trật tự khu vực cổng trường.',
          ),
        ];

      case 'bgh_csvc_thiet_bi_tv':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. HIỆN TRẠNG CƠ SỞ VẬT CHẤT, PHÒNG HỌC VÀ PHÒNG BỘ MÔN',
            phraseCategoryKey: 'csvc_tai_chinh_xhh',
            body:
                '- Quy mô hiện có: ${snap.totalClasses > 0 ? "${snap.totalClasses} lớp học" : "...... lớp học"}.\n- Tổng số phòng học kiên cố: ...... phòng; bán kiên cố: ...... phòng; phòng học bộ môn: ...... phòng; phòng chức năng / thư viện: ...... phòng.\n- Tình trạng bàn ghế, bảng viết, điện chiếu sáng, nước sạch và công trình vệ sinh: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. TÌNH HÌNH THIẾT BỊ DẠY HỌC, THƯ VIỆN VÀ ĐỀ XUẤT ĐẦU TƯ',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Tỷ lệ đáp ứng thiết bị dạy học tối thiểu theo CTGDPT 2018 đạt khoảng: ......%.\n- Số lượt giáo viên, học sinh mượn sách và sử dụng thiết bị thí nghiệm: ...... lượt.\n- Đề xuất bổ sung, sửa chữa hạng mục cấp thiết: ......',
          ),
        ];

      case 'bgh_tai_chinh_xhh':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CÔNG KHAI TÌNH HÌNH THU – CHI TÀI CHÍNH VÀ NGÂN SÁCH',
            phraseCategoryKey: 'csvc_tai_chinh_xhh',
            body:
                '- Nhà trường thực hiện nghiêm túc quy chế công khai tài chính theo Thông tư 09/2024/TT-BGDĐT trên bảng tin trường và Cổng thông tin điện tử.\n- Tổng dự toán ngân sách được giao: ...... đồng; Đã giải ngân: ...... đồng (đạt ......%).\n- Các khoản thu dịch vụ phục vụ, hỗ trợ hoạt động giáo dục thực hiện đúng Nghị quyết HĐND tỉnh, tuyệt đối không lạm thu.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CÔNG TÁC VẬN ĐỘNG TÀI TRỢ, XÃ HỘI HÓA GIÁO DỤC',
            phraseCategoryKey: 'csvc_tai_chinh_xhh',
            body:
                '- Thực hiện vận động tài trợ theo đúng quy trình Thông tư 16/2018/TT-BGDĐT trên tinh thần tự nguyện, công khai, minh bạch.\n- Tổng giá trị huy động tài trợ (tiền mặt/hiện vật quy đổi): ...... đồng; Mục đích sử dụng: ......',
          ),
        ];

      case 'bgh_thi_dua_khen_thuong':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. KẾT QUẢ PHONG TRÀO THI ĐUA VÀ ĐÁNH GIÁ VIÊN CHỨC',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- $staffSummary\n- Kết quả đánh giá, xếp loại viên chức cuối năm: Hoàn thành xuất sắc nhiệm vụ: ...... người; Hoàn thành tốt nhiệm vụ: ...... người; Hoàn thành nhiệm vụ: ...... người; Không hoàn thành nhiệm vụ: ...... người.\n- Số sáng kiến kinh nghiệm / giải pháp công tác được công nhận: ...... sáng kiến.',
            tables: staffTable != null ? [staffTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. ĐỀ NGHỊ KHEN THƯỞNG TẬP THỂ VÀ CÁ NHÂN',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Danh hiệu Tập thể Lao động tiên tiến / Xuất sắc: ......\n- Danh hiệu Chiến sĩ thi đua cơ sở: ...... đồng chí; Lao động tiên tiến: ...... đồng chí; Giấy khen các cấp: ...... đồng chí.',
          ),
        ];

      case 'bgh_kiem_dinh_chuan_qg':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TIẾN ĐỘ TỰ ĐÁNH GIÁ 5 TIÊU CHUẨN KIỂM ĐỊNH CHẤT LƯỢNG',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Tiêu chuẩn 1 (Tổ chức và quản lý nhà trường): Đạt mức ......\n- Tiêu chuẩn 2 (Cán bộ quản lý, giáo viên, nhân viên): $staffSummary — Đạt mức ......\n- Tiêu chuẩn 3 (Cơ sở vật chất và thiết bị dạy học): Đạt mức ......\n- Tiêu chuẩn 4 (Quan hệ giữa nhà trường, gia đình và xã hội): Đạt mức ......\n- Tiêu chuẩn 5 (Hoạt động giáo dục và kết quả giáo dục): $hsSummary — Đạt mức ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KHÓ KHĂN, LỘ TRÌNH HOÀN THIỆN VÀ KIẾN NGHỊ',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Các tiêu chí chưa đạt hoặc cần bổ sung minh chứng: ......\n- Đề xuất cấp trên hỗ trợ đầu tư để đạt chuẩn quốc gia mức độ ...... vào năm ......',
          ),
        ];

      case 'bgh_tet_le_truc_truong':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CÔNG TÁC TRỰC BẢO VỆ, AN NINH VÀ AN TOÀN TRƯỜNG HỌC',
            phraseCategoryKey: 'an_toan_pccc_yte',
            body:
                '- Nhà trường đã ban hành lịch phân công trực lãnh đạo, giáo viên và nhân viên bảo vệ 24/24 giờ trong suốt kỳ nghỉ.\n- Tình hình an ninh trật tự, phòng chống cháy nổ và bảo vệ tài sản công: Đảm bảo an toàn tuyệt đối, không xảy ra mất mát hay sự cố cháy nổ.\n- Tình hình cán bộ, giáo viên và học sinh đón lễ, Tết an toàn, chấp hành nghiêm quy định ATGT và pháp luật.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. TÌNH HÌNH SĨ SỐ VÀ ỔN ĐỊNH DẠY HỌC SAU KỲ NGHỈ',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- $hsSummary\n- Tỷ lệ học sinh đi học ngày đầu tiên sau kỳ nghỉ đạt: ......% (vắng: ...... em, lý do: ......).\n- Nhà trường đã triển khai ngay công tác vận động học sinh vắng học quay trở lại lớp và duy trì nền nếp dạy học bình thường.',
          ),
        ];

      // === 4 MẪU TỔ CHUYÊN MÔN MỞ RỘNG ===
      case 'tcm_boi_duong_hsg_phu_dao':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TÌNH HÌNH BỒI DƯỠNG HỌC SINH GIỎI VÀ PHỤ ĐẠO HỌC SINH CHƯA ĐẠT',
            phraseCategoryKey: 'boi_duong_hsg_on_thi',
            body:
                '- Đội tuyển học sinh giỏi các môn trong tổ: tổng số ...... học sinh; đã thực hiện ...... buổi bồi dưỡng.\n- Công tác phụ đạo học sinh chưa đạt: lập danh sách ...... học sinh, phân công giáo viên kèm cặp và theo dõi tiến bộ hằng tháng.',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ BƯỚC ĐẦU VÀ GIẢI PHÁP GIAI ĐOẠN TỚI',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Kết quả đạt được / số giải HSG (nếu có): ......\n- Biện pháp tiếp theo: Tăng cường luyện đề bám sát cấu trúc thi, kèm cặp sát nhóm học sinh còn hổng kiến thức cơ bản.',
          ),
        ];

      case 'tcm_du_gio_thao_giang':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TỔNG HỢP KẾT QUẢ DỰ GIỜ, THĂM LỚP VÀ THAO GIẢNG',
            phraseCategoryKey: 'sinh_hoat_to_chuyen_mon',
            body:
                '- Tổng số tiết dự giờ định kỳ và đột xuất trong tổ: ...... tiết (bình quân ...... tiết/GV).\n- Kết quả xếp loại tiết dạy: Giỏi: ...... tiết (......%); Khá: ...... tiết (......%); Đạt: ...... tiết.\n- Số tiết thao giảng / dạy minh họa nghiên cứu bài học cấp tổ, cấp trường: ...... tiết.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. RÚT KINH NGHIỆM CHUYÊN MÔN VÀ ĐỀ XUẤT',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Ưu điểm chung trong tổ chức hoạt động học của giáo viên: ......\n- Điểm cần khắc phục về phân bổ thời gian, kỹ thuật đặt câu hỏi và ứng dụng thiết bị/CNTT: ......',
          ),
        ];

      case 'tcm_day_thay_thuc_hien_ct':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TÌNH HÌNH THỰC HIỆN CHƯƠNG TRÌNH VÀ DẠY THAY, DẠY BÙ',
            phraseCategoryKey: 'doi_ngu_che_do_gio',
            body:
                '- Toàn bộ các môn trong tổ bảo đảm tiến độ phân phối chương trình đến tuần thứ ......\n- Tổng số tiết bố trí dạy thay / dạy bù trong kỳ: ...... tiết (do GV đi tập huấn, nghỉ chế độ, công tác: ......). Không để xảy ra tình trạng bỏ tiết hoặc trống lớp.',
            tables: workloadTable != null ? [workloadTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. ĐỀ XUẤT ĐIỀU CHỈNH CHUYÊN MÔN',
            phraseCategoryKey: 'kien_nghi_de_xuat',
            body:
                '- Đề xuất với Ban Giám hiệu về phân công chuyên môn / chế độ dạy thêm giờ: ......',
          ),
        ];

      case 'tcm_stem_doi_moi_ppdh':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. KẾT QUẢ TRIỂN KHAI GIÁO DỤC STEM/STEAM VÀ NĂNG LỰC SỐ',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Số bài học STEM / chủ đề liên môn đã tổ chức trong kỳ: ...... chủ đề; Số sản phẩm học sinh trưng bày: ...... sản phẩm.\n- Ứng dụng công nghệ thông tin, học liệu số, thí nghiệm ảo và công cụ AI hỗ trợ thiết kế bài giảng, kiểm tra đánh giá: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KHÓ KHĂN VÀ KẾ HOẠCH NHÂN RỘNG',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Hạn chế về vật tư thực hành, thời lượng và thiết bị số: ......\n- Kế hoạch tổ chức Ngày hội STEM / chuyên đề đổi mới PPDH kỳ tới: ......',
          ),
        ];

      // === 3 MẪU GVCN MỞ RỘNG ===
      case 'gvcn_hop_phu_huynh':
        final lopP = snap.dashboard.soKetLopName.trim();
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TÌNH HÌNH SĨ SỐ, NỀ NẾP VÀ HOẠT ĐỘNG CỦA LỚP',
            phraseCategoryKey: 'cong_tac_chu_nhiem',
            body:
                '- Lớp ${lopP.isNotEmpty ? lopP : "......"}: Sĩ số hiện tại ...... học sinh; tỷ lệ chuyên cần đạt ......%.\n- Nhận xét chung về ý thức học tập, đồng phục, vệ sinh, an toàn giao thông và tham gia phong trào thi đua của học sinh.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ HỌC TẬP, RÈN LUYỆN VÀ PHƯƠNG HƯỚNG PHỐI HỢP',
            phraseCategoryKey: 'chat_luong_giao_duc',
            body:
                '- Kết quả rèn luyện: Tốt: ......; Khá: ......; Đạt: ......; Chưa đạt: ......\n- Kết quả học tập: Tốt: ......; Khá: ......; Đạt: ......; Chưa đạt: ......\n- Nội dung đề nghị Cha mẹ học sinh phối hợp quản lý giờ tự học ở nhà, an toàn giao thông và sử dụng điện thoại hợp lý.',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
        ];

      case 'gvcn_hs_nguy_co_bo_hoc':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THỰC TRẠNG HỌC SINH VẮNG NHIỀU NGÀY / NGUY CƠ BỎ HỌC',
            phraseCategoryKey: 'quy_mo_si_so',
            body:
                '- Số học sinh có nguy cơ bỏ học / nghỉ học không phép nhiều ngày trong lớp: ...... em.\n- Nguyên nhân chủ yếu (hoàn cảnh gia đình, đi làm xa, lực học yếu, khoảng cách địa lý...): ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. BIỆN PHÁP ĐÃ VẬN ĐỘNG VÀ ĐỀ XUẤT HỖ TRỢ',
            phraseCategoryKey: 'cong_tac_chu_nhiem',
            body:
                '- Số lượt đến thăm gia đình và liên hệ phụ huynh, trưởng bản: ...... lượt; Số em đã vận động quay trở lại lớp: ...... em.\n- Đề xuất Ban Giám hiệu và địa phương tiếp tục hỗ trợ: ......',
          ),
        ];

      case 'gvcn_ban_giao_he_an_toan':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TỔNG KẾT CÔNG TÁC GIÁO DỤC ĐẠO ĐỨC VÀ AN TOÀN TRONG NĂM HỌC',
            phraseCategoryKey: 'an_toan_pccc_yte',
            body:
                '- 100% học sinh trong lớp được phổ biến kỹ năng phòng chống đuối nước, tai nạn thương tích, an toàn giao thông và không vi phạm pháp luật.\n- Xếp loại rèn luyện cả năm: Tốt: ......; Khá: ......; Đạt: ......; Chưa đạt: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CÔNG TÁC BÀN GIAO HỌC SINH VỀ SINH HOẠT HÈ TẠI ĐỊA PHƯƠNG',
            phraseCategoryKey: 'cong_tac_chu_nhiem',
            body:
                '- Đã phát đủ Phiếu sinh hoạt hè và lập danh sách bàn giao ...... học sinh về Đoàn thanh niên / chi bộ thôn, bản quản lý trong dịp hè.\n- Đề nghị địa phương và gia đình tiếp tục phối hợp quản lý, nhắc nhở học sinh tựu trường đúng lịch năm học mới.',
          ),
        ];

      // === 2 MẪU GVBM MỞ RỘNG ===
      case 'gvbm_on_tap_phu_dao':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. KẾT QUẢ PHÂN LOẠI VÀ TỔ CHỨC PHỤ ĐẠO, BỒI DƯỠNG',
            phraseCategoryKey: 'boi_duong_hsg_on_thi',
            body:
                '- Tổng số học sinh chưa đạt được lập danh sách phụ đạo: ...... em; số buổi đã tổ chức kèm cặp: ...... buổi.\n- Tổng số học sinh năng khiếu được bồi dưỡng nâng cao: ...... em.',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CHUYỂN BIẾN SAU PHỤ ĐẠO VÀ KẾ HOẠCH TIẾP THEO',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Số học sinh có tiến bộ rõ rệt đạt từ mức Đạt trở lên: ...... em; số em cần tiếp tục hỗ trợ: ...... em.\n- Giải pháp tiếp theo: ......',
          ),
        ];

      case 'gvbm_tu_danh_gia_vien_chuc':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TỰ ĐÁNH GIÁ KẾT QUẢ THỰC HIỆN CHỨC TRÁCH, NHIỆM VỤ ĐƯỢC GIAO',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '1. Tư tưởng chính trị, đạo đức, lối sống và ý thức tổ chức kỷ luật\n- Chấp hành nghiêm chủ trương của Đảng, chính sách pháp luật của Nhà nước, nội quy nhà trường và đạo đức nhà giáo.\n2. Kết quả thực hiện nhiệm vụ chuyên môn\n- Tổng số tiết đã lên Lịch báo giảng: ${snap.dashboard.lessons.length} tiết; Sổ đầu bài chưa ký còn: ${snap.dashboard.unsignedAlerts.length} tiết.\n- Thực hiện đầy đủ hồ sơ chuyên môn điện tử, tích cực đổi mới phương pháp dạy học và tham gia sinh hoạt tổ chuyên môn.',
            tables: gradeTable != null
                ? [gradeTable]
                : (lbgTable != null ? [lbgTable] : const []),
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. TỰ XẾP LOẠI CHẤT LƯỢNG VÀ PHƯƠNG HƯỚNG KHẮC PHỤC',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Hạn chế, khuyết điểm tự nhận thấy: ......\n- Tự đánh giá chuẩn nghề nghiệp giáo viên: Mức ......\n- Tự xếp loại chất lượng viên chức năm học: ...... (Hoàn thành xuất sắc / Hoàn thành tốt / Hoàn thành nhiệm vụ).',
          ),
        ];

      // 16: GVBM - Tiến độ chương trình, LBG & SĐB
      case 'gvbm_tien_do_chuong_trinh':
      default:
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. TÌNH HÌNH THỰC HIỆN CHƯƠNG TRÌNH VÀ LỊCH BÁO GIẢNG',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Tổng số tiết đã lên Lịch báo giảng trong dữ liệu đồng bộ: ${snap.dashboard.lessons.length} tiết.\n- Số tiết Sổ đầu bài chưa ký cần hoàn thiện: ${snap.dashboard.unsignedAlerts.length} tiết.\n- Cảnh báo lệch/thiếu phân phối chương trình (PPCT): ${snap.dashboard.ppctIssueCount} mục.',
            tables: lbgTable != null ? [lbgTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CAM KẾT THỰC HIỆN THỜI GIAN TỚI',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Tiếp tục bảo đảm giảng dạy đúng, đủ phân phối chương trình; cập nhật Lịch báo giảng, nộp Kế hoạch bài dạy và ký Sổ đầu bài điện tử đúng thời hạn quy định.',
          ),
        ];
    }
  }

  static String _buildKySoSummaryText(ReportAppSnapshot snap) {
    final d = snap.dashboard;
    final lines = <String>[];
    if (d.unsignedAlerts.isNotEmpty) {
      lines.add('- Sổ đầu bài chưa ký (cá nhân): còn ${d.unsignedAlerts.length} tiết cần hoàn thiện.');
    }
    if (d.kySoGvbmPendingCount > 0 ||
        d.kySoGvcnTotalCount > 0 ||
        d.kySoBghPendingCount > 0) {
      lines.add(
          '- Tiến độ ký số SĐB/Học bạ: GVBM còn ${d.kySoGvbmPendingCount} mục chờ ký; GVCN sẵn sàng ${d.kySoGvcnReadyCount}/${d.kySoGvcnTotalCount}; BGH còn ${d.kySoBghPendingCount} mục chờ phê duyệt.');
    }
    if (d.giaoAnUnsignedGvCount > 0 ||
        d.giaoAnPendingReviewCount > 0 ||
        d.giaoAnRejectedCount > 0) {
      lines.add(
          '- Quản lý Giáo án điện tử: ${d.giaoAnUnsignedGvCount} giáo án chưa ký GV, ${d.giaoAnPendingReviewCount} giáo án chờ tổ/BGH duyệt, ${d.giaoAnRejectedCount} giáo án cần chỉnh sửa.');
    }
    if (d.ppctIssueCount > 0) {
      lines.add('- Lịch báo giảng: phát hiện ${d.ppctIssueCount} mục cần rà soát phân phối chương trình.');
    }
    if (lines.isEmpty) {
      lines.add(
          '- Sổ đầu bài điện tử, Lịch báo giảng, Kế hoạch bài dạy và Học bạ số được triển khai ký số theo tiến độ kế hoạch (số liệu chi tiết: ......).');
    }
    return lines.join('\n');
  }
}
