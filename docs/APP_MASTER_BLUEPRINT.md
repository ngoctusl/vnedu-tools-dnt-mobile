# NỀN TẢNG PHÁT TRIỂN ỨNG DỤNG — VnEdu Tools DNT Mobile (v3.1.012)

Tài liệu gốc tổng hợp toàn bộ **Dữ liệu hiện có**, **Năng lực đã xây dựng**, **Tiềm năng mở rộng trên vnEdu (260 API đã lọc trùng)** và **Quy trình phát triển không rời rạc** để làm nền tảng cho mọi bản nâng cấp về sau.

## 1. App đang có những thông tin gì? (Kho Dữ Liệu Chung — `AppSharedDataStore`)

Mọi dữ liệu sống của phiên đăng nhập vnEdu được giữ tập trung tại `lib/services/app_shared_data_store.dart` (RAM + tùy chọn nhẹ ở `SharedPreferences`, có Event Bus `SharedDataDomain` + `markDirty()`):

- **Ngữ cảnh trường & năm học**: `truongId`, `detectedSchoolName`, `namHoc`, `hocKy` (1/2), `capHoc` (1 Tiểu học / 2 THCS / 3 THPT), `tuTuan..denTuan`, `diemTruongList` (nhiều điểm trường lẻ).
- **Hồ sơ GV & Vai trò thực tế**: `userId`, `gvId`, `maGv`, `detectedTeacherName`, `detectedDepartment`, `chucVu`, `ngachLuong`, `bacLuong`, `heSoLuong`, `shortRoles` (`GVBM`, `GVCN`, `TTCM`, `BGH`, `ADMIN`), `recommendedTier`.
- **Chỉ số sống toàn app (Tầng 1 — tự nạp mỗi lần mở app kể cả 4G/5G, chống lặp 2 phút)**:
  - `lessonsCount` (tiết LBG/TKB), `lbgMaxApprovedWeek` / `lbgMaxTcmWeek` (duyệt LBG),
  - `unsignedSdbCount` (tiết SĐB chưa ký),
  - `kySoGvbmPending` / `kySoGvcnReady` / `kySoBghPending` (Ký số SĐB chờ ký),
  - `giaoAnUnsignedGv` / `giaoAnPendingReview` / `giaoAnRejected` / `giaoAnDraft` (Giáo án điện tử),
  - `soKetMissingCount` (Sơ kết GVCN còn thiếu).
- **Dữ liệu chuyên môn (Tầng 2 — tự nạp 1 lần/ngày vào sáng sớm kể cả 4G/5G)**:
  - `cachedStudentTotal` & `students` (danh sách HS toàn trường/lớp),
  - `lopMonDay` & `gvbmAuditData` (lớp/môn dạy, kiểm tra thiếu điểm, học bạ môn phụ),
  - `lopCnList`, `activeHomeroomLopId`, `homeroomStudents`, `gvcnHomeroomData` (bán trú, KT-KL, sức khỏe),
  - `dsGvTbm` & `bghDashboardData` (TK nhập điểm, GS điểm GV, GAĐT, phê duyệt SCN, PCGD, TT25),
  - Thống kê SĐB cá nhân đã ký.
- **Dữ liệu nặng nhất (Tầng 3 — 1 lần/ngày, chỉ Wi-Fi)**:
  - Thống kê SĐB toàn trường + Ảnh khuôn mặt HS/GV cho điểm danh & đếm HS.

## 2. App đã làm được những gì? (26 màn hình chia theo 4 gói VIP)

### Gói FREE (Miễn phí — nền tảng thiết yếu)
1. **WebView vnEdu tự động đăng nhập** (`home_shell_screen.dart`) — lưu mật khẩu an toàn cục bộ, tự giữ phiên, mở thẳng các phân hệ ExtJS.
2. **Thời khóa biểu & Ký SĐB nhanh** (`timetable_screen.dart`) — xem lịch dạy tuần, ký/xóa từng tiết SĐB, tự ký SĐB ngầm sau tiết, chuông báo tiết học.
3. **Thông báo & Màn hình khóa** (`notifications_screen.dart`, `daily_reminder_screen.dart`) — gom cảnh báo SĐB chưa ký, duyệt LBG, Ký số SĐB, Giáo án, Sơ kết GVCN.
4. **Tra cứu Học sinh & SĐT Phụ huynh** (`students_search_screen.dart`) — tìm nhanh HS, gọi/nhắn phụ huynh offline & online.
5. **Kho Dữ Liệu Chung, Cổng nhanh & Hồ sơ GV** (`school_info_hub_screen.dart`) — chỉnh Cấp học/Học kỳ/Tuần dùng chung, xem hồ sơ nhân sự, mở nhanh Lịch tuần/Công văn/Bảng tin, nhận diện điểm trường.
6. **Tính Lương & Phụ cấp** (`salary_allowance_screen.dart`) — tính lương/phụ cấp theo quy định hiện hành.
7. **Cài đặt, Gói VIP & Nhật ký tự động** (`accounts_screen.dart`, `auto_log_screen.dart`) — gợi ý gói VIP theo vai trò thực tế từ Kho chung, sao lưu cấu hình, tự cập nhật APK 4 lớp.

### Gói GVBM (Giáo viên Bộ môn)
8. **Ký số Sổ đầu bài / Sổ điểm SmartCA** (`kyso_sodiem_screen.dart`) — lọc theo vai trò GVBM/GVCN/BGH, tự dùng `capHoc` từ Kho chung, ký hàng loạt.
9. **Quản lý Giáo án điện tử (GAĐT)** (`giao_an_screen.dart`) — theo dõi bản nháp, chờ duyệt tổ, bị từ chối, chưa ký, tự báo khi Tổ/BGH đổi trạng thái.
10. **Lịch báo giảng & KHDH** (`khdh_lbg_screen.dart`) — tạo tuần mới, kiểm tra lệch PPCT, theo dõi tiến độ duyệt LBG.
11. **Sổ điểm Giáo viên** (`so_diem_gv_screen.dart`) — nhập điểm tạm trên điện thoại, xuất bảng điểm.
12. **Trung tâm GVBM** (`gvbm_hub_screen.dart`) — kiểm tra thiếu cột điểm, danh sách ký học bạ môn phụ, mở nhanh KHCN & Học bạ số.
13. **Scan chữ viết tay & Giấy đôi 4 trang** (`handwriting_scan_screen.dart` + 2 hộp thoại cắt/lọc) — chụp, cắt 4 trang, lọc sắc nét xuất tài liệu.

### Gói GVCN (Giáo viên Chủ nhiệm — bao gồm toàn bộ GVBM)
14. **Điểm danh & Hẹn lịch điểm danh tự động** (`diem_danh_screen.dart`) — điểm danh nhanh, hẹn giờ tự đẩy lên vnEdu.
15. **Lớp & Ảnh học sinh** (`lop_va_anh_screen.dart`) — quản lý hồ sơ lớp CN & đồng bộ ảnh khuôn mặt.
16. **Đếm học sinh bằng Camera AI** (`student_count_screen.dart`) — nhận diện & đếm sĩ số qua camera.
17. **Trợ lý GVCN** (`gvcn_hub_screen.dart`) — chuyển đa lớp CN, chốt Hạnh kiểm & Nhận xét TT22 đồng bộ thẳng Học bạ, copy báo ăn Zalo, Xuất Excel Sổ CN (tự phân biệt Tiểu học/THCS/THPT), Lý do nghỉ học & Xuất Excel Lý do nghỉ, mở nhanh Bán trú/Y tế/Chuyển lớp/Nghỉ học/Xét TN.
18. **Trình tạo Báo cáo NĐ 30/2020** (`report_builder_screen.dart`) — tự tổng hợp số liệu từ Kho chung xuất file `.docx` chuẩn thể thức.

### Gói BGH (Ban Giám hiệu & Tổ trưởng CM — bao gồm toàn bộ GVCN)
19. **Giám sát BGH & Tổ trưởng CM** (`bgh_dashboard_screen.dart`) — giám sát nhập điểm toàn trường, tiến độ GAĐT, danh sách GV Tổ CM, phê duyệt SCN, PCGD, TT25, Sổ Tổ chuyên môn, Nghỉ phép nhân sự, Thống kê App vnEdu, Báo cáo Sổ liên lạc, Xuất Excel GAĐT, đẩy hàng đợi CSDL ngành (MOET).
20. **Tra cứu Tiết trống & Dạy thay** (`free_periods_screen.dart`) — tìm nhanh GV trống tiết để phân công dạy thay.
21. **Xếp Thời khóa biểu toàn trường** (`timetable_builder_screen.dart`) — bộ giải TKB tự động & xuất file.
22. **Xếp lịch coi thi & Chia phòng thi** (`exam_schedule_screen.dart`) — chia phòng, phân công giám thị.

### Quyền ADMIN (Chỉ quản trị trường)
- Khóa/mở Sổ điểm, Sổ điểm danh, Sổ hạnh kiểm toàn trường; khôi phục HS lỡ xóa; tra cứu Nhật ký thao tác hệ thống; quét RBAC/API vnEdu.

## 3. Có thể làm được gì tiếp trên vnEdu? (Lộ trình mở rộng từ 260 API đã lọc trùng)

| Mức độ | Nhóm năng lực trên vnEdu | API sẵn có trong `docs/VNEDU_API_BY_FUNCTION.json` | Gợi ý phát triển tiếp |
| :---: | :--- | :--- | :--- |
| **Ưu tiên cao** | Xem trực tiếp file PDF/Office đã ký | `app.kyso.js.view_file`, `view_file_office`, `hocba.js.view_file` | Mở xem lại bản SĐB/Học bạ ngay sau khi ký trên mobile |
| **Ưu tiên cao** | Học bạ điện tử & Kết chuyển | `app.kyso.hocba.js.ket_chuyen_file`, `dashboard_gcntn`, `dashboard_sodiemtonghop` | Bảng điều khiển tiến độ ký Học bạ số toàn trường cho BGH/GVCN |
| **Ưu tiên cao** | Kỳ thi & Xét tuyển sinh 10 / THPTQG | `app.edu.tuyensinh10.js.*`, `app.tsdc.service.common.*`, `exportDiemTB` | Trợ lý tổng hợp điểm thi, đồng bộ kết quả kỳ thi |
| **Trung bình** | Điểm danh thẻ từ / vân tay | `app.edu.diem_danh.diem_danh_van_tay.getDiemDanhThe` | Hiển thị log quẹt thẻ/vân tay theo thời gian thực cho GVCN |
| **Trung bình** | Quản lý Bài tập & Ngân hàng câu hỏi | `app.baitap.main`, `app.edu.question_bank.js.design_struct` | Giao & chấm tiến độ bài tập nhanh cho GVBM |
| **Tách riêng** | Mầm non (58 API) | `app.edu.diem_danh.mam_non.*`, `app.mamnon.*` | Có thể phát triển nhánh riêng cho bậc Mầm non (báo ăn, chuyên cần, sổ chất lượng) |

## 4. Quy trình bắt buộc cho mọi lần nâng cấp sau này

1. **Tra trước khi code**: Mở `docs/FEATURE_IMPACT_MAP.md` (xem miền dữ liệu nào bị ảnh hưởng) và `docs/VNEDU_API_BY_FUNCTION.md` (lấy đúng endpoint chuẩn, không tạo trùng).
2. **Dùng 1 nguồn sự thật**: Mọi thông số ngữ cảnh (`capHoc`, `hocKy`, `namHoc`, `activeHomeroomLopId`) đọc từ `AppSharedDataStore.instance`; mọi thao tác ghi gọi `AppSharedDataStore.instance.markDirty(...)`.
3. **Chặn lỗi tự động trước khi xuất ZIP**: Chạy `python3 scripts/audit_feature_links.py` — bắt buộc đạt **5/5** kiểm tra trước khi build/release.
