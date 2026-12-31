# Sơ đồ Liên kết & Ma trận Tác động Tiện ích (Feature Impact Map)

Mỗi khi thêm mới, sửa đổi hoặc đổi dữ liệu dùng chung, tra bảng này để biết **chính xác 100% các tiện ích bị ảnh hưởng**.

## 1. Ma trận Tác động ngược (Sửa 1 vùng dữ liệu → Phải kiểm tra màn hình nào?)

| Miền dữ liệu (`SharedDataDomain`) | Màn hình GHI (làm thay đổi) | Màn hình ĐỌC (cần đồng bộ theo) |
| :--- | :--- | :--- |
| `bgh` | `bgh_dashboard_screen` | `home_shell_screen`, `school_info_hub_screen`, `bgh_dashboard_screen`, `report_builder_screen`, `timetable_builder_screen`, `exam_schedule_screen` |
| `context` | `school_info_hub_screen`, `gvcn_hub_screen` | `home_shell_screen`, `timetable_screen`, `students_search_screen`, `accounts_screen`, `school_info_hub_screen`, `gvbm_hub_screen`, `gvcn_hub_screen`, `bgh_dashboard_screen`, `kyso_sodiem_screen`, `giao_an_screen`, `khdh_lbg_screen`, `so_diem_gv_screen`, `diem_danh_screen`, `lop_va_anh_screen`, `report_builder_screen`, `free_periods_screen`, `timetable_builder_screen`, `exam_schedule_screen` |
| `giaoAn` | `home_shell_screen`, `giao_an_screen` | `home_shell_screen`, `notifications_screen`, `school_info_hub_screen`, `giao_an_screen`, `daily_reminder_screen` |
| `gvbm` | `gvbm_hub_screen`, `so_diem_gv_screen` | `home_shell_screen`, `school_info_hub_screen`, `gvbm_hub_screen`, `so_diem_gv_screen`, `report_builder_screen` |
| `gvcn` | `gvcn_hub_screen` | `home_shell_screen`, `school_info_hub_screen`, `gvcn_hub_screen`, `diem_danh_screen`, `lop_va_anh_screen`, `report_builder_screen` |
| `kySo` | `home_shell_screen`, `kyso_sodiem_screen` | `home_shell_screen`, `notifications_screen`, `school_info_hub_screen`, `kyso_sodiem_screen`, `daily_reminder_screen` |
| `lbg` | `home_shell_screen`, `timetable_screen`, `khdh_lbg_screen` | `home_shell_screen`, `timetable_screen`, `notifications_screen`, `school_info_hub_screen`, `giao_an_screen`, `khdh_lbg_screen`, `report_builder_screen`, `free_periods_screen`, `daily_reminder_screen` |
| `profile` | `home_shell_screen`, `school_info_hub_screen` | `home_shell_screen`, `accounts_screen`, `school_info_hub_screen`, `report_builder_screen`, `salary_allowance_screen` |
| `roles` | `home_shell_screen`, `accounts_screen`, `school_info_hub_screen` | `home_shell_screen`, `accounts_screen`, `school_info_hub_screen`, `gvbm_hub_screen`, `gvcn_hub_screen`, `bgh_dashboard_screen`, `kyso_sodiem_screen`, `report_builder_screen` |
| `sdb` | `home_shell_screen`, `timetable_screen` | `home_shell_screen`, `timetable_screen`, `notifications_screen`, `school_info_hub_screen`, `report_builder_screen`, `daily_reminder_screen` |
| `soKet` | `home_shell_screen` | `home_shell_screen`, `notifications_screen`, `school_info_hub_screen`, `daily_reminder_screen` |
| `students` | `home_shell_screen`, `diem_danh_screen`, `lop_va_anh_screen` | `home_shell_screen`, `students_search_screen`, `school_info_hub_screen`, `gvcn_hub_screen`, `so_diem_gv_screen`, `diem_danh_screen`, `lop_va_anh_screen`, `student_count_screen`, `report_builder_screen`, `exam_schedule_screen` |

## 2. Danh mục đầy đủ 26 màn hình / tiện ích

| ID | Tên tiện ích | Gói VIP | Tầng tự động | Đọc dữ liệu | Ghi dữ liệu | File màn hình |
| :--- | :--- | :---: | :--- | :--- | :--- | :--- |
| `home_shell` | Vỏ chính, WebView vnEdu & Điều phối Đồng bộ 3 Tầng | **FREE** | `T1_T2_T3_orchestrator` | roles, profile, context, lbg, sdb, kySo, giaoAn, soKet, students, gvbm, gvcn, bgh | roles, profile, lbg, sdb, kySo, giaoAn, soKet, students | `lib/screens/home_shell_screen.dart` |
| `timetable` | Thời khóa biểu & Ký SĐB nhanh theo tiết | **FREE** | `T1_startup_all_net` | context, lbg, sdb | sdb, lbg | `lib/screens/timetable_screen.dart` |
| `notifications` | Thông báo & Cảnh báo SĐB / LBG / Ký số / Giáo án / Sơ kết | **FREE** | `T1_startup_all_net` | lbg, sdb, kySo, giaoAn, soKet | — | `lib/screens/notifications_screen.dart` |
| `students_search` | Tra cứu Học sinh & SĐT Phụ huynh | **FREE** | `T2_morning_daily` | students, context | — | `lib/screens/students_search_screen.dart` |
| `accounts_settings` | Cài đặt, Tài khoản & Gói VIP (Gợi ý từ Kho chung) | **FREE** | `T1_startup_all_net` | roles, profile, context | roles | `lib/screens/accounts_screen.dart` |
| `school_info_hub` | Kho Dữ Liệu Chung, Cổng nhanh & Hồ sơ GV | **FREE** | `T1_startup_all_net` | roles, profile, context, lbg, sdb, kySo, giaoAn, soKet, students, gvbm, gvcn, bgh | context, profile, roles | `lib/screens/school_info_hub_screen.dart` |
| `gvbm_hub` | Trung tâm GVBM (Kiểm tra thiếu điểm & Học bạ môn phụ) | **GVBM** | `T2_morning_daily` | context, roles, gvbm | gvbm | `lib/screens/gvbm_hub_screen.dart` |
| `gvcn_hub` | Trợ lý GVCN (Lớp CN, Học sinh, Bán trú, KT-KL, Sức khỏe) | **GVCN** | `T2_morning_daily` | context, roles, gvcn, students | gvcn, context | `lib/screens/gvcn_hub_screen.dart` |
| `bgh_dashboard` | Giám sát BGH & Tổ trưởng CM (Điểm, GAĐT, DS GV, SCN, PCGD, TT25) | **BGH** | `T2_morning_daily` | context, roles, bgh | bgh | `lib/screens/bgh_dashboard_screen.dart` |
| `kyso_sodiem` | Ký số Sổ đầu bài / Sổ điểm (SmartCA / VNPT) | **GVBM** | `T1_startup_all_net` | context, kySo, roles | kySo | `lib/screens/kyso_sodiem_screen.dart` |
| `giao_an` | Quản lý Giáo án điện tử (GAĐT) | **GVBM** | `T1_startup_all_net` | context, giaoAn, lbg | giaoAn | `lib/screens/giao_an_screen.dart` |
| `khdh_lbg` | Lịch báo giảng & Kế hoạch dạy học (Tạo tuần mới, duyệt LBG) | **GVBM** | `T1_startup_all_net` | context, lbg | lbg | `lib/screens/khdh_lbg_screen.dart` |
| `so_diem_gv` | Sổ điểm giáo viên (Nhập tạm, xuất điểm) | **GVBM** | `manual` | context, students, gvbm | gvbm | `lib/screens/so_diem_gv_screen.dart` |
| `diem_danh` | Điểm danh học sinh & Hẹn lịch điểm danh tự động | **GVCN** | `manual` | context, students, gvcn | students | `lib/screens/diem_danh_screen.dart` |
| `lop_va_anh` | Lớp & Ảnh học sinh (Hồ sơ lớp CN, ảnh khuôn mặt) | **GVCN** | `T3_wifi_only` | context, students, gvcn | students | `lib/screens/lop_va_anh_screen.dart` |
| `student_count` | Đếm học sinh bằng Camera AI | **GVCN** | `manual` | students | — | `lib/screens/student_count_screen.dart` |
| `report_builder` | Trình tạo Báo cáo chuẩn NĐ 30/2020 (.docx) | **GVCN** | `manual` | context, profile, roles, lbg, sdb, students, gvbm, gvcn, bgh | — | `lib/screens/report_builder_screen.dart` |
| `free_periods` | Tra cứu Tiết trống & Phân công dạy thay | **BGH** | `manual` | context, lbg | — | `lib/screens/free_periods_screen.dart` |
| `timetable_builder` | Xếp Thời khóa biểu toàn trường (Solver) | **BGH** | `manual` | context, bgh | — | `lib/screens/timetable_builder_screen.dart` |
| `exam_schedule` | Xếp lịch coi thi & Chia phòng thi | **BGH** | `manual` | context, students, bgh | — | `lib/screens/exam_schedule_screen.dart` |
| `salary_allowance` | Tính Lương & Phụ cấp Giáo viên | **FREE** | `manual` | profile | — | `lib/screens/salary_allowance_screen.dart` |
| `handwriting_scan` | Scan chữ viết tay & Giấy đôi 4 trang | **GVBM** | `manual` | — | — | `lib/screens/handwriting_scan_screen.dart` |
| `double_sheet_crop_dialog` | Hộp thoại cắt giấy đôi 4T (phụ trợ Scan) | **GVBM** | `manual` | — | — | `lib/screens/double_sheet_crop_dialog.dart` |
| `scan_filter_dialog` | Hộp thoại lọc ảnh tài liệu (phụ trợ Scan) | **GVBM** | `manual` | — | — | `lib/screens/scan_filter_dialog.dart` |
| `daily_reminder` | Cài đặt Nhắc việc hàng ngày & Chuông tiết học | **FREE** | `T1_startup_all_net` | lbg, sdb, kySo, giaoAn, soKet | — | `lib/screens/daily_reminder_screen.dart` |
| `auto_log` | Nhật ký Tự động hóa toàn app | **FREE** | `manual` | — | — | `lib/screens/auto_log_screen.dart` |
