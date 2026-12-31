/// Danh mục chuẩn hóa & KHÔNG TRÙNG LẶP các endpoint vnEdu v5 theo nhóm chức năng.
/// Nguồn chuẩn từ `docs/VNEDU_API_BY_FUNCTION.json` — dùng chung toàn app để tránh gọi sai hoặc lặp URL.
class VnEduApiEndpoints {
  VnEduApiEndpoints._();

  // 1. Đăng nhập, Phân quyền & Vai trò (RBAC)
  static const String rbacListRolesOfSite = 'app.core.phprbac.js.list_roles_of_site';
  static const String rbacCheckPerm = 'app.core.phprbac.js.check_perm';
  static const String coreUserInfo = 'app.core.user.info';

  // 2. Hồ sơ Giáo viên, Nhân sự & Nghỉ phép
  static const String teacherHoSoGv = 'vnedu.giaovien.api.getHoSoGV';
  static const String modHoSoNhanSu = 'Module.Edu.Teacher.Info';
  static const String modNghiPhepNs = 'app.nghiphepgv.thongkenhansu';

  // 3. Thời khóa biểu, Lịch báo giảng & KHCN
  static const String modKhcn = 'module.edu.khcn.Main';

  // 4. Sổ đầu bài, Ký số (SmartCA/VNPT) & Học bạ số
  static const String kySoSignList = 'app.kyso.serv.get_list';
  static const String kySoHocBaList = 'app.kyso.hocba.js.hoc_ba_dien_tu';
  static const String kySoSmartCaCheck = 'app.kyso.serv.check_smartca';
  static const String modHocBaSo = 'app.kyso.hocba.js.hoc_ba_dien_tu';

  // 5. Sổ điểm, Cột điểm & Kiểm tra thiếu điểm GVBM
  static const String modCauHinhCotDiem = 'MyDesktop.Edu.cau_hinh_cot_diem.Cau_hinh_cot_diem';
  static const String modThiLai = 'MyDesktop.Edu.Report.Hs_thi_lai';

  // 6. Chủ nhiệm, Sơ kết, Nề nếp, Bán trú & Y tế
  static const String soChuNhiemGet = 'app.sochunhiem.serv.get_data';
  static const String modNeNep = 'app.nenep.main';
  static const String modBaoAnBanTru = 'app.qlbuaan.main';
  static const String modYTe = 'app.yte.main';

  // 7. Học sinh, Điểm danh, Ảnh HS & Miễn giảm
  static const String diemDanhGetList = 'app.edu.diem_danh.get_list';
  static const String diemDanhSave = 'app.edu.diem_danh.save';
  static const String modMienGiamHs = 'MyDesktop.Edu.Mien_Giam.List_MienGiam_ByHs';
  static const String modChuyenLop = 'MyDesktop.Edu.Chuyen_Lop.List';
  static const String modNghiHoc = 'MyDesktop.Edu.Nghi_Hoc.List';
  static const String modCopyLop = 'MyDesktop.Edu.Copy_Lop.List';

  // 8. Giáo án điện tử (GAĐT) & Duyệt Tổ CM
  static const String modBaiTap = 'app.baitap.main';

  // 9. Giám sát BGH, Kỳ thi, Xét TN & Thống kê
  static const String modKyThi = 'MyDesktop.Exam.Examinations.List';
  static const String modXetTnThcs = 'MyDesktop.Edu.XetTotNghiep.THCS.TsList';

  // 10. Lịch công tác, Công văn, Bảng tin & SMS
  static const String modLichCongTac = 'Module.Edu.Lich_Cong_Tac_Tuan.Lich_Cong_Tac_User';
  static const String modLichCongTacBgh = 'Module.Edu.Lich_Cong_Tac_Tuan.Lich_Cong_Tac';
  static const String modVanBanSearch = 'MyDesktop.Edu.Vb_Search.List';
  static const String modVanBanPublish = 'MyDesktop.Edu.Vb_Publish.List';
  static const String modBangTin = 'MyDesktop.Edu.Thong_Bao.List';
  static const String modUyQuyenSms = 'MyDesktop.Edu.GuiSMS.Uy_Quyen';
}
