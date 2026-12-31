# Danh mục API vnEdu v5 theo Chức năng (Đã lọc trùng)

- Tổng mẫu thô từ 4 lần quét: **449** → Sau lọc trùng còn **260 API duy nhất** (loại bỏ **189** bản trùng).
- Chia thành **12 nhóm chức năng** rõ ràng; nhóm Mầm non & đặc thù địa phương (TP.HCM, Tiền Giang, An Giang, Phú Thọ) tách riêng ở mục 12 để không làm rối quá trình tra cứu.

## Tóm tắt nhanh theo nhóm chức năng

| Mã nhóm | Chức năng | Gói VIP gợi ý | Số API duy nhất | READ | WRITE |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `01_auth_roles_rbac` | Đăng nhập, Phân quyền & Vai trò (RBAC) | **FREE** | 4 | 4 | 0 |
| `02_teacher_profile_hr` | Hồ sơ Giáo viên, Nhân sự & Nghỉ phép | **FREE** | 4 | 1 | 0 |
| `03_timetable_lbg` | Thời khóa biểu, Lịch báo giảng & KHCN | **GVBM** | 3 | 0 | 0 |
| `04_sdb_kyso` | Sổ đầu bài, Ký số (SmartCA/VNPT) & Học bạ số | **GVBM** | 44 | 14 | 13 |
| `05_gradebook_gvbm` | Sổ điểm, Cột điểm & Kiểm tra thiếu điểm GVBM | **GVBM** | 10 | 5 | 0 |
| `06_homeroom_gvcn` | Chủ nhiệm, Sơ kết, Nề nếp, Bán trú & Y tế | **GVCN** | 14 | 8 | 1 |
| `07_students_attendance` | Học sinh, Điểm danh, Ảnh HS & Miễn giảm | **GVCN** | 34 | 18 | 8 |
| `08_lesson_plans_gadt` | Giáo án điện tử (GAĐT) & Duyệt Tổ CM | **GVBM** | 2 | 1 | 0 |
| `09_bgh_monitoring_exams` | Giám sát BGH, Kỳ thi, Xét TN & Thống kê | **BGH** | 11 | 8 | 2 |
| `10_school_info_docs` | Lịch công tác, Công văn, Bảng tin & SMS | **FREE** | 1 | 1 | 0 |
| `11_system_backup_ai` | Hệ thống, CSDL ngành, Sao lưu & vnEdu AI | **ADMIN** | 75 | 20 | 4 |
| `12_other_preschool_local` | Mầm non & Tiện ích đặc thù địa phương (Tách riêng) | **OTHER** | 58 | 32 | 10 |

## 01_auth_roles_rbac — Đăng nhập, Phân quyền & Vai trò (RBAC) (4 API | Gói FREE)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `READ` | `app.core.phprbac.js.list_roles_of_site` | `app.core` | — |
| `READ` | `app.core.phprbac.serv.role.getListByParentId` | `app.core.phprbac` | role |
| `READ` | `app.core.phprbac.serv.userroles.getListRolesByUser` | `app.core.phprbac` | role, user_id |
| `READ` | `app.edu.tuyensinh10.js.thpt_permission` | `app.edu` | nam_hoc |

## 02_teacher_profile_hr — Hồ sơ Giáo viên, Nhân sự & Nghỉ phép (4 API | Gói FREE)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `OTHER` | `app.nghiphep.main` | `app.nghiphep.main` | — |
| `OTHER` | `app.otp.teacher` | `app.otp.teacher` | — |
| `OTHER` | `app.sotochuyenmon.main` | `app.sotochuyenmon.main` | — |
| `READ` | `vnedu.giaovien.api.getHoSoGV` | `vnedu.giaovien.api` | — |

## 03_timetable_lbg — Thời khóa biểu, Lịch báo giảng & KHCN (3 API | Gói GVBM)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `OTHER` | `app.outsource.kha.lichbaogiang.js.lich_bao_giang_kha` | `app.outsource.kha` | — |
| `OTHER` | `app.pcgd.js.phieudieutra.main` | `app.pcgd` | — |
| `OTHER` | `app.pcgd.serv.controller` | `app.pcgd.serv` | — |

## 04_sdb_kyso — Sổ đầu bài, Ký số (SmartCA/VNPT) & Học bạ số (44 API | Gói GVBM)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `READ` | `app.ca.bc.list_truong` | `app.ca` | — |
| `WRITE` | `app.core.phprbac.serv.userroles.assignRolesUser` | `app.core.phprbac` | nam_hoc |
| `OTHER` | `app.edu.backup.hocba` | `app.edu.backup` | — |
| `WRITE` | `app.edu.question_bank.js.design_struct` | `app.edu.question_bank` | — |
| `OTHER` | `app.kyso.hocba.js.dashboard_gcntn` | `app.kyso` | — |
| `OTHER` | `app.kyso.hocba.js.dashboard_sodiemtonghop` | `app.kyso` | nam_hoc |
| `READ` | `app.kyso.hocba.js.hoc_ba_dien_tu` | `app.kyso` | — |
| `WRITE` | `app.kyso.hocba.js.ket_chuyen_file` | `app.kyso.hocba` | — |
| `WRITE` | `app.kyso.hocba.js.ket_chuyen_file_sodiemtonghop` | `app.kyso.hocba` | — |
| `READ` | `app.kyso.hocba.js.view_file` | `app.kyso.hocba` | — |
| `WRITE` | `app.kyso.hocba.serv.ket_chuyen_file.getPcgdByLop` | `app.kyso.hocba` | nam_hoc |
| `WRITE` | `app.kyso.hocba.serv.ket_chuyen_file.getPcgdPresentByLop` | `app.kyso.hocba` | nam_hoc |
| `READ` | `app.kyso.hocba.serv.hoc_ba_dien_tu.danhSachKyMonPhu` | `app.kyso.hocba.serv.hoc_ba_dien_tu` | — |
| `WRITE` | `app.kyso.js.create_box` | `app.kyso.js` | — |
| `OTHER` | `app.kyso.js.software` | `app.kyso.js` | — |
| `WRITE` | `app.kyso.js.uploadChuKy` | `app.kyso.js` | — |
| `READ` | `app.kyso.js.view_file` | `app.kyso.js` | — |
| `READ` | `app.kyso.js.view_file_office` | `app.kyso.js` | — |
| `OTHER` | `app.kyso.lib.base64` | `app.kyso.lib` | — |
| `OTHER` | `app.kyso.lib.vnpt` | `app.kyso.lib` | — |
| `OTHER` | `app.kyso.main` | `app.kyso.main` | nam_hoc |
| `READ` | `app.kyso.serv.base.checkCredentials` | `app.kyso.serv` | — |
| `READ` | `app.kyso.serv.base.getModule` | `app.kyso.serv` | — |
| `READ` | `app.kyso.serv.file.checkFileKySo` | `app.kyso.serv` | — |
| `READ` | `app.kyso.serv.file.checkKetChuyen` | `app.kyso.serv` | — |
| `READ` | `app.kyso.serv.file.getFileKySo` | `app.kyso.serv` | — |
| `WRITE` | `app.kyso.serv.file.saveFileKetChuyen` | `app.kyso.serv` | — |
| `OTHER` | `app.kyso.serv.kysoit3.login` | `app.kyso.serv` | — |
| `WRITE` | `app.kyso.serv.mysign_base.sign` | `app.kyso.serv` | — |
| `WRITE` | `app.kyso.serv.mysign_base.upload` | `app.kyso.serv` | — |
| `READ` | `app.kyso.serv.phanquyen.checkSmp` | `app.kyso.serv` | — |
| `OTHER` | `app.kyso.serv.smartca.login` | `app.kyso.serv` | — |
| `READ` | `app.kyso.serv.vnptplugin.getLicense` | `app.kyso.serv` | — |
| `OTHER` | `app.sodaubai.main` | `app.sodaubai.main` | — |
| `OTHER` | `app.sodaubai_lop_ao.main` | `app.sodaubai_lop_ao.main` | — |
| `OTHER` | `app.sohoa_hocba.js.main` | `app.sohoa_hocba` | — |
| `OTHER` | `edu.gadt.templateKySoBcy` | `other` | — |
| `OTHER` | `edu.gadt.templateKySoIt3` | `other` | — |
| `WRITE` | `edu.gadt.templateKySoMySign` | `other` | — |
| `OTHER` | `edu.gadt.templateKySoPluginNew` | `other` | — |
| `OTHER` | `edu.gadt.templateKySoSmartCA` | `other` | — |
| `OTHER` | `edu.gadt.templateKySoVNPTCAPlugin` | `other` | — |
| `WRITE` | `edu.khcn.templateKySoMySign` | `other` | — |
| `READ` | `edu.khcn.templateKySoSmartCA` | `other` | — |

## 05_gradebook_gvbm — Sổ điểm, Cột điểm & Kiểm tra thiếu điểm GVBM (10 API | Gói GVBM)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `READ` | `app.diemtruong.service.schoolconfig.getDiemTruongByTruongId` | `app.diemtruong.service` | — |
| `READ` | `app.diemtruong.view.school` | `app.diemtruong.view` | — |
| `OTHER` | `app.edu.backup.diemmonhoctoantruong` | `app.edu.backup` | — |
| `READ` | `app.edu.backup.quidoidiemvnen.download` | `app.edu.backup` | — |
| `OTHER` | `app.edu.backup.quidoidiemvnen.merge` | `app.edu.backup` | nam_hoc |
| `OTHER` | `app.edu.backup.quidoidiemvnen.process` | `app.edu.backup` | nam_hoc |
| `OTHER` | `app.edu.backup.quidoidiemvnen.zipDiemVnentoTt58` | `app.edu.backup` | nam_hoc |
| `OTHER` | `app.edu.backup.sodiemtonghop` | `app.edu.backup` | — |
| `READ` | `app.edu.report.diemtblop12THPTQG.serv.diemTrungBinhLop12ThiTHPTQG.exportDiemTB` | `app.edu.report` | nam_hoc |
| `READ` | `app.outsource.hbh.service.sodiem_hbh_export.exportthcontroler` | `app.outsource.hbh` | — |

## 06_homeroom_gvcn — Chủ nhiệm, Sơ kết, Nề nếp, Bán trú & Y tế (14 API | Gói GVCN)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `READ` | `app.sochunhiem` | `app` | — |
| `OTHER` | `app.baoluchocduong.main` | `app.baoluchocduong.main` | — |
| `READ` | `app.nenep.main` | `app.nenep.main` | nam_hoc |
| `READ` | `app.qlbuaan.main` | `app.qlbuaan.main` | — |
| `OTHER` | `app.sochunhiem.main` | `app.sochunhiem.main` | — |
| `READ` | `app.sochunhiem.serv.base.checkQuyen` | `app.sochunhiem.serv` | — |
| `READ` | `app.sochunhiem.serv.exportExcelSoChuNhiem.exportExcel` | `app.sochunhiem.serv` | — |
| `WRITE` | `app.sochunhiem.serv.keHoach.saveKhoa` | `app.sochunhiem.serv` | khoi |
| `OTHER` | `app.sochunhiemTH.main` | `app.sochunhiemTH.main` | — |
| `READ` | `app.sochunhiemTH.serv.base.checkQuyen` | `app.sochunhiemTH.serv` | — |
| `READ` | `app.sochunhiemTH.serv.exportExcelTH.exportExcelTH` | `app.sochunhiemTH.serv` | — |
| `OTHER` | `app.sochunhiemlamdong.main` | `app.sochunhiemlamdong.main` | — |
| `OTHER` | `app.suckhoe.suc_khoe` | `app.suckhoe.suc_khoe` | — |
| `READ` | `app.yte.main` | `app.yte.main` | — |

## 07_students_attendance — Học sinh, Điểm danh, Ảnh HS & Miễn giảm (34 API | Gói GVCN)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `OTHER` | `app.album.album_anh` | `app.album.album_anh` | — |
| `OTHER` | `app.diemdanh.ly_so_nghi` | `app.diemdanh.ly_so_nghi` | nam_hoc |
| `OTHER` | `app.diemdanh.ly_so_nghi_excel` | `app.diemdanh.ly_so_nghi_excel` | khoi, nam_hoc |
| `OTHER` | `app.diemdanh.main` | `app.diemdanh.main` | — |
| `OTHER` | `app.edu.hocsinh.main` | `app.edu` | — |
| `READ` | `app.edu.diem_danh.diem_danh_van_tay.getDiemDanhThe` | `app.edu.diem_danh` | — |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.checkQuyenXuatExcel` | `app.edu.diem_danh` | — |
| `WRITE` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.deleteHocBuForMN` | `app.edu.diem_danh` | — |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportExcelBaoAnChoBe` | `app.edu.diem_danh` | khoi |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportExcelBaoAnChoBeDaChot` | `app.edu.diem_danh` | khoi |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportExcelThongKeBaoAnChoBe` | `app.edu.diem_danh` | khoi |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportMauExcelChuyenCan` | `app.edu.diem_danh` | lop_id, nam_hoc |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportMauExcelChuyenCanTamNghi` | `app.edu.diem_danh` | lop_id, nam_hoc |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportPDFChuyenCan` | `app.edu.diem_danh` | lop_id, nam_hoc |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportSodiemdanh` | `app.edu.diem_danh` | nam_hoc |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.exportSodiemdanhMoi` | `app.edu.diem_danh` | nam_hoc |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.getCauHinhHocThu7` | `app.edu.diem_danh` | — |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.getListHocBuForMN` | `app.edu.diem_danh` | nam_hoc |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.getLopBaoAn` | `app.edu.diem_danh` | — |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.getThangPPCTForDiemDanh` | `app.edu.diem_danh` | — |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.getTrangThaiChuyenCham` | `app.edu.diem_danh` | — |
| `WRITE` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.saveCauHinhHocThu7` | `app.edu.diem_danh` | — |
| `WRITE` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.saveChuyenCham` | `app.edu.diem_danh` | — |
| `WRITE` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.saveHocBuForMN` | `app.edu.diem_danh` | — |
| `WRITE` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.saveHocSinhTamNghiHoc` | `app.edu.diem_danh` | — |
| `OTHER` | `app.edu.diem_danh.mam_non.xuat_pdf_chuyen_can_mam_non` | `app.edu.diem_danh` | nam_hoc |
| `OTHER` | `app.edu.diem_danh.mam_non.xuat_pdf_mam_non` | `app.edu.diem_danh` | — |
| `WRITE` | `app.edu.hocsinh.hoc_sinh.deleteAnhHoSo` | `app.edu.hocsinh` | — |
| `WRITE` | `app.edu.hocsinh.hoc_sinh.uploadAnh` | `app.edu.hocsinh` | — |
| `WRITE` | `app.edu.hocsinh.uploadAnhHoSo` | `app.edu.hocsinh` | — |
| `OTHER` | `app.sochunhiem.serv.hocSinh` | `app.sochunhiem.serv` | — |
| `READ` | `app.sochunhiem.serv.hocSinh.getThongTinphanluongTongHop_Excel` | `app.sochunhiem.serv` | — |
| `READ` | `app.sochunhiem.serv.hocSinh.getThongTinphanluongTungLop_Excel` | `app.sochunhiem.serv` | — |
| `READ` | `app.yte.serv.suckhoe.thongKeXepLoaiTheLucHocSinh_Excel` | `app.yte.serv` | — |

## 08_lesson_plans_gadt — Giáo án điện tử (GAĐT) & Duyệt Tổ CM (2 API | Gói GVBM)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `OTHER` | `app.baitap.main` | `app.baitap.main` | — |
| `READ` | `app.moet.gadt.exportToExcel` | `app.moet.gadt` | nam_hoc |

## 09_bgh_monitoring_exams — Giám sát BGH, Kỳ thi, Xét TN & Thống kê (11 API | Gói BGH)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `READ` | `app.csdl.service.thongke` | `app.csdl.service` | nam_hoc, truong_id |
| `READ` | `app.csdl.service.thongke.thongke_tt25_so_lieu` | `app.csdl.service` | — |
| `OTHER` | `app.dashboard.js.dashboard` | `app.dashboard` | nam_hoc |
| `READ` | `app.edu.report.phongso.js.schoollist` | `app.edu` | — |
| `READ` | `app.edu.tuyensinh10.js.thpt_report1` | `app.edu` | nam_hoc |
| `READ` | `app.edu.tuyensinh10.js.thpt_report2` | `app.edu` | nam_hoc |
| `READ` | `app.nghiphepgv.thongkenhansu` | `app.nghiphepgv.thongkenhansu` | — |
| `READ` | `app.solienlac.js.report_thanh_toan_truong` | `app.solienlac` | — |
| `READ` | `app.thongkeappvnedu.main` | `app.thongkeappvnedu.main` | — |
| `WRITE` | `app.tsdc.service.common.syncTienIchKyThi` | `app.tsdc.service` | — |
| `WRITE` | `app.tsdc.service.common.updateKqhtTienIchKyThi` | `app.tsdc.service` | — |

## 10_school_info_docs — Lịch công tác, Công văn, Bảng tin & SMS (1 API | Gói FREE)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `READ` | `app.solienlac.serv.self_service.getTruongByHuyenAndCapHoc` | `app.solienlac.serv` | truong_id |

## 11_system_backup_ai — Hệ thống, CSDL ngành, Sao lưu & vnEdu AI (75 API | Gói ADMIN)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `WRITE` | `app.api.service.queue.createQueueGtel` | `app.api.service` | — |
| `OTHER` | `app.apis.main` | `app.apis.main` | nam_hoc |
| `OTHER` | `app.core.cm.js.cm_version` | `app.core` | — |
| `OTHER` | `app.core.diagioihanhchinh.js.confirmxa` | `app.core` | — |
| `READ` | `app.core.extpath.serv.extpath.getExtensionPath` | `app.core` | — |
| `READ` | `app.core.diagioihanhchinh.serv.diagioihanhchinh.getListTinh` | `app.core.diagioihanhchinh` | — |
| `READ` | `app.core.diagioihanhchinh.serv.diagioihanhchinh.getListXa` | `app.core.diagioihanhchinh` | — |
| `READ` | `app.core.diagioihanhchinh.serv.diagioihanhchinh.getListXaMoi` | `app.core.diagioihanhchinh` | — |
| `OTHER` | `app.cosovatchat.quanlycosovatchat.main` | `app.cosovatchat` | — |
| `OTHER` | `app.csdl.lib.metronic.index` | `app.csdl` | — |
| `OTHER` | `app.csdl.service.queue_push_request_to_moet.data_standard` | `app.csdl.service` | nam_hoc |
| `READ` | `app.csdl.service.queue_push_request_to_moet.getKhoiHocByCap2` | `app.csdl.service` | — |
| `READ` | `app.csdl.service.queue_push_request_to_moet.push` | `app.csdl.service` | — |
| `OTHER` | `app.csdl_lakehouse.main` | `app.csdl_lakehouse.main` | — |
| `OTHER` | `app.daythay.main` | `app.daythay.main` | — |
| `OTHER` | `app.dichvunhatruong.main` | `app.dichvunhatruong.main` | — |
| `OTHER` | `app.donthuoc.nhac_thuoc` | `app.donthuoc.nhac_thuoc` | — |
| `OTHER` | `app.dontratre.main` | `app.dontratre.main` | — |
| `OTHER` | `app.edu.backup.kqht` | `app.edu` | nam_hoc |
| `READ` | `app.edu.crosssale.js.service_customer_list` | `app.edu` | — |
| `OTHER` | `app.edu.crosssale.js.service_popup` | `app.edu` | — |
| `READ` | `app.edu.crosssale.service.register.getService` | `app.edu` | — |
| `READ` | `app.edu.giao_vien.view.quan_ly_nhan_su` | `app.edu` | — |
| `OTHER` | `app.edu.hethongchitieu.main` | `app.edu` | — |
| `OTHER` | `app.edu.hoanthanhchuongtrinh.js.hoan_thanh_chuong_trinh` | `app.edu` | — |
| `OTHER` | `app.edu.in_giay_khen.js.main` | `app.edu` | nam_hoc |
| `OTHER` | `app.edu.in_the_giao_vien.js.main` | `app.edu` | nam_hoc |
| `OTHER` | `app.edu.in_the_hoc_sinh.js.main` | `app.edu` | nam_hoc |
| `READ` | `app.edu.thituyentaptrung.js.kytuyensinh_list` | `app.edu` | — |
| `READ` | `app.edu.thituyentaptrung.js.kytuyensinh_truong_thcs_list` | `app.edu` | — |
| `OTHER` | `app.edu.tuyensinh10.js.thcs` | `app.edu` | nam_hoc |
| `OTHER` | `app.edu.tuyensinh10.js.tstudo` | `app.edu` | nam_hoc |
| `WRITE` | `app.edu.backup.xuat_bao_an.deleteFolder` | `app.edu.backup` | — |
| `READ` | `app.edu.backup.xuat_bao_an.download` | `app.edu.backup` | — |
| `OTHER` | `app.edu.backup.xuat_bao_an.process` | `app.edu.backup` | — |
| `OTHER` | `app.edu.backup.xuat_bao_an.zipWithName` | `app.edu.backup` | nam_hoc |
| `READ` | `app.edu.giao_vien.service.nhan_su.getDanhSach` | `app.edu.giao_vien` | — |
| `READ` | `app.edu.site_config.service.site_config.getConfigSiteByKey` | `app.edu.site_config` | nam_hoc |
| `WRITE` | `app.edu.tuyensinh10brvt.serv.tuyensinh10.saveTSTuDo` | `app.edu.tuyensinh10brvt` | — |
| `OTHER` | `app.gopy.main` | `app.gopy.main` | — |
| `OTHER` | `app.kdcl.main` | `app.kdcl.main` | — |
| `OTHER` | `app.nhanxet.main` | `app.nhanxet.main` | — |
| `OTHER` | `app.ott.connect_module` | `app.ott.connect_module` | — |
| `OTHER` | `app.outsource.kha.sotheodoitaisan.js.main` | `app.outsource` | — |
| `OTHER` | `app.phonghocngansach.main` | `app.phonghocngansach.main` | — |
| `OTHER` | `app.qlclb.main` | `app.qlclb.main` | nam_hoc |
| `OTHER` | `app.qldd.main` | `app.qldd.main` | — |
| `OTHER` | `app.qlht.main` | `app.qlht.main` | nam_hoc |
| `READ` | `app.qlkt.view.main` | `app.qlkt` | — |
| `OTHER` | `app.qlkt.css.font` | `app.qlkt.css` | — |
| `OTHER` | `app.qltp.main` | `app.qltp.main` | — |
| `OTHER` | `app.sctd.js.main` | `app.sctd` | — |
| `READ` | `app.smp.view.smp_new_version_view` | `app.smp` | nam_hoc |
| `OTHER` | `app.sodangbo.main` | `app.sodangbo.main` | — |
| `OTHER` | `app.sodangbo.main_gv` | `app.sodangbo.main_gv` | nam_hoc |
| `READ` | `app.sodangbo.serv.khoihoc.getHieuTruong` | `app.sodangbo.serv` | — |
| `OTHER` | `app.taisanthietbi.main` | `app.taisanthietbi.main` | — |
| `OTHER` | `app.thanhtoan.main` | `app.thanhtoan.main` | — |
| `OTHER` | `app.thptquocgia.main` | `app.thptquocgia.main` | — |
| `OTHER` | `app.tieuhoc.sokhdh.main` | `app.tieuhoc` | — |
| `OTHER` | `app.tintuc.main` | `app.tintuc.main` | — |
| `READ` | `app.tsdc.view.main_site` | `app.tsdc` | nam_hoc, role |
| `OTHER` | `app.tvs.main` | `app.tvs.main` | — |
| `OTHER` | `app.ux.ComboColumn` | `app.ux.ComboColumn` | — |
| `OTHER` | `app.video.main` | `app.video.main` | — |
| `OTHER` | `app.vneduai.js.quan_ly_tu_van_ai` | `app.vneduai` | — |
| `OTHER` | `app.vneduai.js.chon_loc_ket_qua_tu_van` | `app.vneduai.js` | — |
| `OTHER` | `app.vneduai.js.danhsach_data_finetune` | `app.vneduai.js` | — |
| `READ` | `app.vneduai.js.list_prompt_ai` | `app.vneduai.js` | — |
| `OTHER` | `app.vneduai.js.quan_ly_prompt_ai` | `app.vneduai.js` | — |
| `OTHER` | `app.vneduai.js.tu_van_ai` | `app.vneduai.js` | — |
| `OTHER` | `app.vneid.dong_bo_vneid_giao_vien` | `app.vneid.dong_bo_vneid_giao_vien` | — |
| `OTHER` | `app.vneid.thong_tin_tai_khoan` | `app.vneid.thong_tin_tai_khoan` | — |
| `WRITE` | `/v5/app/thongbao/js/config_ckeditor_2.js` | `v5/app` | — |
| `READ` | `vnedu.vn` | `vnedu` | — |

## 12_other_preschool_local — Mầm non & Tiện ích đặc thù địa phương (Tách riêng) (58 API | Gói OTHER)

| Loại | Endpoint | Module | Tham số gợi ý |
| :---: | :--- | :--- | :--- |
| `READ` | `app.csdl_tphcm.edu_hcm.service.Tk_theo_khoang_diem.viewExcelNu` | `app.csdl_tphcm.edu_hcm` | — |
| `WRITE` | `app.csdl_tphcm.edu_hcm.service.sll_gui_sms.export_gui_thong_bao_rieng` | `app.csdl_tphcm.edu_hcm` | — |
| `READ` | `app.csdl_tphcm.edu_hcm.service.so_diem_hcm_export.exportSodiemTonghopWord` | `app.csdl_tphcm.edu_hcm` | lop_id, nam_hoc |
| `READ` | `app.csdl_tphcm.edu_hcm.service.so_diem_hcm_export.export_tk_tong_hop` | `app.csdl_tphcm.edu_hcm` | nam_hoc |
| `READ` | `app.csdl_tphcm.edu_hcm.service.so_diem_hcm_export.export_tk_tong_hop_xlsx` | `app.csdl_tphcm.edu_hcm` | nam_hoc |
| `READ` | `app.csdl_tphcm.edu_hcm.view.export_pcgd` | `app.csdl_tphcm.edu_hcm` | — |
| `WRITE` | `app.csdl_tphcm.edu_hcm.view.import_pcgd` | `app.csdl_tphcm.edu_hcm` | — |
| `READ` | `app.csdl_tphcm.report.service.exam.candidates_room_hcm.exportPDFMauSBD` | `app.csdl_tphcm.report` | — |
| `READ` | `app.csdl_tphcm.report.service.exam.exportCandidates` | `app.csdl_tphcm.report` | — |
| `READ` | `app.csdl_tphcm.v3.service.chuyentruong.getMaInChuyenTruongService` | `app.csdl_tphcm.v3` | hoc_sinh_id |
| `READ` | `app.csdl_tphcm.v3.service.connect.getMoetTruong` | `app.csdl_tphcm.v3` | — |
| `WRITE` | `app.csdl_tphcm.v3.service.hoc_sinh.import` | `app.csdl_tphcm.v3` | — |
| `WRITE` | `app.csdl_tphcm.v3.view.edit_candidates_room` | `app.csdl_tphcm.v3` | — |
| `READ` | `app.csdl_tphcm.v3.view.in_giay_ct` | `app.csdl_tphcm.v3` | — |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.export_diemdanh_mamnon_pdf_ca_nam` | `app.edu.diem_danh` | nam_hoc |
| `READ` | `app.edu.diem_danh.mam_non.diem_danh_mam_non.getListHocSinhMamNonHocT7` | `app.edu.diem_danh` | khoi |
| `OTHER` | `app.mamnon.hoanthanhmamnon.js.hoan_thanh_mam_non` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.hoatdongmn.js.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sobengoan.js.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sochatluong.chon_mau` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sochatluong.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sokehoach.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sonuoiduongchamsoc.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sotheodoichatluong.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sotonghoplophoc.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.theodoinhomlopmauvlg.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.theodoitredenlop.main` | `app.mamnon` | — |
| `OTHER` | `app.mamnon.sochatluong.sodaklak.js.dongbodiemdanh` | `app.mamnon.sochatluong` | — |
| `OTHER` | `app.mamnon.sochatluong.sodaklak.js.html.baoanchobe` | `app.mamnon.sochatluong` | nam_hoc |
| `READ` | `app.mamnon.sochatluong.sodaklak.js.html.thongkebaoanchobe` | `app.mamnon.sochatluong` | nam_hoc |
| `READ` | `app.mamnon.sochatluong.sodaklak.serv.theodoitre.checkQuyenDongBoToanTruong` | `app.mamnon.sochatluong` | — |
| `OTHER` | `app.mamnon.sochatluong.sodaklak.serv.theodoitre.chotDsHocSinhBaoAn` | `app.mamnon.sochatluong` | — |
| `WRITE` | `app.mamnon.sochatluong.sodaklak.serv.theodoitre.save` | `app.mamnon.sochatluong` | — |
| `READ` | `app.outsource.agg.service.so_diem_export.checkMonhocbyGvbm` | `app.outsource.agg` | nam_hoc, truong_id |
| `READ` | `app.outsource.agg.service.so_diem_export.export_th_agg_controller` | `app.outsource.agg` | nam_hoc |
| `READ` | `app.outsource.pto.service.thongke.thongke_mamnon_tt24.reportDnMamnon` | `app.outsource.pto` | — |
| `READ` | `app.outsource.pto.service.thongke.thongke_mamnon_tt24.reportGnMamnon` | `app.outsource.pto` | truong_id |
| `READ` | `app.outsource.tgg.module.exam.export.exportBangGhiTen` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.module.exam.export.exportDSThiHsgTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.module.exam.export.exportTienBoiDuongHSG` | `app.outsource.tgg` | — |
| `OTHER` | `app.outsource.tgg.module.exam.hocsinhgioi.bosungthisinh` | `app.outsource.tgg` | — |
| `WRITE` | `app.outsource.tgg.module.exam.hocsinhgioi.editdiadiemthi` | `app.outsource.tgg` | — |
| `WRITE` | `app.outsource.tgg.module.exam.hocsinhgioi.importDSThiSinh` | `app.outsource.tgg` | — |
| `OTHER` | `app.outsource.tgg.module.exam.hocsinhgioi.intheduthibyso` | `app.outsource.tgg` | nam_hoc |
| `WRITE` | `app.outsource.tgg.module.exam.hocsinhgioi.sgdDuyetPhucKhao` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportBangGhiTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportDSPhucKhaoEncryptTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportDSPhucKhaoTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportDSThiHocSinhGioiMaHoaTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportDSThiHocSinhGioiTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportPhieuThuBaiTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportTemplateNhapDSThiSinhTHCS` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportThongKePhongThiTGG` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportThongKePhucKhao` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.export.exportTongHopTGG` | `app.outsource.tgg` | — |
| `WRITE` | `app.outsource.tgg.service.exam.hocsinhgioi.checkStatusDuyetThiSinh` | `app.outsource.tgg` | — |
| `READ` | `app.outsource.tgg.service.exam.hocsinhgioi.getPhongThi` | `app.outsource.tgg` | — |
| `WRITE` | `app.outsource.tgg.service.exam.hocsinhgioi.saveSbdPhongThiHsg` | `app.outsource.tgg` | — |
