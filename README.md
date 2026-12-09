# VnEdu Tools - DNT Mobile (Android & iOS) 123123

Ứng dụng di động tích hợp trọn bộ **VnEdu Tools - DNT v2.88123123** cùng tính năng **lưu trữ tài khoản bảo mật**, **tự động đăng nhập SSO vnEdu** và **tự động vào khu vực Giáo viên**.

## Tính năng chính
- **Tự động đăng nhập SSO vnEdu**: Mở sẵn đường dẫn `https://user.vnedu.vn/sso/?app_id=1&use_cache=1&continue=http://vnedu.vn/security/ssoVnedu`, tự điền tài khoản mặc định đã lưu (mã hóa bằng Android Keystore / iOS Keychain) và tự dừng an toàn nếu trang yêu cầu nhập mã CAPTCHA.
- **Tự động vào mục Giáo viên**: Sau khi đăng nhập xong, ứng dụng tự nhận diện và bấm vào mục **Giáo viên** (hoặc chuyển thẳng tới link Giáo viên tùy chọn).
- **Quản lý nhiều tài khoản**: Hỗ trợ lưu nhiều tài khoản vnEdu, chuyển nhanh chỉ với 1 chạm.
- **Trọn bộ 8 tab công cụ VnEdu Tools - DNT v2.88 tối ưu cho cảm ứng**:
  1. `✍️ Ký SĐB` — Quét tiết chưa ký, tự động ký sổ đầu bài & GVCN, ký API.
  2. `📅 Xuất LBG` — Tự điền người ký duyệt, kết chuyển & kiểm tra duyệt LBG.
  3. `📊 GVCN` — Tự động điền bảng Sơ kết hàng tuần.
  4. `📚 Giáo Án` — Phân công giảng dạy & tải lên giáo án nhanh.
  5. `📋 KHDH` — Phân tích nhảy tiết PPCT theo Môn – Lớp.
  6. `📖 SĐB` — Danh sách tiết đã ký SĐB & tính giờ dạy thêm.
  7. `🔄 Dạy thay` — Tìm giáo viên dạy thay theo lịch trống.
  8. `ℹ️ Info` — Thông tin phiên đăng nhập, danh sách lớp & sao chép nhanh.
- **Tác vụ nhanh & Xuất tệp**: Hỗ trợ sao chép clipboard (Excel/Zalo) và tải/chia sẻ trực tiếp tệp `.xlsx`, `.pdf` trên điện thoại.

---

## Hướng dẫn đưa lên GitHub để tự động xuất file Android (`.apk`) và iOS (`.ipa`)

Bạn **không cần cài Flutter hay máy Mac**. GitHub Actions sẽ tự động biên dịch cả 2 bản cài đặt miễn phí:

1. **Giải nén** tệp `VnEdu_Tools_DNT_Mobile_GitHub.zip`.
2. Truy cập [GitHub](https://github.com/new) và tạo một kho lưu trữ (Repository) mới — khuyên chọn chế độ **Private** hoặc **Public**.
3. **Tải toàn bộ tệp và thư mục** bên trong thư mục giải nén lên kho lưu trữ (nhớ bao gồm cả thư mục ẩn `.github/workflows/build-mobile.yml`).
   - Hoặc dùng lệnh Git trên máy tính:
     ```bash
     git init
     git add .
     git commit -m "Initial VnEdu Tools DNT Mobile"
     git branch -M main
     git remote add origin https://github.com/<ten-tai-khoan>/<ten-repo>.git
     git push -u origin main
     ```
4. Vào tab **Actions** trên GitHub → chọn workflow **Build Android APK & iOS IPA** (hoặc bấm nút **Run workflow** để chạy thủ công).
5. Chờ khoảng 5–8 phút để cả 2 tác vụ `Build Android (.apk)` và `Build iOS (.ipa unsigned)` báo tích xanh.
6. Kéo xuống mục **Artifacts** ở cuối trang chạy workflow để tải về:
   - **`VnEduToolsDNT-Android-APK`**: giải nén lấy file `VnEduToolsDNT-Android-Release.apk` → chép sang điện thoại Android và cài đặt trực tiếp.
   - **`VnEduToolsDNT-iOS-IPA`**: giải nén lấy file `VnEduToolsDNT-iOS-Unsigned.ipa` → cài lên iPhone/iPad bằng **Sideloadly**, **AltStore**, **TrollStore** hoặc **ESign** (không cần tài khoản Apple Developer trả phí).

## Mẹo sử dụng lần đầu
1. Mở ứng dụng → chuyển sang tab **Tài khoản** ở thanh dưới cùng → bấm **Thêm** để lưu tài khoản và mật khẩu vnEdu.
2. Bật sẵn **Tự động điền & đăng nhập SSO** và **Tự động vào mục "Giáo viên"**, sau đó bấm **Đăng nhập ngay**.
3. Khi đã vào trang Giáo viên, chuyển sang tab **Công cụ DNT** hoặc **Tác vụ nhanh** để sử dụng toàn bộ chức năng.
