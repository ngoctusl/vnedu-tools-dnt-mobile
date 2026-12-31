import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/report_builder_models.dart';
import 'legal_standards_service.dart';
import '../models/timetable_builder_models.dart';
import 'account_vault_service.dart';
import 'app_shared_data_store.dart';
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
  final String teacherDepartment;
  final String detectedPlaceName;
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
    this.teacherDepartment = '',
    this.detectedPlaceName = '',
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
      legalBasis: 'Luật Nhà giáo 73/2025/QH15, NĐ 90/2020/NĐ-CP, Thông tư 93/2026/TT-BGDĐT',
      autoDataSources: ['Lịch báo giảng', 'Sổ điểm giáo viên'],
    ),
    // === BỔ SUNG ĐỦ LOẠI VĂN BẢN, KẾ HOẠCH, BIÊN BẢN, TỜ TRÌNH, ĐƠN CHUẨN LUẬT ===
    ReportTemplateInfo(
      id: 'bgh_ke_hoach_giao_duc_nha_truong',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Kế hoạch Giáo dục của Nhà trường năm học',
      subtitle: 'Khung thời gian năm học, mục tiêu, chỉ tiêu, phân công nhiệm vụ và tổ chức thực hiện',
      legalBasis: 'Thông tư 15/2026/TT-BGDĐT, Công văn 5512/BGDĐT-GDTrH, Thông tư 99/2026/TT-BGDĐT',
      autoDataSources: ['Thống kê sĩ số', 'Nhân sự CBGVNV', 'PCCM & TKB'],
      defaultTitleType: 'KẾ HOẠCH',
      docTypeAbbr: 'KH',
    ),
    ReportTemplateInfo(
      id: 'bgh_to_trinh_cap_tren',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Tờ trình Đề nghị UBND xã / Sở GD&ĐT',
      subtitle: 'Trình phê duyệt kinh phí, CSVC, chế độ chính sách, nhân sự hoặc kế hoạch lớn',
      legalBasis: 'Nghị định 30/2020/NĐ-CP, Thông tư 15/2026/TT-BGDĐT (Điều 6)',
      autoDataSources: ['Thống kê sĩ số', 'Nhân sự CBGVNV'],
      defaultTitleType: 'TỜ TRÌNH',
      docTypeAbbr: 'TTr',
    ),
    ReportTemplateInfo(
      id: 'bgh_thong_bao_chi_dao',
      roleGroup: ReportRoleGroup.bgh,
      name: 'Thông báo / Triển khai nhiệm vụ, Lịch kiểm tra, Nghỉ lễ',
      subtitle: 'Thông báo lịch kiểm tra định kỳ, lịch nghỉ lễ Tết, triển khai công văn cấp trên',
      legalBasis: 'Nghị định 30/2020/NĐ-CP, Thông tư 15/2026/TT-BGDĐT',
      autoDataSources: ['Lịch báo giảng', 'Thông tin trường'],
      defaultTitleType: 'THÔNG BÁO',
      docTypeAbbr: 'TB',
    ),

    // Tổ CM (+4)
    ReportTemplateInfo(
      id: 'tcm_ke_hoach_day_hoc_mon_hoc',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Kế hoạch Dạy học & Hoạt động GD của Tổ chuyên môn (Phụ lục I, II)',
      subtitle: 'Khung kế hoạch giáo dục môn học, phân phối chương trình, thiết bị và kiểm tra định kỳ',
      legalBasis: 'Công văn 5512/BGDĐT-GDTrH, Thông tư 15/2026/TT-BGDĐT (Điều 13)',
      autoDataSources: ['PCCM & TKB', 'Lịch báo giảng'],
      defaultTitleType: 'KẾ HOẠCH',
      docTypeAbbr: 'KH',
    ),
    ReportTemplateInfo(
      id: 'tcm_bien_ban_shcm',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Biên bản Sinh hoạt chuyên môn định kỳ / Nghiên cứu bài học',
      subtitle: 'Ghi chép thành phần tham dự, kiểm điểm công tác, thảo luận chuyên đề và biểu quyết',
      legalBasis: 'Thông tư 15/2026/TT-BGDĐT (Điều 13), Công văn 5555/BGDĐT-GDTrH',
      autoDataSources: ['Lịch báo giảng', 'Hồ sơ giáo án'],
      defaultTitleType: 'BIÊN BẢN',
      docTypeAbbr: 'BB',
    ),
    ReportTemplateInfo(
      id: 'tcm_to_trinh_de_nghi_cm',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Tờ trình Đề nghị chuyên môn (Điều chỉnh PPCT / Thiết bị / Dạy thêm)',
      subtitle: 'Đề xuất BGH phê duyệt kế hoạch phụ đạo, bồi dưỡng HSG, thiết bị hoặc điều chỉnh dạy học',
      legalBasis: 'Thông tư 15/2026/TT-BGDĐT, Thông tư 29/2024/TT-BGDĐT, NĐ 30/2020/NĐ-CP',
      autoDataSources: ['Lịch báo giảng', 'Sổ điểm giáo viên'],
      defaultTitleType: 'TỜ TRÌNH',
      docTypeAbbr: 'TTr',
    ),
    ReportTemplateInfo(
      id: 'tcm_bien_ban_duyet_de_kiem_tra',
      roleGroup: ReportRoleGroup.tcm,
      name: 'Biên bản Thẩm định & Duyệt đề kiểm tra định kỳ',
      subtitle: 'Kiểm duyệt ma trận, bản đặc tả, đề kiểm tra, đáp án và thang điểm giữa/cuối kỳ',
      legalBasis: 'Thông tư 22/2021/TT-BGDĐT, Công văn 7991/BGDĐT-GDTrH',
      autoDataSources: ['Sổ điểm giáo viên'],
      defaultTitleType: 'BIÊN BẢN',
      docTypeAbbr: 'BB',
    ),

    // GVCN (+7)
    ReportTemplateInfo(
      id: 'gvcn_ke_hoach_chu_nhiem',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Kế hoạch Công tác Chủ nhiệm lớp năm học',
      subtitle: 'Đặc điểm lớp, chỉ tiêu học tập - rèn luyện, biện pháp giáo dục và lịch công tác tháng',
      legalBasis: 'Thông tư 15/2026/TT-BGDĐT, Thông tư 22/2021/TT-BGDĐT, Thông tư 19/2025/TT-BGDĐT',
      autoDataSources: ['Điểm danh chuyên cần', 'Sơ kết lớp CN'],
      defaultTitleType: 'KẾ HOẠCH',
      docTypeAbbr: 'KH',
    ),
    ReportTemplateInfo(
      id: 'gvcn_bien_ban_hop_phu_huynh',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Biên bản Họp Cha mẹ học sinh (Đầu năm / HK I / Cuối năm)',
      subtitle: 'Thành phần tham dự, báo cáo tình hình lớp, ý kiến đóng góp và thống nhất phối hợp',
      legalBasis: 'Thông tư 55/2011/TT-BGDĐT, Thông tư 15/2026/TT-BGDĐT',
      autoDataSources: ['Điểm danh chuyên cần', 'Sơ kết lớp CN'],
      defaultTitleType: 'BIÊN BẢN',
      docTypeAbbr: 'BB',
    ),
    ReportTemplateInfo(
      id: 'gvcn_bien_ban_xu_ly_vi_pham_hs',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Biên bản Làm việc / Xử lý vi phạm & Giáo dục học sinh (TT 19/2025)',
      subtitle: 'Xác định mức độ vi phạm, biện pháp giáo dục không bạo lực và cam kết phối hợp gia đình',
      legalBasis: 'Thông tư 19/2025/TT-BGDĐT (hiệu lực 31/10/2025), Thông tư 15/2026/TT-BGDĐT',
      autoDataSources: ['Điểm danh chuyên cần'],
      defaultTitleType: 'BIÊN BẢN',
      docTypeAbbr: 'BB',
    ),
    ReportTemplateInfo(
      id: 'gvcn_de_nghi_khen_thuong_hs',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Tờ trình Đề nghị Khen thưởng học sinh (TT 19/2025 & TT 22/2021)',
      subtitle: 'Danh sách đề nghị khen thưởng HS Xuất sắc, HS Giỏi, Thư khen và tuyên dương đột xuất',
      legalBasis: 'Thông tư 19/2025/TT-BGDĐT, Thông tư 22/2021/TT-BGDĐT, Luật Thi đua khen thưởng 05/2022',
      autoDataSources: ['Sơ kết lớp CN'],
      defaultTitleType: 'TỜ TRÌNH',
      docTypeAbbr: 'TTr',
    ),
    ReportTemplateInfo(
      id: 'gvcn_giay_moi_phu_huynh',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Giấy mời Cha mẹ học sinh (Họp lớp / Trao đổi phối hợp)',
      subtitle: 'Mời phụ huynh dự họp sơ kết, tổng kết hoặc trao đổi riêng về học tập, rèn luyện',
      legalBasis: 'Nghị định 30/2020/NĐ-CP, Thông tư 15/2026/TT-BGDĐT',
      autoDataSources: ['Sơ kết lớp CN'],
      defaultTitleType: 'GIẤY MỜI',
      docTypeAbbr: 'GM',
    ),
    ReportTemplateInfo(
      id: 'gvcn_ban_cam_ket_ph_hs',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Bản cam kết phối hợp Gia đình – Nhà trường (ATGT, PCCC, BLHĐ)',
      subtitle: 'Cam kết thực hiện nội quy, ATGT, phòng chống ma túy, thuốc lá điện tử, đuối nước và BLHĐ',
      legalBasis: 'Thông tư 15/2026/TT-BGDĐT, Thông tư 19/2025/TT-BGDĐT, Luật Trẻ em',
      autoDataSources: ['Sơ kết lớp CN'],
      defaultTitleType: 'BẢN CAM KẾT',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvcn_ho_so_xet_mien_giam_ho_tro',
      roleGroup: ReportRoleGroup.gvcn,
      name: 'Tờ trình Rà soát & Đề nghị xét miễn giảm học phí, Hỗ trợ bán trú',
      subtitle: 'Danh sách học sinh thuộc diện DTTS, hộ nghèo, khuyết tật hưởng chế độ NĐ 66/2025 & NĐ 81/2021',
      legalBasis: 'Nghị định 66/2025/NĐ-CP, Nghị định 81/2021/NĐ-CP (sửa đổi NĐ 97/2023/NĐ-CP)',
      autoDataSources: ['Thống kê sĩ số', 'Sơ kết lớp CN'],
      defaultTitleType: 'TỜ TRÌNH',
      docTypeAbbr: 'TTr',
    ),

    // GVBM (+10)
    ReportTemplateInfo(
      id: 'gvbm_ke_hoach_giao_duc_ca_nhan',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Kế hoạch Giáo dục của Giáo viên năm học (Phụ lục III – CV 5512)',
      subtitle: 'Phân phối bài học, thời lượng, thiết bị dạy học và địa điểm tổ chức theo từng khối lớp',
      legalBasis: 'Công văn 5512/BGDĐT-GDTrH, Thông tư 15/2026/TT-BGDĐT',
      autoDataSources: ['Lịch báo giảng', 'PCCM & TKB'],
      defaultTitleType: 'KẾ HOẠCH',
      docTypeAbbr: 'KH',
    ),
    ReportTemplateInfo(
      id: 'gvbm_ke_hoach_boi_duong_thuong_xuyen',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Kế hoạch Tự học & Bồi dưỡng thường xuyên (BDTX 120 tiết)',
      subtitle: 'Kế hoạch học tập Chương trình 1, Chương trình 2 và mô-đun tự chọn Chương trình 3',
      legalBasis: 'Thông tư 17/2019/TT-BGDĐT, Thông tư 19/2019/TT-BGDĐT, Thông tư 93/2026/TT-BGDĐT',
      autoDataSources: ['Thông tin giáo viên'],
      defaultTitleType: 'KẾ HOẠCH',
      docTypeAbbr: 'KH',
    ),
    ReportTemplateInfo(
      id: 'gvbm_phieu_du_gio_danh_gia',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Phiếu Dự giờ & Đánh giá tiết dạy (12 tiêu chí CV 5555/5512)',
      subtitle: 'Ghi chép tiến trình bài dạy, nhận xét ưu điểm, tồn tại và xếp loại giờ dạy',
      legalBasis: 'Công văn 5555/BGDĐT-GDTrH, Công văn 5512/BGDĐT-GDTrH',
      autoDataSources: ['Lịch báo giảng'],
      defaultTitleType: 'PHIẾU DỰ GIỜ',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvbm_ban_cam_ket_day_them_tt29',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Bản cam kết & Báo cáo về Dạy thêm, Học thêm (TT 29/2024)',
      subtitle: 'Cam kết chấp hành Thông tư 29/2024/TT-BGDĐT và báo cáo (nếu tham gia dạy thêm ngoài trường)',
      legalBasis: 'Thông tư 29/2024/TT-BGDĐT (hiệu lực 14/02/2025), Luật Nhà giáo 73/2025/QH15',
      autoDataSources: ['Thông tin giáo viên'],
      defaultTitleType: 'BẢN CAM KẾT',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvbm_bao_cao_sang_kien_kinh_nghiem',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Báo cáo Sáng kiến kinh nghiệm / Biện pháp nâng cao chất lượng',
      subtitle: 'Đặt vấn đề, thực trạng, giải pháp mới, hiệu quả áp dụng và khả năng nhân rộng',
      legalBasis: 'Nghị định 13/2012/NĐ-CP, Luật Thi đua khen thưởng 05/2022/QH15',
      autoDataSources: ['Sổ điểm giáo viên', 'Lịch báo giảng'],
      defaultTitleType: 'BÁO CÁO SÁNG KIẾN',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvbm_don_xin_nghi_phep',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Đơn xin Nghỉ phép / Nghỉ việc riêng / Nghỉ ốm',
      subtitle: 'Trình bày lý do, thời gian nghỉ và phương án bàn giao lớp, bố trí dạy thay/dạy bù',
      legalBasis: 'Bộ luật Lao động 45/2019/QH14, Thông tư 99/2026/TT-BGDĐT, Thông tư 15/2026/TT-BGDĐT',
      autoDataSources: ['Thông tin giáo viên', 'Lịch báo giảng'],
      defaultTitleType: 'ĐƠN XIN NGHỈ PHÉP',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvbm_don_xin_day_thay_doi_tiet',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Giấy đề nghị Dạy thay / Dạy bù / Đổi tiết giảng dạy',
      subtitle: 'Thống nhất lịch đổi tiết, dạy thay có xác nhận của hai giáo viên, Tổ trưởng và BGH',
      legalBasis: 'Thông tư 99/2026/TT-BGDĐT, Thông tư 15/2026/TT-BGDĐT',
      autoDataSources: ['Lịch báo giảng'],
      defaultTitleType: 'GIẤY ĐỀ NGHỊ',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvbm_ban_kiem_diem_dang_vien',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Bản tự kiểm điểm, Đánh giá, Xếp loại cuối năm (Viên chức / Đảng viên)',
      subtitle: 'Kiểm điểm phẩm chất chính trị, đạo đức, thực hiện chức trách, hạn chế và tự xếp loại',
      legalBasis: 'NĐ 90/2020/NĐ-CP (sửa đổi NĐ 48/2023), Quy định 227-QĐ/TW & HD 17-HD/BTCTW (2026)',
      autoDataSources: ['Lịch báo giảng', 'Sổ điểm giáo viên'],
      defaultTitleType: 'BẢN KIỂM ĐIỂM CÁ NHÂN',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvbm_phieu_tu_danh_gia_chuan_nn',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Phiếu Tự đánh giá theo Chuẩn nghề nghiệp giáo viên',
      subtitle: 'Tự chấm 05 tiêu chuẩn, 15 tiêu chí kèm minh chứng cụ thể và xếp loại chung',
      legalBasis: 'Thông tư 20/2018/TT-BGDĐT, Thông tư 93/2026/TT-BGDĐT, Luật Nhà giáo 73/2025/QH15',
      autoDataSources: ['Lịch báo giảng', 'Sổ điểm giáo viên'],
      defaultTitleType: 'PHIẾU TỰ ĐÁNH GIÁ',
      docTypeAbbr: '',
    ),
    ReportTemplateInfo(
      id: 'gvbm_de_nghi_thanh_toan_day_them_gio',
      roleGroup: ReportRoleGroup.gvbm,
      name: 'Giấy đề nghị & Bảng kê Thanh toán tiền Dạy thêm giờ',
      subtitle: 'Tổng hợp số tiết thực dạy, định mức, giảm trừ kiêm nhiệm và số tiết vượt định mức (<=200t)',
      legalBasis: 'Thông tư 21/2025/TT-BGDĐT, Thông tư 99/2026/TT-BGDĐT, Nghị định 161/2026/NĐ-CP',
      autoDataSources: ['Lịch báo giảng', 'Tính lương & Dạy thêm giờ'],
      defaultTitleType: 'GIẤY ĐỀ NGHỊ',
      docTypeAbbr: '',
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
                  name: (e['fullName'] ?? e['name'] ?? e['hoTen'] ?? '').toString().trim(),
                  position:
                      (e['roleDisplay'] ?? e['position'] ?? e['chucVu'] ?? 'Giáo viên').toString().trim(),
                  department: (e['departmentName'] ?? e['department'] ?? e['toChuyenMon'] ?? '').toString().trim(),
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
              if (total <= 0) continue;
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

    // 4. Đồng bộ ưu tiên từ Kho dữ liệu chung (AppSharedDataStore)
    await AppSharedDataStore.instance.loadPrefs();
    final sharedStore = AppSharedDataStore.instance;
    if (sharedStore.effectiveSchoolName.isNotEmpty) {
      schoolName = sharedStore.effectiveSchoolName;
    }
    String teacherName = sharedStore.effectiveTeacherName.isNotEmpty
        ? sharedStore.effectiveTeacherName
        : dashboard.teacherName.trim();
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
    final schoolYear = sharedStore.namHoc.trim().isNotEmpty
        ? sharedStore.namHoc.trim()
        : (dashboard.schoolYear.trim().isNotEmpty ? dashboard.schoolYear.trim() : defaultYear);
    final hocKy = sharedStore.hocKyLabel;

    final rawSchool = schoolName;
    final cleanSchool = _cleanSchoolName(rawSchool);
    final detectedPlace = sharedStore.placeName.trim().isNotEmpty
        ? sharedStore.placeName.trim()
        : _extractPlaceFromSchoolName(rawSchool);
    final resolvedDept = _resolveTeacherDepartment(
      teacherName: teacherName,
      salaryStaff: salaryStaff,
      latestTkb: latestTkb,
    );
    final teacherDepartment = sharedStore.effectiveDepartment.isNotEmpty
        ? sharedStore.effectiveDepartment
        : resolvedDept;

    return ReportAppSnapshot(
      schoolName: cleanSchool,
      teacherName: teacherName,
      teacherDepartment: teacherDepartment,
      detectedPlaceName: detectedPlace,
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

  static String _normVnSimple(String s) {
    final lower = s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    const src =
        'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
    const dst =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
    final sb = StringBuffer();
    for (int i = 0; i < lower.length; i++) {
      final idx = src.indexOf(lower[i]);
      sb.write(idx >= 0 ? dst[idx] : lower[i]);
    }
    return sb.toString();
  }

  /// Rút gọn tên trường bỏ phần hậu tố tỉnh/huyện từ vnEdu (VD: "TRƯỜNG THCS MƯỜNG BÁM - SƠN LA" -> "TRƯỜNG THCS MƯỜNG BÁM")
  static String _cleanSchoolName(String raw) {
    var s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isEmpty) return '';
    // Bỏ phần sau dấu " - " hoặc " – " hoặc " (" nếu là tên tỉnh/huyện
    s = s.replaceFirst(RegExp(r'\s*[-–—]\s*[^-–—]+$'), '').trim();
    s = s.replaceFirst(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();
    return s;
  }

  /// Tự tách tên địa danh từ tên trường (VD: "Trường THCS Mường Bám - Sơn La" -> "Mường Bám")
  static String _extractPlaceFromSchoolName(String raw) {
    final clean = _cleanSchoolName(raw);
    if (clean.isEmpty) return '';
    final m = RegExp(
      r'(?:trường\s+)?(?:ptdtbt\s+)?(?:ptdtnt\s+)?(?:tiểu\s+học\s+và\s+thcs|th\s*&\s*thcs|thcs\s*&\s*thpt|thcs|thpt|tiểu\s+học|mầm\s+non)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (m != null) {
      final p = (m.group(1) ?? '').trim();
      if (p.isNotEmpty && p.length <= 36) return p;
    }
    return '';
  }

  /// Tự tìm Tổ chuyên môn của giáo viên đang đăng nhập từ cache Lương/Nhân sự hoặc TKB/PCCM
  static String _resolveTeacherDepartment({
    required String teacherName,
    required List<SalaryStaffSummaryItem> salaryStaff,
    required SavedTimetableBatch? latestTkb,
  }) {
    final targetNorm = _normVnSimple(teacherName);
    if (targetNorm.isNotEmpty) {
      for (final st in salaryStaff) {
        if (st.department.trim().isEmpty) continue;
        final n = _normVnSimple(st.name);
        if (n == targetNorm || (n.isNotEmpty && (n.contains(targetNorm) || targetNorm.contains(n)))) {
          return st.department.trim();
        }
      }
      if (latestTkb != null) {
        for (final t in latestTkb.teachers) {
          if (t.department.trim().isEmpty) continue;
          final n = _normVnSimple(t.name);
          if (n == targetNorm || (n.isNotEmpty && (n.contains(targetNorm) || targetNorm.contains(n)))) {
            return t.department.trim();
          }
        }
      }
    }
    // Fallback: nếu chỉ có 1 tổ duy nhất trong danh sách hoặc lấy tổ đầu tiên khác rỗng
    for (final st in salaryStaff) {
      if (st.department.trim().isNotEmpty) return st.department.trim();
    }
    if (latestTkb != null) {
      for (final t in latestTkb.teachers) {
        if (t.department.trim().isNotEmpty) return t.department.trim();
      }
    }
    return '';
  }

  /// Chuẩn hóa dòng 2 tiêu đề Tổ (luôn gọn 1 dòng: "TỔ KHOA HỌC TỰ NHIÊN", không lặp "TỔ TỔ")
  static String _formatDepartmentHeader(String rawDept) {
    final d = rawDept.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (d.isEmpty) return 'TỔ CHUYÊN MÔN';
    final upper = d.toUpperCase();
    if (upper.startsWith('TỔ ') || upper.startsWith('TO ')) {
      return upper;
    }
    return 'TỔ $upper';
  }

  /// Sinh hoàn chỉnh một bản nháp Báo cáo chuẩn Nghị định 30/2020/NĐ-CP cho mẫu bất kỳ
  static SavedReportDraft generateDraft({
    required ReportTemplateInfo template,
    required ReportAppSnapshot snap,
    required ReportHeaderConfig baseHeader,
  }) {
    final now = DateTime.now();
    final cleanBaseSchool = _cleanSchoolName(baseHeader.issuingOrg);
    final schoolNameUpper = snap.schoolName.isNotEmpty
        ? _cleanSchoolName(snap.schoolName).toUpperCase()
        : (cleanBaseSchool.isNotEmpty ? cleanBaseSchool.toUpperCase() : baseHeader.issuingOrg.toUpperCase());
    final deptHeaderUpper = _formatDepartmentHeader(snap.teacherDepartment);
    final deptDisplay = snap.teacherDepartment.trim().isNotEmpty
        ? (snap.teacherDepartment.trim().toLowerCase().startsWith('tổ ')
            ? snap.teacherDepartment.trim()
            : 'Tổ ${snap.teacherDepartment.trim()}')
        : 'Tổ chuyên môn';
    final teacherName = snap.teacherName.isNotEmpty
        ? snap.teacherName
        : baseHeader.signerName;
    final resolvedPlace = (baseHeader.placeName.trim().isEmpty ||
            baseHeader.placeName.trim() == '...') &&
        snap.detectedPlaceName.isNotEmpty
        ? snap.detectedPlaceName
        : baseHeader.placeName;

    // Thiết lập tiêu đề 2 dòng gọn (Tên trường + Tên tổ tự lấy từ app)
    String governing = schoolNameUpper;
    String issuing = deptHeaderUpper;
    String abbr = baseHeader.orgAbbr;
    String signerRole = baseHeader.signerAuthority;
    List<String> kinhGui = List<String>.from(baseHeader.kinhGui);
    List<String> noiNhan = List<String>.from(baseHeader.noiNhan);

    switch (template.roleGroup) {
      case ReportRoleGroup.bgh:
        governing = schoolNameUpper;
        issuing = snap.teacherDepartment.trim().isNotEmpty
            ? deptHeaderUpper
            : 'BAN GIÁM HIỆU';
        signerRole = 'HIỆU TRƯỞNG';
        kinhGui = baseHeader.schoolLevel == 'THPT'
            ? ['Sở Giáo dục và Đào tạo ...']
            : ['Ủy ban nhân dân xã ... (qua Phòng Văn hóa - Xã hội)'];
        noiNhan = ['Như trên', 'Lưu: VT, CM'];
        break;
      case ReportRoleGroup.tcm:
        governing = schoolNameUpper;
        issuing = deptHeaderUpper;
        abbr = 'TCM';
        signerRole = 'TỔ TRƯỞNG CHUYÊN MÔN';
        kinhGui = ['Ban Giám hiệu $schoolNameUpper'];
        noiNhan = ['Ban Giám hiệu (để báo cáo)', 'Lưu: Hồ sơ TCM'];
        break;
      case ReportRoleGroup.gvcn:
        governing = schoolNameUpper;
        issuing = deptHeaderUpper;
        abbr = 'GVCN';
        signerRole = 'GIÁO VIÊN CHỦ NHIỆM';
        kinhGui = ['Ban Giám hiệu $schoolNameUpper'];
        noiNhan = ['Ban Giám hiệu', 'Lưu: Hồ sơ chủ nhiệm'];
        break;
      case ReportRoleGroup.gvbm:
        governing = schoolNameUpper;
        issuing = deptHeaderUpper;
        abbr = 'GVBM';
        signerRole = 'GIÁO VIÊN BỘ MÔN';
        kinhGui = ['Ban Giám hiệu $schoolNameUpper', deptDisplay];
        noiNhan = ['Như trên', 'Lưu: Cá nhân'];
        break;
    }

    final extract = _buildExtractTitle(template, snap);
    final header = baseHeader.copyWith(
      governingOrg: governing,
      issuingOrg: issuing,
      orgAbbr: abbr,
      placeName: resolvedPlace,
      reportDate: now,
      schoolYear: snap.schoolYear,
      periodLabel: snap.hocKy,
      titleType: template.defaultTitleType,
      docTypeAbbr: template.docTypeAbbr,
      extractTitle: extract,
      kinhGui: kinhGui,
      signerAuthority: signerRole,
      signerName: teacherName,
      noiNhan: noiNhan,
    );

    final legalSvc = LegalStandardsService.instance;
    final opening = legalSvc.normalizeLegalCitations(_buildOpening(template, snap));
    final sections = _buildSections(template, snap).map((s) {
      return s.copyWith(body: legalSvc.normalizeLegalCitations(s.body));
    }).toList();
    final closing = legalSvc.normalizeLegalCitations(_buildClosing(template, snap));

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

  static String _buildClosing(
      ReportTemplateInfo template, ReportAppSnapshot snap) {
    final t = template.defaultTitleType.toUpperCase();
    if (t.contains('KẾ HOẠCH')) {
      return 'Trên đây là ${template.name} năm học ${snap.schoolYear}. Đề nghị các bộ phận, cá nhân có liên quan nghiêm túc triển khai thực hiện; trong quá trình thực hiện nếu có vướng mắc kịp thời báo cáo để xem xét điều chỉnh./.';
    }
    if (t.contains('TỜ TRÌNH')) {
      return 'Kính trình cấp có thẩm quyền xem xét, phê duyệt để đơn vị/lớp kịp thời triển khai thực hiện theo đúng quy định./.';
    }
    if (t.contains('BIÊN BẢN')) {
      return 'Biên bản kết thúc vào hồi ... giờ ... phút cùng ngày, đã được thông qua trước toàn thể thành viên tham dự, nhất trí 100% và cùng ký tên xác nhận./.';
    }
    if (t.contains('ĐƠN') || t.contains('GIẤY ĐỀ NGHỊ')) {
      return 'Tôi xin cam đoan thực hiện đúng nội dung đã đề nghị và bảo đảm tiến độ chương trình giảng dạy. Kính mong Ban Giám hiệu xem xét, giải quyết. Tôi xin trân trọng cảm ơn./.';
    }
    if (t.contains('CAM KẾT')) {
      return 'Tôi/Chúng tôi xin cam kết thực hiện nghiêm túc toàn bộ các nội dung nêu trên; nếu vi phạm xin chịu hoàn toàn trách nhiệm trước nhà trường và quy định của pháp luật./.';
    }
    if (t.contains('GIẤY MỜI')) {
      return 'Sự hiện diện của Quý phụ huynh góp phần quan trọng vào kết quả học tập và rèn luyện của các em học sinh. Rất mong Quý phụ huynh sắp xếp thời gian tham dự đầy đủ, đúng giờ. Trân trọng kính mời./.';
    }
    if (t.contains('THÔNG BÁO')) {
      return 'Đề nghị toàn thể cán bộ, giáo viên, nhân viên và học sinh nghiêm túc triển khai thực hiện nội dung Thông báo này./.';
    }
    if (t.contains('KIỂM ĐIỂM') || t.contains('PHIẾU')) {
      return 'Tôi xin hoàn toàn chịu trách nhiệm về tính trung thực của các nội dung tự kiểm điểm, đánh giá nêu trên. Kính đề nghị Tổ chuyên môn và Ban Giám hiệu xem xét, nhận xét, xếp loại./.';
    }
    return template.roleGroup == ReportRoleGroup.bgh
        ? 'Trên đây là nội dung báo cáo của nhà trường. Kính trình cấp có thẩm quyền xem xét, tổng hợp và tiếp tục quan tâm chỉ đạo để nhà trường hoàn thành thắng lợi nhiệm vụ năm học ${snap.schoolYear}./.'
        : 'Trên đây là nội dung báo cáo kết quả thực hiện nhiệm vụ. Kính trình Ban Giám hiệu xem xét, cho ý kiến chỉ đạo./.';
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
      case 'bgh_ke_hoach_giao_duc_nha_truong':
        return 'Thực hiện nhiệm vụ giáo dục năm học $sy';
      case 'bgh_to_trinh_cap_tren':
        return 'Về việc đề nghị phê duyệt ...... năm học $sy';
      case 'bgh_thong_bao_chi_dao':
        return 'Về việc triển khai ...... ($hk năm học $sy)';
      case 'tcm_ke_hoach_day_hoc_mon_hoc':
        return 'Dạy học các môn học và tổ chức hoạt động giáo dục Tổ chuyên môn năm học $sy';
      case 'tcm_bien_ban_shcm':
        return 'Sinh hoạt chuyên môn định kỳ / Nghiên cứu bài học tháng ${now.month}/${now.year}';
      case 'tcm_to_trinh_de_nghi_cm':
        return 'Về việc đề nghị phê duyệt ...... của Tổ chuyên môn ($hk năm học $sy)';
      case 'tcm_bien_ban_duyet_de_kiem_tra':
        return 'Thẩm định và duyệt đề kiểm tra định kỳ $hk năm học $sy';
      case 'gvcn_ke_hoach_chu_nhiem':
        return 'Công tác chủ nhiệm lớp năm học $sy';
      case 'gvcn_bien_ban_hop_phu_huynh':
        return 'Họp Cha mẹ học sinh $hk năm học $sy';
      case 'gvcn_bien_ban_xu_ly_vi_pham_hs':
        return 'Làm việc và phối hợp giáo dục học sinh vi phạm nội quy (theo Thông tư 19/2025/TT-BGDĐT)';
      case 'gvcn_de_nghi_khen_thuong_hs':
        return 'Về việc đề nghị khen thưởng học sinh $hk năm học $sy';
      case 'gvcn_giay_moi_phu_huynh':
        return 'Dự họp Cha mẹ học sinh / Trao đổi phối hợp giáo dục $hk năm học $sy';
      case 'gvcn_ban_cam_ket_ph_hs':
        return 'Phối hợp quản lý, giáo dục học sinh thực hiện ATGT, PCCC và phòng chống BLHĐ năm học $sy';
      case 'gvcn_ho_so_xet_mien_giam_ho_tro':
        return 'Về việc đề nghị xét miễn giảm học phí và hỗ trợ chi phí học tập, bán trú năm học $sy';
      case 'gvbm_ke_hoach_giao_duc_ca_nhan':
        return 'Giáo dục của giáo viên môn ...... năm học $sy (Phụ lục III – CV 5512)';
      case 'gvbm_ke_hoach_boi_duong_thuong_xuyen':
        return 'Tự học và Bồi dưỡng thường xuyên cá nhân năm học $sy (120 tiết)';
      case 'gvbm_phieu_du_gio_danh_gia':
        return 'Dự giờ và đánh giá giờ dạy môn ...... lớp ...... (theo Công văn 5555/5512)';
      case 'gvbm_ban_cam_ket_day_them_tt29':
        return 'Thực hiện quy định về dạy thêm, học thêm theo Thông tư 29/2024/TT-BGDĐT năm học $sy';
      case 'gvbm_bao_cao_sang_kien_kinh_nghiem':
        return 'Một số biện pháp nâng cao chất lượng dạy học môn ...... năm học $sy';
      case 'gvbm_don_xin_nghi_phep':
        return 'Xin nghỉ phép / nghỉ việc riêng (từ ngày .../.../${now.year} đến ngày .../.../${now.year})';
      case 'gvbm_don_xin_day_thay_doi_tiet':
        return 'Về việc đề nghị bố trí dạy thay / đổi tiết giảng dạy tuần ......';
      case 'gvbm_ban_kiem_diem_dang_vien':
        return 'Tự kiểm điểm, đánh giá, xếp loại chất lượng viên chức / đảng viên năm ${now.year}';
      case 'gvbm_phieu_tu_danh_gia_chuan_nn':
        return 'Tự đánh giá theo Chuẩn nghề nghiệp giáo viên cơ sở giáo dục phổ thông năm học $sy';
      case 'gvbm_de_nghi_thanh_toan_day_them_gio':
        return 'Về việc đề nghị thanh toán tiền lương dạy thêm giờ năm học $sy (theo TT 21/2025/TT-BGDĐT)';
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

      // === 24 MẪU VĂN BẢN, KẾ HOẠCH, BIÊN BẢN, TỜ TRÌNH, ĐƠN CHUẨN LUẬT ===
      case 'bgh_ke_hoach_giao_duc_nha_truong':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CĂN CỨ XÂY DỰNG KẾ HOẠCH VÀ ĐẶC ĐIỂM TÌNH HÌNH',
            phraseCategoryKey: 'mo_dau_can_cu',
            body:
                '- Căn cứ Thông tư 15/2026/TT-BGDĐT ngày 24/3/2026 của Bộ GD&ĐT ban hành Điều lệ trường phổ thông; Thông tư 99/2026/TT-BGDĐT quy định chế độ làm việc của giáo viên; Công văn 5512/BGDĐT-GDTrH về xây dựng kế hoạch giáo dục nhà trường.\n- $hsSummary\n- $staffSummary',
            tables: [
              if (enrollTable != null) enrollTable,
              if (staffTable != null) staffTable,
            ],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. MỤC TIÊU, CHỈ TIÊU VÀ KHUNG THỜI GIAN NĂM HỌC',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Duy trì sĩ số đạt từ ......% trở lên; tỷ lệ chuyên cần bình quân đạt ......%.\n- Chất lượng giáo dục đại trà: Rèn luyện Tốt/Khá đạt ......%; Học tập từ Đạt trở lên đạt ......%.\n- Khung thời gian năm học: Học kỳ I gồm 18 tuần thực học; Học kỳ II gồm 17 tuần thực học (tổng 35 tuần).',
          ),
          ReportSectionDraft(
            id: 'sec_3',
            heading: 'III. NHIỆM VỤ TRỌNG TÂM, GIẢI PHÁP VÀ TỔ CHỨC THỰC HIỆN',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Phân công chuyên môn hợp lý đúng định mức Thông tư 99/2026/TT-BGDĐT; đẩy mạnh chuyển đổi số, ký số hồ sơ điện tử và kiểm tra nội bộ định kỳ.\n- Ban Giám hiệu chỉ đạo chung; Tổ chuyên môn cụ thể hóa thành kế hoạch dạy học; GVCN và GVBM xây dựng kế hoạch cá nhân thực hiện nghiêm túc.',
          ),
        ];

      case 'bgh_to_trinh_cap_tren':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CĂN CỨ PHÁP LÝ VÀ SỰ CẦN THIẾT',
            phraseCategoryKey: 'mo_dau_can_cu',
            body:
                '- Căn cứ Thông tư 15/2026/TT-BGDĐT của Bộ GD&ĐT; Nghị định 30/2020/NĐ-CP của Chính phủ và tình hình thực tế của nhà trường năm học ${snap.schoolYear}.\n- $hsSummary\n- $staffSummary\n- Lý do, sự cần thiết trình cấp trên xem xét: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG ĐỀ NGHỊ PHÊ DUYỆT VÀ DỰ KIẾN KINH PHÍ / PHƯƠNG ÁN',
            phraseCategoryKey: 'csvc_tai_chinh_xhh',
            body:
                '- Nội dung đề nghị cụ thể: ......\n- Quy mô, số lượng, hạng mục: ......\n- Dự kiến tổng kinh phí / nguồn kinh phí (nếu có): ...... đồng.\n- Thời gian dự kiến thực hiện: từ ...... đến ......',
          ),
        ];

      case 'bgh_thong_bao_chi_dao':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. NỘI DUNG THÔNG BÁO',
            phraseCategoryKey: 'mo_dau_can_cu',
            body:
                '- Căn cứ kế hoạch năm học ${snap.schoolYear} và công văn chỉ đạo của cấp trên, Ban Giám hiệu thông báo tới toàn thể cán bộ, giáo viên, nhân viên và học sinh nội dung sau:\n- Thời gian thực hiện: ......\n- Địa điểm / Phạm vi áp dụng: ......\n- Nội dung cụ thể: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. PHÂN CÔNG TỔ CHỨC THỰC HIỆN',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Tổ trưởng chuyên môn, giáo viên chủ nhiệm phổ biến đầy đủ nội dung thông báo tới giáo viên, học sinh và cha mẹ học sinh.\n- Bộ phận Văn phòng, Bảo vệ bảo đảm điều kiện cơ sở vật chất, trực trường an toàn theo lịch phân công.',
          ),
        ];

      case 'tcm_ke_hoach_day_hoc_mon_hoc':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. ĐẶC ĐIỂM TÌNH HÌNH TỔ CHUYÊN MÔN (PHỤ LỤC I – CV 5512)',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Tổng số giáo viên trong tổ: ...... đồng chí (đạt chuẩn: ......; trên chuẩn: ......).\n- Tình hình thiết bị dạy học, phòng học bộ môn, học liệu số phục vụ giảng dạy: ......\n- Tổng số tiết đã phân bổ trên Lịch báo giảng đồng bộ: ${snap.dashboard.lessons.length} tiết.',
            tables: lbgTable != null ? [lbgTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾ HOẠCH DẠY HỌC, KIỂM TRA ĐÁNH GIÁ VÀ HOẠT ĐỘNG GIÁO DỤC (PHỤ LỤC I & II)',
            phraseCategoryKey: 'boi_duong_hsg_on_thi',
            body:
                '- Thực hiện nghiêm túc khung phân phối chương trình 35 tuần (HK I: 18 tuần, HK II: 17 tuần).\n- Kiểm tra định kỳ (Giữa kỳ, Cuối kỳ) thực hiện theo Thông tư 22/2021/TT-BGDĐT; có ma trận, bản đặc tả và duyệt đề thống nhất trong tổ.\n- Tổ chức chuyên đề, STEM/STEAM, trải nghiệm và bồi dưỡng HSG, phụ đạo HS chưa đạt đúng quy định Thông tư 29/2024/TT-BGDĐT.',
          ),
        ];

      case 'tcm_bien_ban_shcm':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THỜI GIAN, ĐỊA ĐIỂM VÀ THÀNH PHẦN THAM DỰ',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Thời gian: ...... giờ ...... phút, ngày ...... tháng ...... năm ...... .\n- Địa điểm: Phòng họp Tổ chuyên môn ...... .\n- Chủ trì: ...... (Tổ trưởng); Thư ký: ...... .\n- Thành phần: Có mặt ....../...... đồng chí; Vắng mặt: ...... (có lý do: ......; không lý do: ......).',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG SINH HOẠT VÀ THẢO LUẬN',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '1. Đánh giá công tác chuyên môn thời gian qua:\n- Tiến độ chương trình, hồ sơ điện tử, ký số SĐB/Giáo án: ${_buildKySoSummaryText(snap)}\n2. Thảo luận chuyên đề / Nghiên cứu bài học / Dự giờ rút kinh nghiệm:\n- Ý kiến đóng góp của các thành viên: ......\n3. Kế hoạch công tác tuần/tháng tới và biểu quyết thống nhất:\n- Tỷ lệ biểu quyết nhất trí: ....../...... (100%).',
          ),
        ];

      case 'tcm_to_trinh_de_nghi_cm':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CĂN CỨ VÀ LÝ DO ĐỀ NGHỊ',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Căn cứ Thông tư 15/2026/TT-BGDĐT, Thông tư 29/2024/TT-BGDĐT và Kế hoạch giáo dục của nhà trường năm học ${snap.schoolYear}.\n- Xuất phát từ tình hình thực tế giảng dạy của Tổ chuyên môn: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG ĐỀ XUẤT BAN GIÁM HIỆU PHÊ DUYỆT',
            phraseCategoryKey: 'phuong_huong_nhiem_vu',
            body:
                '- Nội dung đề nghị (điều chỉnh phân phối chương trình / bổ sung thiết bị / tổ chức phụ đạo không thu tiền / hội giảng): ......\n- Thời gian, đối tượng và giáo viên phụ trách: ......\n- Cam kết bảo đảm chất lượng và đúng quy định hiện hành.',
          ),
        ];

      case 'tcm_bien_ban_duyet_de_kiem_tra':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÀNH PHẦN THẨM ĐỊNH ĐỀ KIỂM TRA',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Thời gian: ...... giờ ...... phút, ngày ...... tháng ...... năm ...... .\n- Thành phần: Tổ trưởng chuyên môn, nhóm trưởng bộ môn và các giáo viên giảng dạy khối ...... .\n- Môn kiểm tra: ...... ; Khối lớp: ...... ; Kỳ kiểm tra: ${snap.hocKy} năm học ${snap.schoolYear}.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT QUẢ THẨM ĐỊNH VÀ KẾT LUẬN',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Tính chuẩn xác khoa học, bám sát yêu cầu cần đạt của Chương trình GDPT 2018 và Thông tư 22/2021/TT-BGDĐT: Đạt / Cần chỉnh sửa.\n- Tỷ lệ mức độ nhận thức (Nhận biết – Thông hiểu – Vận dụng) trong ma trận và bản đặc tả: ......\n- Độ chính xác của đáp án, hướng dẫn chấm và biểu điểm: ......\n- Kết luận: Thống nhất phê duyệt đề chính thức và đề dự phòng, thực hiện bảo mật tuyệt đối theo quy chế.',
          ),
        ];

      case 'gvcn_ke_hoach_chu_nhiem':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. ĐẶC ĐIỂM TÌNH HÌNH LỚP CHỦ NHIỆM',
            phraseCategoryKey: 'chu_nhiem_nen_nep',
            body:
                '- Lớp chủ nhiệm: ${snap.dashboard.soKetLopName.isNotEmpty ? snap.dashboard.soKetLopName : '......'} ; Năm học: ${snap.schoolYear}.\n- Tổng số học sinh: ${snap.totalStudents > 0 ? '${snap.totalStudents} em' : '......'} (Nữ: ......; Dân tộc thiểu số: ......; Hộ nghèo/Cận nghèo: ......; Học sinh bán trú: ......).\n- Thuận lợi và khó khăn đặc thù của lớp: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. CHỈ TIÊU PHẤN ĐẤU VÀ BIỆN PHÁP THỰC HIỆN',
            phraseCategoryKey: 'chu_nhiem_nen_nep',
            body:
                '- Duy trì sĩ số: 100%; Chuyên cần: >= ......%.\n- Kết quả Rèn luyện (theo TT 22/2021): Tốt ......%, Khá ......%, Đạt ......%, Chưa đạt 0%.\n- Kết quả Học tập: Tốt ......%, Khá ......%, Đạt ......%, hạn chế tối đa học sinh Chưa đạt.\n- Biện pháp: Xây dựng ban cán sự lớp tự quản, phối hợp chặt chẽ với Cha mẹ học sinh, giáo viên bộ môn và thực hiện khen thưởng - giáo dục kỷ luật tích cực theo Thông tư 19/2025/TT-BGDĐT.',
          ),
        ];

      case 'gvcn_bien_ban_hop_phu_huynh':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THỜI GIAN, ĐỊA ĐIỂM VÀ THÀNH PHẦN',
            phraseCategoryKey: 'chu_nhiem_nen_nep',
            body:
                '- Thời gian: ...... giờ ...... phút, ngày ...... tháng ...... năm ...... .\n- Địa điểm: Phòng học lớp ${snap.dashboard.soKetLopName.isNotEmpty ? snap.dashboard.soKetLopName : '......'}.\n- Chủ trì: Giáo viên chủ nhiệm ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Thư ký: ...... .\n- Phụ huynh có mặt: ....../...... ; Vắng mặt: ...... (có lý do: ......).',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG CUỘC HỌP VÀ THỐNG NHẤT PHỐI HỢP',
            phraseCategoryKey: 'chu_nhiem_nen_nep',
            body:
                '1. GVCN thông qua tình hình học tập, rèn luyện, chuyên cần và các quy định mới của nhà trường (TT 15/2026, TT 19/2025, TT 29/2024).\n2. Công khai các khoản thu – chi và chế độ chính sách hỗ trợ học sinh theo đúng quy định.\n3. Thảo luận, ý kiến của Cha mẹ học sinh: ......\n4. Kết luận và tỷ lệ biểu quyết thống nhất: 100% phụ huynh dự họp nhất trí.',
            tables: enrollTable != null ? [enrollTable] : const [],
          ),
        ];

      case 'gvcn_bien_ban_xu_ly_vi_pham_hs':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÀNH PHẦN LÀM VIỆC VÀ NỘI DUNG SỰ VIỆC',
            phraseCategoryKey: 'an_toan_pccc_yte',
            body:
                '- Thời gian: ...... giờ ...... phút, ngày ...... tháng ...... năm ...... .\n- Thành phần: GVCN, đại diện Ban Giám hiệu / Tổ tư vấn tâm lý (nếu có), Cha mẹ học sinh và em học sinh: ...... (Lớp ......).\n- Mô tả cụ thể hành vi vi phạm và thời điểm xảy ra: ......\n- Xác định mức độ vi phạm theo Điều 12 Thông tư 19/2025/TT-BGDĐT (Mức độ 1 / Mức độ 2 / Mức độ 3): ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. BIỆN PHÁP GIÁO DỤC VÀ CAM KẾT PHỐI HỢP (THÔNG TƯ 19/2025/TT-BGDĐT)',
            phraseCategoryKey: 'chu_nhiem_nen_nep',
            body:
                '- Áp dụng biện pháp giáo dục tích cực, tôn trọng nhân phẩm, không bạo lực (nhắc nhở / phê bình / viết bản tự kiểm điểm có xác nhận của gia đình / tư vấn tâm lý hỗ trợ khắc phục).\n- Học sinh tự nhận thức khuyết điểm và cam kết sửa chữa: ......\n- Gia đình cam kết phối hợp quản lý, giám sát và đồng hành cùng nhà trường (theo Điều 19 Thông tư 19/2025/TT-BGDĐT).',
          ),
        ];

      case 'gvcn_de_nghi_khen_thuong_hs':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CĂN CỨ ĐỀ NGHỊ KHEN THƯỞNG',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Căn cứ Thông tư 19/2025/TT-BGDĐT quy định về khen thưởng và kỷ luật học sinh; Thông tư 22/2021/TT-BGDĐT quy định về đánh giá học sinh.\n- Căn cứ kết quả học tập, rèn luyện và thành tích phong trào của lớp ${snap.dashboard.soKetLopName.isNotEmpty ? snap.dashboard.soKetLopName : '......'} trong ${snap.hocKy} năm học ${snap.schoolYear}.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. DANH SÁCH HỌC SINH ĐỀ NGHỊ KHEN THƯỞNG',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Số học sinh đề nghị danh hiệu "Học sinh Xuất sắc": ...... em.\n- Số học sinh đề nghị danh hiệu "Học sinh Giỏi": ...... em.\n- Số học sinh đề nghị trao Giấy khen / Thư khen đột xuất, tiến bộ vượt bậc: ...... em.',
            tables: const [
              ReportTableData(
                title: 'Danh sách học sinh đề nghị khen thưởng',
                headers: ['STT', 'Họ và tên học sinh', 'Thành tích nổi bật', 'Hình thức đề nghị'],
                rows: [
                  ['1', '..............................', '..............................', 'Giấy khen / Thư khen'],
                  ['2', '..............................', '..............................', 'Giấy khen / Thư khen'],
                ],
                colWeights: [10, 34, 34, 22],
                numericCols: {0},
              ),
            ],
          ),
        ];

      case 'gvcn_giay_moi_phu_huynh':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'NỘI DUNG TRÂN TRỌNG KÍNH MỜI',
            phraseCategoryKey: 'chu_nhiem_nen_nep',
            body:
                '- Kính mời: Ông/Bà là cha mẹ của học sinh: .................................... (Lớp ${snap.dashboard.soKetLopName.isNotEmpty ? snap.dashboard.soKetLopName : '......'}).\n- Nội dung: Dự buổi họp Cha mẹ học sinh ${snap.hocKy} năm học ${snap.schoolYear} (hoặc trao đổi phối hợp giáo dục học sinh).\n- Thời gian: ...... giờ ...... phút, Thứ ...... ngày ...... tháng ...... năm ...... .\n- Địa điểm: Phòng học lớp ${snap.dashboard.soKetLopName.isNotEmpty ? snap.dashboard.soKetLopName : '......'} – ${snap.schoolName.isNotEmpty ? snap.schoolName : 'Nhà trường'}.',
          ),
        ];

      case 'gvcn_ban_cam_ket_ph_hs':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÔNG TIN HỌC SINH VÀ CHA MẸ HỌC SINH',
            phraseCategoryKey: 'an_toan_pccc_yte',
            body:
                '- Họ và tên học sinh: .................................... ; Lớp: ${snap.dashboard.soKetLopName.isNotEmpty ? snap.dashboard.soKetLopName : '......'}.\n- Họ và tên Cha/Mẹ (Người giám hộ): .................................... ; SĐT liên hệ: ...................... .\n- Địa chỉ cư trú: ........................................................................ .',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG CAM KẾT THỰC HIỆN',
            phraseCategoryKey: 'an_toan_pccc_yte',
            body:
                '1. Chấp hành nghiêm Luật Trật tự an toàn giao thông đường bộ (đội mũ bảo hiểm đạt chuẩn, không điều khiển xe máy khi chưa đủ tuổi, không chở quá số người quy định).\n2. Tuyệt đối không tàng trữ, sử dụng pháo nổ, vũ khí, hung khí, ma túy, thuốc lá điện tử, chất kích thích; không tham gia bạo lực học đường và tệ nạn xã hội.\n3. Thực hiện tốt phòng chống đuối nước, phòng cháy chữa cháy và sử dụng mạng xã hội an toàn, lành mạnh.\n4. Gia đình thường xuyên quản lý thời gian học tập, sinh hoạt tại nhà và phối hợp chặt chẽ với GVCN, nhà trường.',
          ),
        ];

      case 'gvcn_ho_so_xet_mien_giam_ho_tro':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CĂN CỨ RÀ SOÁT ĐỐI TƯỢNG HƯỞNG CHÍNH SÁCH',
            phraseCategoryKey: 'ban_tru_chinh_sach',
            body:
                '- Căn cứ Nghị định 66/2025/NĐ-CP của Chính phủ quy định chính sách hỗ trợ học sinh bán trú, vùng đồng bào dân tộc thiểu số và miền núi; Nghị định 81/2021/NĐ-CP (sửa đổi bởi Nghị định 97/2023/NĐ-CP) về miễn, giảm học phí và hỗ trợ chi phí học tập.\n- GVCN lớp ${snap.dashboard.soKetLopName.isNotEmpty ? snap.dashboard.soKetLopName : '......'} đã kiểm tra, đối chiếu hồ sơ gốc (giấy khai sinh, xác nhận hộ nghèo/cận nghèo, xác nhận cư trú) của học sinh.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. DANH SÁCH ĐỀ NGHỊ XÉT DUYỆT CHẾ ĐỘ',
            phraseCategoryKey: 'ban_tru_chinh_sach',
            body:
                '- Tổng số học sinh đề nghị miễn giảm học phí / hỗ trợ chi phí học tập: ...... em.\n- Tổng số học sinh đề nghị hưởng chế độ bán trú (tiền ăn, nhà ở, gạo): ...... em.',
            tables: const [
              ReportTableData(
                title: 'Danh sách học sinh đề nghị xét duyệt chế độ chính sách',
                headers: ['STT', 'Họ và tên', 'Đối tượng ưu tiên', 'Chế độ đề nghị'],
                rows: [
                  ['1', '..............................', 'Hộ nghèo / DTTS / ...', 'Hỗ trợ CPHT / Bán trú'],
                  ['2', '..............................', '..............................', '..............................'],
                ],
                colWeights: [10, 34, 28, 28],
                numericCols: {0},
              ),
            ],
          ),
        ];

      case 'gvbm_ke_hoach_giao_duc_ca_nhan':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÔNG TIN CHUNG VÀ NHIỆM VỤ ĐƯỢC PHÂN CÔNG (PHỤ LỤC III – CV 5512)',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Họ và tên giáo viên: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Tổ chuyên môn: ...... .\n- Môn giảng dạy: ...... ; Các lớp phụ trách: ...... .\n- Tổng số tiết đã đồng bộ trên Lịch báo giảng: ${snap.dashboard.lessons.length} tiết.',
            tables: lbgTable != null ? [lbgTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾ HOẠCH DẠY HỌC CÁC BÀI HỌC VÀ CHỈ TIÊU CHẤT LƯỢNG',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Thực hiện đúng tiến độ phân phối chương trình, sử dụng hiệu quả thiết bị dạy học, học liệu số và phương pháp dạy học phát triển phẩm chất, năng lực học sinh.\n- Chỉ tiêu chất lượng bộ môn: Tỷ lệ từ Đạt trở lên >= ......% (trong đó Tốt/Khá >= ......%).',
            tables: const [
              ReportTableData(
                title: 'Khung kế hoạch bài học (Phụ lục III – Công văn 5512)',
                headers: ['STT', 'Bài học / Chủ đề', 'Số tiết', 'Thời điểm (Tuần)', 'Thiết bị / Địa điểm'],
                rows: [
                  ['1', '..............................', '...', 'Tuần ...', 'Phòng học / Thiết bị ...'],
                  ['2', '..............................', '...', 'Tuần ...', 'Phòng học / Thiết bị ...'],
                ],
                colWeights: [8, 36, 12, 18, 26],
                numericCols: {0, 2},
              ),
            ],
          ),
        ];

      case 'gvbm_ke_hoach_boi_duong_thuong_xuyen':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. MỤC TIÊU VÀ CĂN CỨ BỒI DƯỠNG THƯỜNG XUYÊN',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Căn cứ Thông tư 17/2019/TT-BGDĐT, Thông tư 19/2019/TT-BGDĐT và Thông tư 93/2026/TT-BGDĐT về chuẩn nghề nghiệp giáo viên.\n- Họ và tên giáo viên: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Năm học: ${snap.schoolYear}.\n- Tổng thời lượng bồi dưỡng: 120 tiết/năm học nhằm nâng cao năng lực chuyên môn, năng lực số và ứng dụng AI an toàn trong dạy học.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG, THỜI LƯỢNG VÀ HÌNH THỨC TỰ HỌC',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Chương trình 1 (40 tiết): Cập nhật kiến thức, kỹ năng chuyên ngành đáp ứng nhiệm vụ năm học theo hướng dẫn của Bộ GD&ĐT.\n- Chương trình 2 (40 tiết): Cập nhật kiến thức, kỹ năng thực hiện nhiệm vụ phát triển giáo dục địa phương theo hướng dẫn của Sở GD&ĐT.\n- Chương trình 3 (40 tiết – Tự chọn): Đăng ký các mô-đun phát triển năng lực nghề nghiệp phù hợp với nhu cầu cá nhân (VD: Mô-đun ......).',
          ),
        ];

      case 'gvbm_phieu_du_gio_danh_gia':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÔNG TIN TIẾT DỰ GIỜ',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Họ tên giáo viên dạy: .............................. ; Môn: ............ ; Lớp: ...... ; Tiết TKB: ...... ; PPCT: ...... .\n- Tên bài dạy: ........................................................................ .\n- Ngày dự giờ: ....../....../...... ; Người dự giờ: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'}.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. ĐÁNH GIÁ THEO 12 TIÊU CHÍ CÔNG VĂN 5555/5512 VÀ XẾP LOẠI',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '1. Kế hoạch và tài liệu dạy học (4 tiêu chí): Chuỗi hoạt động học rõ ràng, phù hợp mục tiêu và thiết bị dạy học.\n2. Tổ chức hoạt động học cho học sinh (4 tiêu chí): Chuyển giao nhiệm vụ rõ, theo dõi hỗ trợ kịp thời, tổng hợp nhận xét chính xác.\n3. Hoạt động của học sinh (4 tiêu chí): Tiếp nhận nhiệm vụ tích cực, hợp tác hiệu quả, báo cáo sản phẩm tự tin.\n- Ưu điểm nổi bật: ......\n- Điểm cần rút kinh nghiệm: ......\n- Tổng điểm: ....../20 điểm — Xếp loại giờ dạy: ...... (Giỏi / Khá / Đạt).',
          ),
        ];

      case 'gvbm_ban_cam_ket_day_them_tt29':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÔNG TIN GIÁO VIÊN',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Họ và tên: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Chức danh: Giáo viên bộ môn ...... .\n- Đơn vị công tác: ${snap.schoolName.isNotEmpty ? snap.schoolName : '......'}.',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG CAM KẾT VÀ BÁO CÁO (THÔNG TƯ 29/2024/TT-BGDĐT)',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '1. Thực hiện nghiêm quy định tại Thông tư 29/2024/TT-BGDĐT ngày 30/12/2024 của Bộ GD&ĐT (hiệu lực từ 14/02/2025).\n2. Không tổ chức dạy thêm thu tiền sai quy định; không dạy thêm ngoài nhà trường có thu tiền đối với học sinh mà bản thân đang được nhà trường phân công giảng dạy chính khóa.\n3. Không tham gia quản lý, điều hành việc dạy thêm ngoài nhà trường.\n4. Tình hình tham gia dạy thêm ngoài nhà trường (nếu có theo Điều 6 TT 29/2024): Không tham gia / Có tham gia tại cơ sở đăng ký kinh doanh ...... (môn: ......, địa điểm: ......, lịch dạy: ......).',
          ),
        ];

      case 'gvbm_bao_cao_sang_kien_kinh_nghiem':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÔNG TIN CHUNG VÀ LÝ DO CHỌN SÁNG KIẾN / BIỆN PHÁP',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Tên sáng kiến / biện pháp: ........................................................................ .\n- Tác giả: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Lĩnh vực áp dụng: Giảng dạy môn ...... / Công tác chủ nhiệm.\n- Thực trạng trước khi áp dụng và tính cấp thiết của vấn đề: ......',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. NỘI DUNG GIẢI PHÁP MỚI VÀ HIỆU QUẢ ÁP DỤNG',
            phraseCategoryKey: 'boi_duong_hsg_on_thi',
            body:
                '1. Các giải pháp trọng tâm đã triển khai:\n- Giải pháp 1: ......\n- Giải pháp 2: ......\n- Giải pháp 3: ......\n2. Hiệu quả định lượng sau khi áp dụng (so sánh trước và sau khảo sát):\n- Kết quả bộ môn đồng bộ hiện tại được tổng hợp ở bảng dưới đây.\n3. Khả năng áp dụng và nhân rộng trong tổ chuyên môn, nhà trường và cụm trường.',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
        ];

      case 'gvbm_don_xin_nghi_phep':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÔNG TIN NGƯỜI LÀM ĐƠN VÀ LÝ DO XIN NGHỈ',
            phraseCategoryKey: 'mo_dau_can_cu',
            body:
                '- Tôi tên là: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Chức vụ / Tổ chuyên môn: ...... .\n- Đơn vị công tác: ${snap.schoolName.isNotEmpty ? snap.schoolName : '......'}.\n- Nay tôi làm đơn này kính đề nghị Ban Giám hiệu cho phép tôi được nghỉ phép / nghỉ việc riêng / nghỉ ốm từ ngày ....../....../...... đến hết ngày ....../....../...... (tổng số: ...... ngày).\n- Lý do xin nghỉ: ........................................................................ .',
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. PHƯƠNG ÁN BÀN GIAO VÀ BẢO ĐẢM TIẾN ĐỘ GIẢNG DẠY',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Số tiết theo Thời khóa biểu trong thời gian nghỉ: ...... tiết (các lớp: ......).\n- Phương án xử lý: Đã trao đổi nhờ đồng chí ...... dạy thay / hoặc bố trí dạy bù vào ngày ...... (có xác nhận của Tổ trưởng chuyên môn).\n- Số điện thoại liên hệ khi cần thiết: ...................... .',
          ),
        ];

      case 'gvbm_don_xin_day_thay_doi_tiet':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. NỘI DUNG ĐỀ NGHỊ DẠY THAY / ĐỔI TIẾT',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Người đề nghị: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Tổ chuyên môn: ...... .\n- Lý do cần dạy thay / đổi tiết: ...... .\n- Giáo viên nhận dạy thay / đổi tiết cùng: .................................... .',
            tables: const [
              ReportTableData(
                title: 'Bảng chi tiết lịch dạy thay / đổi tiết',
                headers: ['Thứ, ngày', 'Buổi / Tiết', 'Lớp', 'Môn / Tên bài (PPCT)', 'GV thực hiện'],
                rows: [
                  ['Thứ ..., .../.../...', 'Sáng T...', '...', '...', '...'],
                ],
                colWeights: [20, 16, 10, 32, 22],
              ),
            ],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. XÁC NHẬN CỦA GIÁO VIÊN DẠY THAY VÀ TỔ TRƯỞNG CHUYÊN MÔN',
            phraseCategoryKey: 'chuyen_mon_day_hoc',
            body:
                '- Ý kiến xác nhận của GV dạy thay / đổi tiết: Nhất trí thực hiện đúng lịch và ký Sổ đầu bài đầy đủ.\n- Ý kiến xác nhận của Tổ trưởng chuyên môn: .................................... .',
          ),
        ];

      case 'gvbm_ban_kiem_diem_dang_vien':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. ƯU ĐIỂM, KẾT QUẢ ĐẠT ĐƯỢC (NĐ 90/2020, QĐ 227-QĐ/TW & HD 17-HD/BTCTW)',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '1. Về phẩm chất chính trị, đạo đức, lối sống; tinh thần đoàn kết và ý thức tổ chức kỷ luật:\n- Chấp hành nghiêm Cương lĩnh, Điều lệ Đảng, chính sách pháp luật của Nhà nước và Quy định về những điều đảng viên không được làm.\n2. Về kết quả thực hiện chức trách, nhiệm vụ được giao:\n- Tổng số tiết đã lên Lịch báo giảng: ${snap.dashboard.lessons.length} tiết; Sổ đầu bài chưa ký còn: ${snap.dashboard.unsignedAlerts.length} tiết.\n- Hoàn thành đúng, đủ chỉ tiêu chất lượng bộ môn và các nhiệm vụ kiêm nhiệm được phân công.',
            tables: gradeTable != null ? [gradeTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. HẠN CHẾ, KHUYẾT ĐIỂM, PHƯƠNG HƯỚNG KHẮC PHỤC VÀ TỰ XẾP LOẠI',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Hạn chế, khuyết điểm và nguyên nhân: ......\n- Phương hướng, biện pháp khắc phục thời gian tới: ......\n- Tự nhận mức xếp loại chất lượng viên chức / đảng viên: ...... (Hoàn thành xuất sắc / Hoàn thành tốt / Hoàn thành / Không hoàn thành nhiệm vụ).',
          ),
        ];

      case 'gvbm_phieu_tu_danh_gia_chuan_nn':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. THÔNG TIN GIÁO VIÊN VÀ BẢNG TỰ ĐÁNH GIÁ 05 TIÊU CHUẨN',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Họ và tên: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Năm học: ${snap.schoolYear}.\n- Căn cứ Thông tư 20/2018/TT-BGDĐT và Thông tư 93/2026/TT-BGDĐT quy định chuẩn nghề nghiệp giáo viên cơ sở giáo dục phổ thông.',
            tables: const [
              ReportTableData(
                title: 'Bảng tổng hợp tự đánh giá theo Chuẩn nghề nghiệp giáo viên',
                headers: ['STT', 'Tiêu chuẩn (15 tiêu chí)', 'Mức đạt', 'Minh chứng chính'],
                rows: [
                  ['1', 'Tiêu chuẩn 1: Phẩm chất nhà giáo (TC 1–2)', 'Tốt / Khá / Đạt', 'Bản kiểm điểm, nhận xét tổ'],
                  ['2', 'Tiêu chuẩn 2: Phát triển chuyên môn, nghiệp vụ (TC 3–7)', 'Tốt / Khá / Đạt', 'KHBD, LBG, Phiếu dự giờ, BDTX'],
                  ['3', 'Tiêu chuẩn 3: Xây dựng môi trường giáo dục (TC 8–10)', 'Tốt / Khá / Đạt', 'Sổ CN, văn hóa học đường'],
                  ['4', 'Tiêu chuẩn 4: Phát triển mối quan hệ NT-GĐ-XH (TC 11–13)', 'Tốt / Khá / Đạt', 'Biên bản họp PH, phối hợp'],
                  ['5', 'Tiêu chuẩn 5: Sử dụng ngoại ngữ, CNTT, chuyển đổi số (TC 14–15)', 'Tốt / Khá / Đạt', 'Ký số vnEdu, học liệu số'],
                ],
                colWeights: [8, 42, 18, 32],
                numericCols: {0},
              ),
            ],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. KẾT LUẬN TỰ XẾP LOẠI CHUẨN NGHỀ NGHIỆP',
            phraseCategoryKey: 'kiem_tra_noi_bo_thi_dua',
            body:
                '- Kết quả tự đánh giá chung theo Chuẩn nghề nghiệp giáo viên năm học ${snap.schoolYear}: Mức ...... (Tốt / Khá / Đạt / Chưa đạt).',
          ),
        ];

      case 'gvbm_de_nghi_thanh_toan_day_them_gio':
        return [
          ReportSectionDraft(
            id: 'sec_1',
            heading: 'I. CĂN CỨ VÀ TỔNG HỢP SỐ TIẾT DẠY THÊM GIỜ (TT 21/2025 & TT 99/2026)',
            phraseCategoryKey: 'luong_che_do_doi_ngu',
            body:
                '- Căn cứ Thông tư 21/2025/TT-BGDĐT ngày 23/9/2025 quy định chế độ trả lương dạy thêm giờ; Thông tư 99/2026/TT-BGDĐT quy định chế độ làm việc của giáo viên phổ thông; Nghị định 161/2026/NĐ-CP về mức lương cơ sở (2.530.000 đ/tháng).\n- Họ và tên giáo viên: ${snap.teacherName.isNotEmpty ? snap.teacherName : '......'} ; Số tiết đã đồng bộ trên LBG: ${snap.dashboard.lessons.length} tiết.\n- Định mức tiết dạy/năm: ...... tiết; Giảm trừ kiêm nhiệm (nếu có): ...... tiết; Tổng tiết thực dạy & quy đổi: ...... tiết.\n- Tổng số tiết dạy thêm giờ đề nghị thanh toán (không vượt trần 200 tiết/năm học): ...... tiết.',
            tables: workloadTable != null ? [workloadTable] : const [],
          ),
          ReportSectionDraft(
            id: 'sec_2',
            heading: 'II. ĐỀ NGHỊ XÁC NHẬN VÀ THANH TOÁN',
            phraseCategoryKey: 'luong_che_do_doi_ngu',
            body:
                '- Kính đề nghị Tổ trưởng chuyên môn, Kế toán và Hiệu trưởng kiểm tra, xác nhận số tiết dạy thêm giờ thực tế và chi trả tiền lương dạy thêm giờ theo đúng quy định hiện hành.',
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
