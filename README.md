# VnEdu Tools - DNT Mobile

**Phiên bản hiện tại: `v1.3.7`**

Ứng dụng di động dành cho giáo viên (**Android `.apk`** & **iOS `.ipa`**), tích hợp trọn bộ công cụ tự động hóa **VnEdu Tools - DNT** trên giao diện hiện đại chuẩn màu thương hiệu **vnEdu** (hỗ trợ **Sáng / Tối tự động theo máy**), **tự động đăng nhập SSO**, **lưu dữ liệu cá nhân xem ngoại tuyến (Offline)** và **tra cứu hồ sơ học sinh trực tuyến**.

---

## Toàn bộ tính năng chính

### 1. Cổng vnEdu Web (Tab `vnEdu` — Trang chủ mặc định)
- **Tự động đăng nhập SSO & vào khu vực Giáo viên**: Tự động điền tài khoản mặc định tại `user.vnedu.vn/sso` và chuyển thẳng vào giao diện Giáo viên.
- **Vuốt quay lại thông minh**: Ưu tiên đóng cửa sổ/popup đang mở bên trong vnEdu (cửa sổ ExtJS, hộp thoại xác nhận), sau đó mới quay lại trang trước; ở màn hình gốc yêu cầu vuốt 2 lần trong 2 giây mới thoát ứng dụng.
- **Hỗ trợ chế độ Máy tính / Di động** và tải/chia sẻ trực tiếp tệp PDF, Excel xuất từ vnEdu.

### 2. Thời khóa biểu hàng ngày (Tab `TKB`)
- **Cập nhật theo Lịch báo giảng (LBG)**: Mặc định mở đúng **Tuần hiện tại** và **Thứ hiện tại** trước.
- **Trạng thái ký Sổ đầu bài rõ ràng**: Hiển thị trực quan từng tiết là **Đã ký SĐB**, **Chưa ký SĐB**, hoặc **Chưa đến tiết**.
- **Ký Sổ đầu bài nhanh tại chỗ**: Chạm vào bất kỳ tiết dạy nào để chọn mẫu nhận xét, xếp loại, nhập điểm, kiểm tra miệng, số lượng nghỉ và ký SĐB ngay lập tức hoặc mở thẳng trang SĐB của lớp.

### 3. Thông báo & Cảnh báo (Tab `Thông báo`)
- Tách riêng toàn bộ **cảnh báo tiết chưa ký Sổ đầu bài**, **cảnh báo nhảy tiết PPCT** và **trạng thái đồng bộ dữ liệu**.
- Chạm vào từng cảnh báo để nhảy thẳng tới đúng tuần/thứ trên TKB hoặc mở màn hình KHDH để kiểm tra.

### 4. Tra cứu học sinh (Tab `Tra cứu`)
- **Tra cứu ngoại tuyến (Offline)**: Tìm nhanh học sinh theo tên (hỗ trợ gõ không dấu) hoặc lọc theo lớp, giao diện gọn nhẹ (hiển thị Tên & Lớp, sao chép nhanh 1 chạm).
- **Tìm trực tuyến trên vnEdu (`Tìm vnEdu`)**: Gọi trực tiếp API `edu.hoc_sinh.search` để tìm học sinh toàn trường ngay cả khi chưa đồng bộ.
- **Hồ sơ học sinh chi tiết**: Chạm vào học sinh để xem đầy đủ thông tin cá nhân (ngày sinh, giới tính, dân tộc, SĐT có nút sao chép nhanh, địa chỉ, họ tên bố/mẹ) cùng **Quá trình học tập rèn luyện**, **Khen thưởng**, và **Kỷ luật**.

### 5. KHDH / Lịch báo giảng & Bộ chức năng nghiệp vụ (Nút lưới cam trên thanh tiêu đề)
- **KHDH / Lịch báo giảng (tách riêng)**: Mặc định hiển thị tuần hiện tại, lọc theo lớp/tuần, phát hiện lỗi nhảy tiết PPCT và lưu ghi chú sửa bài trên máy.
- **Trọn bộ 8 công cụ nghiệp vụ tích hợp sẵn**:
  1. Ký Sổ đầu bài (tự động & ký nhanh)
  2. Xuất & Ký số Lịch báo giảng
  3. Sơ kết GVCN
  4. Quản lý & Tải lên Giáo án
  5. Phân tích KHDH (soi nhảy tiết PPCT)
  6. Thống kê Sổ đầu bài & thừa giờ
  7. Tìm giáo viên dạy thay
  8. Thông tin hệ thống (phiên đăng nhập & danh sách lớp)

### 6. Tài khoản, Bảo mật & Giao diện (Tab `Tài khoản`)
- **Kho tài khoản mã hóa**: Lưu nhiều tài khoản vnEdu an toàn bằng **Android Keystore / iOS Keychain**, chuyển đổi tài khoản nhanh chỉ với 1 chạm.
- **Chế độ Sáng / Tối (Dark / Night Mode)**: Mặc định tự động **Theo máy**, cho phép chuyển nhanh giữa `Theo máy` / `Sáng` / `Tối`.
- **Tự động đồng bộ & Nút Đồng bộ nhanh**: Tự động đồng bộ dữ liệu cá nhân khi vào phiên vnEdu và có nút **Đồng bộ** ngay cạnh tiêu đề ứng dụng.

---

## Nhật ký cập nhật mới nhất (Changelog)

### `v1.3.7` (Mới nhất)
- **Tách riêng KHDH / Lịch báo giảng** ra khỏi tab **Tra cứu** (đưa vào menu **Chức năng nghiệp vụ** và liên kết trực tiếp từ cảnh báo PPCT).
- **Làm gọn danh sách Tra cứu học sinh**: Bỏ hiển thị dòng `Sĩ số / Nữ`, chỉ giữ Tên & Lớp.
- **Sửa lỗi tìm kiếm trực tuyến & tải hồ sơ học sinh**: Sửa lỗi đọc từ khóa `payload.pattern` và tự động lấy `my_token` từ cookie/URL phiên vnEdu đang mở.
- **Cải thiện GitHub Actions**: Tự động xuất bản file Android `.apk` lên mục **Releases** ngay cả khi máy chủ macOS (build iOS) của GitHub bị quá tải.

### `v1.3.6`
- **Thiết kế lại giao diện nút bấm & icon chuẩn VnEdu**: Áp dụng bộ màu Xanh VnEdu (`#0068B7`) – Cam VnEdu (`#F37021`), thay icon emoji cũ bằng icon vector sắc nét, thêm logo mini VnEdu - DNT và nút Đồng bộ dạng viên thuốc trên thanh tiêu đề.
- **Sửa lỗi build Gradle**: Gỡ cấu hình mirror xung đột `PREFER_SETTINGS`, giữ cache Gradle và cơ chế tự thử lại 3 lần.

### `v1.3.5`
- **Vuốt quay lại thông minh trên tab vnEdu**: Tự động đóng cửa sổ/popup bên trong vnEdu trước khi quay lại hoặc thoát app.
- **Thêm chế độ Dark / Night Mode** (mặc định theo chế độ hệ thống).
- **Sửa tương phản màu nút chọn Thứ & Đồng bộ** trên tab TKB và bổ sung ghi chú rõ **Cập nhật theo LBG**.

### `v1.3.4`
- **Tích hợp API tra cứu & xem hồ sơ học sinh trực tuyến** (`edu.hoc_sinh.search`, `getInfoByPupilId`, `getQuatrinhHTRL`, `getThongtinKhenthuong`, `getThongtinKyluat`).

### `v1.3.3`
- **Cố định chữ ký số Android (Keystore)** để các phiên bản sau có thể cài đè (update) trực tiếp mà không gặp lỗi *Conflicting app signatures*.
- **Cập nhật icon mới** (`vnEdu Tools - DNT`), đồng bộ phiên bản tự động giữa giao diện app và tên file `.apk` / `.ipa`.

---

## Hướng dẫn tải và cập nhật

1. Truy cập mục **Releases** ở trang chủ kho GitHub để tải trực tiếp file cài đặt (không bị nén `.zip`):
   - **Android:** `VnEduToolsDNT-vX.Y.Z-Android.apk`
   - **iOS:** `VnEduToolsDNT-vX.Y.Z-iOS-Unsigned.ipa`
2. Từ bản **v1.3.3** trở lên, bạn chỉ cần mở file `.apk` mới để **cập nhật đè trực tiếp** mà không cần gỡ phiên bản cũ và không mất dữ liệu đã lưu.
