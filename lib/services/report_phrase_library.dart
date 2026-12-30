/// Thư viện lời văn báo cáo hành chính giáo dục chuẩn Nghị định 30/2020/NĐ-CP
/// và văn bản ngành GD&ĐT cập nhật 2026 (TT 15/2026/TT-BGDĐT, TT 99/2026/TT-BGDĐT,
/// TT 21/2025/TT-BGDĐT, NĐ 161/2026/NĐ-CP, TT 22/2021/TT-BGDĐT, Luật Nhà giáo 73/2025/QH15).
class ReportPhraseItem {
  final String title;
  final String text;
  final String tag; // 'Chung' | 'BGH' | 'TCM' | 'GVCN' | 'GVBM'

  const ReportPhraseItem({
    required this.title,
    required this.text,
    this.tag = 'Chung',
  });
}

class ReportPhraseCategory {
  final String key;
  final String name;
  final String description;
  final List<ReportPhraseItem> items;

  const ReportPhraseCategory({
    required this.key,
    required this.name,
    required this.description,
    required this.items,
  });
}

class ReportPhraseLibrary {
  static const List<ReportPhraseCategory> categories = [
    // 1. MỞ ĐẦU & CĂN CỨ PHÁP LÝ
    ReportPhraseCategory(
      key: 'mo_dau_can_cu',
      name: '1. Mở đầu & Căn cứ pháp lý',
      description: 'Câu mở đầu chuẩn hành chính theo Thông tư, Nghị định 2026',
      items: [
        ReportPhraseItem(
          title: 'Mở đầu Báo cáo Sơ kết / Tổng kết trường (TT 15/2026)',
          tag: 'BGH',
          text:
              'Thực hiện Thông tư số 15/2026/TT-BGDĐT ngày 24/3/2026 của Bộ trưởng Bộ Giáo dục và Đào tạo ban hành Điều lệ trường tiểu học, trường trung học cơ sở, trường trung học phổ thông và trường phổ thông có nhiều cấp học; căn cứ Kế hoạch thực hiện nhiệm vụ năm học của nhà trường và hướng dẫn của cơ quan quản lý cấp trên, nhà trường báo cáo kết quả thực hiện nhiệm vụ như sau:',
        ),
        ReportPhraseItem(
          title: 'Mở đầu Báo cáo chế độ làm việc & dạy thêm giờ (TT 99/2026 & TT 21/2025)',
          tag: 'BGH',
          text:
              'Căn cứ Luật Nhà giáo số 73/2025/QH15; Thông tư số 99/2026/TT-BGDĐT ngày 30/11/2026 của Bộ Giáo dục và Đào tạo quy định chế độ làm việc đối với giáo viên phổ thông; Thông tư số 21/2025/TT-BGDĐT ngày 23/9/2025 quy định chế độ trả tiền lương dạy thêm giờ đối với nhà giáo trong các cơ sở giáo dục công lập và Nghị định số 161/2026/NĐ-CP của Chính phủ quy định mức lương cơ sở, nhà trường báo cáo tình hình phân công chuyên môn, định mức tiết dạy và thực hiện chế độ làm việc như sau:',
        ),
        ReportPhraseItem(
          title: 'Mở đầu Báo cáo công tác tháng / định kỳ',
          tag: 'BGH',
          text:
              'Thực hiện chương trình công tác tháng và sự chỉ đạo trực tiếp của Ủy ban nhân dân xã (qua Phòng Văn hóa - Xã hội), Ban Giám hiệu nhà trường báo cáo tình hình tổ chức các hoạt động giáo dục, quản lý đội ngũ, duy trì sĩ số học sinh và kết quả thực hiện các nhiệm vụ trọng tâm trong kỳ như sau:',
        ),
        ReportPhraseItem(
          title: 'Mở đầu Báo cáo Tổ chuyên môn (theo TT 15/2026 & CV 5512)',
          tag: 'TCM',
          text:
              'Căn cứ Kế hoạch giáo dục nhà trường và Kế hoạch hoạt động chuyên môn của Tổ; thực hiện quy định về sinh hoạt tổ chuyên môn theo Thông tư số 15/2026/TT-BGDĐT và Công văn số 5512/BGDĐT-GDTrH về xây dựng và tổ chức thực hiện kế hoạch giáo dục, Tổ chuyên môn kính báo cáo Ban Giám hiệu kết quả triển khai nhiệm vụ như sau:',
        ),
        ReportPhraseItem(
          title: 'Mở đầu Báo cáo Giáo viên chủ nhiệm',
          tag: 'GVCN',
          text:
              'Thực hiện Kế hoạch công tác chủ nhiệm lớp năm học và sự phân công của Ban Giám hiệu nhà trường, Giáo viên chủ nhiệm lớp báo cáo tình hình sĩ số, chuyên cần, nề nếp, kết quả học tập và rèn luyện của học sinh trong kỳ như sau:',
        ),
        ReportPhraseItem(
          title: 'Mở đầu Báo cáo Giáo viên bộ môn (TT 22/2021)',
          tag: 'GVBM',
          text:
              'Thực hiện kế hoạch giảng dạy bộ môn năm học và quy định về đánh giá học sinh theo Thông tư số 22/2021/TT-BGDĐT của Bộ Giáo dục và Đào tạo, cá nhân giáo viên kính báo cáo Ban Giám hiệu và Tổ chuyên môn kết quả thực hiện chương trình và chất lượng bộ môn phụ trách như sau:',
        ),
        ReportPhraseItem(
          title: 'Mở đầu Báo cáo Chuyển đổi số & Hồ sơ điện tử',
          tag: 'BGH',
          text:
              'Thực hiện nhiệm vụ chuyển đổi số trong quản trị nhà trường, triển khai học bạ số, sổ đầu bài điện tử, kế hoạch bài dạy và ký số hồ sơ giáo dục trên nền tảng vnEdu theo đúng quy định của Bộ Giáo dục và Đào tạo, nhà trường báo cáo tình hình và kết quả triển khai như sau:',
        ),
      ],
    ),

    // 2. ĐẶC ĐIỂM TÌNH HÌNH & THUẬN LỢI
    ReportPhraseCategory(
      key: 'dac_diem_thuan_loi',
      name: '2. Đặc điểm tình hình & Thuận lợi',
      description: 'Mô tả bối cảnh nhà trường, đội ngũ, sự quan tâm của địa phương',
      items: [
        ReportPhraseItem(
          title: 'Thuận lợi về chỉ đạo & đoàn kết nội bộ',
          tag: 'BGH',
          text:
              '- Nhà trường luôn nhận được sự quan tâm lãnh đạo, chỉ đạo sát sao của cấp ủy Đảng, chính quyền địa phương, cơ quan quản lý giáo dục các cấp cùng sự đồng hành tích cực của Ban đại diện cha mẹ học sinh.\n- Tập thể cán bộ quản lý, giáo viên, nhân viên đoàn kết, thống nhất cao, có tinh thần trách nhiệm, tâm huyết với nghề và nghiêm túc chấp hành kỷ cương, nề nếp trường học.',
        ),
        ReportPhraseItem(
          title: 'Thuận lợi đặc thù vùng cao / bán trú / dân tộc',
          tag: 'BGH',
          text:
              '- Đội ngũ cán bộ, giáo viên có kinh nghiệm công tác tại địa bàn vùng cao, am hiểu phong tục tập quán địa phương, nhiệt tình bám lớp, bám bản, kiên trì vận động học sinh ra lớp và chăm lo đời sống học sinh bán trú.\n- Các chế độ, chính sách hỗ trợ học sinh dân tộc thiểu số, học sinh bán trú được triển khai kịp thời, đúng đối tượng, tạo điều kiện quan trọng giúp duy trì ổn định tỷ lệ chuyên cần.',
        ),
        ReportPhraseItem(
          title: 'Thuận lợi về chuyển đổi số & ứng dụng CNTT',
          tag: 'Chung',
          text:
              '- Cơ sở hạ tầng công nghệ thông tin từng bước được đầu tư, 100% giáo viên có kỹ năng sử dụng phần mềm quản lý giáo dục vnEdu, thực hiện ký số hồ sơ điện tử, khai thác học liệu số và ứng dụng công nghệ số vào đổi mới phương pháp dạy học.',
        ),
        ReportPhraseItem(
          title: 'Thuận lợi của Tổ chuyên môn',
          tag: 'TCM',
          text:
              '- Thành viên trong tổ cơ bản đạt chuẩn và trên chuẩn về trình độ đào tạo, có ý thức tự học, tự bồi dưỡng, sẵn sàng chia sẻ kinh nghiệm giảng dạy, hỗ trợ nhau trong xây dựng kế hoạch bài dạy và đổi mới kiểm tra, đánh giá theo định hướng phát triển phẩm chất, năng lực học sinh.',
        ),
        ReportPhraseItem(
          title: 'Thuận lợi của lớp chủ nhiệm',
          tag: 'GVCN',
          text:
              '- Đa số học sinh trong lớp ngoan, lễ phép, có ý thức chấp hành nội quy nhà trường và tích cực tham gia các hoạt động tập thể, phong trào thi đua.\n- Ban cán sự lớp năng động, gương mẫu; đa số phụ huynh phối hợp tốt với giáo viên chủ nhiệm qua nhóm liên lạc để kịp thời nắm bắt tình hình học tập, rèn luyện của con em.',
        ),
      ],
    ),

    // 3. KHÓ KHĂN, THÁCH THỨC
    ReportPhraseCategory(
      key: 'dac_diem_kho_khan',
      name: '3. Khó khăn & Thách thức',
      description: 'Trình bày khó khăn khách quan về CSVC, địa bàn, đội ngũ, phụ huynh',
      items: [
        ReportPhraseItem(
          title: 'Khó khăn về địa bàn & đời sống phụ huynh',
          tag: 'BGH',
          text:
              '- Địa bàn tuyển sinh rộng, giao thông đi lại ở một số thôn/bản còn khó khăn, nhất là vào mùa mưa lũ; đời sống kinh tế của một bộ phận nhân dân còn hạn chế.\n- Một số phụ huynh đi làm ăn xa, gửi con cho ông bà hoặc người thân chăm sóc nên việc phối hợp quản lý, đôn đốc học sinh tự học ở nhà có thời điểm chưa thường xuyên.',
        ),
        ReportPhraseItem(
          title: 'Khó khăn về cơ sở vật chất & thiết bị dạy học',
          tag: 'BGH',
          text:
              '- Cơ sở vật chất, phòng học bộ môn và thiết bị dạy học thực hành theo Chương trình giáo dục phổ thông 2018 ở một số môn còn thiếu hoặc đã xuống cấp, ảnh hưởng nhất định đến việc tổ chức các tiết thực hành, thí nghiệm và hoạt động giáo dục STEM.',
        ),
        ReportPhraseItem(
          title: 'Khó khăn về cơ cấu đội ngũ giáo viên',
          tag: 'BGH',
          text:
              '- Cơ cấu giáo viên giữa các bộ môn chưa thật sự đồng đều, còn tình trạng thiếu cục bộ giáo viên ở một số môn đặc thù, khiến nhà trường phải bố trí giáo viên dạy kiêm nhiệm hoặc tăng tiết để bảo đảm hoàn thành chương trình đúng tiến độ.',
        ),
        ReportPhraseItem(
          title: 'Khó khăn về trình độ học sinh đầu vào',
          tag: 'TCM',
          text:
              '- Chất lượng nhận thức của học sinh không đồng đều; một bộ phận học sinh còn hổng kiến thức nền tảng, kỹ năng diễn đạt tiếng Việt và phương pháp tự học còn hạn chế, đòi hỏi giáo viên phải dành nhiều thời gian phân hóa đối tượng và phụ đạo ngoài giờ.',
        ),
        ReportPhraseItem(
          title: 'Khó khăn trong công tác chủ nhiệm lớp',
          tag: 'GVCN',
          text:
              '- Một số em học sinh còn ham chơi, chưa tự giác chuẩn bị bài trước khi đến lớp hoặc nghỉ học rải rác vào thời điểm mùa vụ; việc giữ liên lạc với một vài gia đình ở khu vực sóng điện thoại yếu còn gặp trở ngại.',
        ),
      ],
    ),

    // 4. QUY MÔ, SĨ SỐ & CHUYÊN CẦN
    ReportPhraseCategory(
      key: 'quy_mo_si_so',
      name: '4. Quy mô, Sĩ số & Chuyên cần',
      description: 'Đánh giá công tác duy trì sĩ số, điểm danh, phòng chống bỏ học',
      items: [
        ReportPhraseItem(
          title: 'Đánh giá duy trì sĩ số ổn định',
          tag: 'BGH',
          text:
              '- Nhà trường triển khai nghiêm túc công tác điểm danh đầu buổi hằng ngày, cập nhật kịp thời tình hình biến động sĩ số lên hệ thống quản lý; phân công giáo viên chủ nhiệm phối hợp chặt chẽ với trưởng bản, chi hội phụ huynh và chính quyền địa phương đến tận gia đình tuyên truyền, vận động học sinh có nguy cơ nghỉ học quay trở lại lớp.',
        ),
        ReportPhraseItem(
          title: 'Giải pháp nâng cao tỷ lệ chuyên cần',
          tag: 'GVCN',
          text:
              '- Thực hiện điểm danh chặt chẽ từng buổi học, ghi nhận rõ lý do nghỉ có phép, không phép; kịp thời trao đổi trực tiếp với gia đình ngay trong ngày đối với các trường hợp học sinh vắng mặt không lý do, đồng thời phân công đôi bạn cùng tiến kèm cặp giúp học sinh theo kịp bài học.',
        ),
        ReportPhraseItem(
          title: 'Công tác quản lý học sinh bán trú',
          tag: 'BGH',
          text:
              '- Thực hiện đầy đủ, công khai, minh bạch chế độ ăn ở, sinh hoạt cho học sinh bán trú; duy trì nề nếp tự học buổi tối có giáo viên trực hướng dẫn, bảo đảm vệ sinh an toàn thực phẩm, an ninh trật tự và phòng chống dịch bệnh trong khu nội trú/bán trú.',
        ),
      ],
    ),

    // 5. CHUYÊN MÔN & ĐỔI MỚI DẠY HỌC
    ReportPhraseCategory(
      key: 'chuyen_mon_day_hoc',
      name: '5. Thực hiện chương trình & Đổi mới dạy học',
      description: 'CTGDPT 2018, STEM, AI/năng lực số, dạy học phân hóa',
      items: [
        ReportPhraseItem(
          title: 'Thực hiện nghiêm túc CTGDPT 2018',
          tag: 'BGH',
          text:
              '- Nhà trường tổ chức thực hiện nghiêm túc, linh hoạt kế hoạch giáo dục theo đúng khung thời gian năm học; bảo đảm dạy đủ, đúng phân phối chương trình ở tất cả các môn học và hoạt động giáo dục, không cắt xén chương trình.',
        ),
        ReportPhraseItem(
          title: 'Đổi mới phương pháp, STEM & năng lực số',
          tag: 'TCM',
          text:
              '- Đẩy mạnh đổi mới phương pháp dạy học theo hướng phát huy tính tích cực, chủ động, sáng tạo của học sinh; lồng ghép hiệu quả giáo dục STEM/STEAM, giáo dục kỹ năng sống, phát triển năng lực số và ứng dụng công nghệ trí tuệ nhân tạo (AI) phù hợp trong thiết kế học liệu và tổ chức hoạt động học tập.',
        ),
        ReportPhraseItem(
          title: 'Đổi mới kiểm tra, đánh giá theo TT 22/2021',
          tag: 'TCM',
          text:
              '- Công tác kiểm tra, đánh giá thường xuyên và định kỳ được thực hiện nghiêm túc, khách quan, đúng quy trình theo Thông tư số 22/2021/TT-BGDĐT; xây dựng ma trận, bản đặc tả đề kiểm tra sát chuẩn yêu cầu cần đạt, chú trọng đánh giá vì sự tiến bộ của học sinh.',
        ),
        ReportPhraseItem(
          title: 'Thực hiện chương trình của GVBM',
          tag: 'GVBM',
          text:
              '- Thực hiện đầy đủ, đúng tiến độ kế hoạch dạy học và phân phối chương trình môn học; chuẩn bị kế hoạch bài dạy chu đáo theo Công văn 5512, sử dụng hiệu quả đồ dùng, thiết bị dạy học và học liệu điện tử trong từng tiết lên lớp.',
        ),
      ],
    ),

    // 6. CHẤT LƯỢNG GIÁO DỤC
    ReportPhraseCategory(
      key: 'chat_luong_giao_duc',
      name: '6. Đánh giá Chất lượng giáo dục',
      description: 'Nhận xét kết quả học tập, rèn luyện, mũi nhọn & đại trà',
      items: [
        ReportPhraseItem(
          title: 'Đánh giá chất lượng giáo dục toàn diện',
          tag: 'BGH',
          text:
              '- Chất lượng giáo dục đại trà tiếp tục được duy trì ổn định và có bước chuyển biến tích cực; tỷ lệ học sinh đạt mức Tốt và Khá về kết quả học tập và rèn luyện bám sát chỉ tiêu kế hoạch năm học đề ra; tỷ lệ học sinh Chưa đạt từng bước được kéo giảm thông qua các giải pháp phụ đạo sát đối tượng.',
        ),
        ReportPhraseItem(
          title: 'Công tác bồi dưỡng HSG & phụ đạo HS chưa đạt',
          tag: 'TCM',
          text:
              '- Tổ chuyên môn đã chủ động phân loại đối tượng học sinh ngay từ đầu kỳ, xây dựng kế hoạch bồi dưỡng học sinh năng khiếu, học sinh giỏi dự thi các cấp; đồng thời lập danh sách học sinh còn hạn chế về kiến thức để phân công giáo viên phụ đạo, kèm cặp nâng cao chất lượng thực chất.',
        ),
        ReportPhraseItem(
          title: 'Nhận xét chất lượng bộ môn phụ trách',
          tag: 'GVBM',
          text:
              '- Qua thống kê điểm kiểm tra thường xuyên, giữa kỳ và cuối kỳ, đa số học sinh nắm được kiến thức cơ bản và vận dụng giải quyết các bài tập thực tiễn; các trường hợp học sinh có kết quả chưa đạt đã được giáo viên phân tích nguyên nhân cụ thể, trao đổi với GVCN và có lộ trình ôn tập, kiểm tra lại phù hợp.',
        ),
      ],
    ),

    // 7. HỒ SƠ ĐIỆN TỬ, KÝ SỐ & CHUYỂN ĐỔI SỐ
    ReportPhraseCategory(
      key: 'ho_so_chuyen_doi_so',
      name: '7. Hồ sơ điện tử, Ký số & Chuyển đổi số',
      description: 'vnEdu, Học bạ số, SĐB điện tử, LBG, Giáo án ký số',
      items: [
        ReportPhraseItem(
          title: 'Triển khai đồng bộ hồ sơ số trên vnEdu',
          tag: 'BGH',
          text:
              '- Nhà trường triển khai đồng bộ hệ thống hồ sơ sổ sách điện tử trên nền tảng vnEdu bao gồm: Học bạ số, Sổ theo dõi và đánh giá học sinh, Sổ đầu bài điện tử, Lịch báo giảng và Kế hoạch bài dạy ký số; giảm thiểu hồ sơ giấy, bảo đảm tính minh bạch, kịp thời và thuận tiện trong công tác kiểm tra, giám sát.',
        ),
        ReportPhraseItem(
          title: 'Kỷ luật ký số SĐB & nộp duyệt Giáo án',
          tag: 'TCM',
          text:
              '- Thường xuyên đôn đốc, nhắc nhở giáo viên thực hiện ghi và ký Sổ đầu bài đúng thời gian quy định trong ngày/tuần; nộp Kế hoạch bài dạy (Giáo án) đúng hạn để Tổ trưởng chuyên môn kiểm tra, nhận xét và Ban Giám hiệu phê duyệt ký số trước khi lên lớp.',
        ),
        ReportPhraseItem(
          title: 'Đảm bảo an toàn thông tin & dữ liệu ngành',
          tag: 'BGH',
          text:
              '- Thực hiện cập nhật, đồng bộ đầy đủ dữ liệu cơ sở dữ liệu ngành giáo dục (CSDL ngành), bảo mật tài khoản định danh và chữ ký số cá nhân của 100% cán bộ, giáo viên theo đúng quy định về an toàn thông tin.',
        ),
      ],
    ),

    // 8. ĐỘI NGŨ, PCCM, TKB & CHẾ ĐỘ THỪA/THIẾU GIỜ
    ReportPhraseCategory(
      key: 'doi_ngu_che_do_gio',
      name: '8. Đội ngũ, PCCM, TKB & Chế độ làm việc',
      description: 'TT 99/2026, TT 21/2025, NĐ 161/2026, dạy thay, nâng lương',
      items: [
        ReportPhraseItem(
          title: 'Phân công chuyên môn & xây dựng TKB khoa học',
          tag: 'BGH',
          text:
              '- Công tác phân công chuyên môn được thực hiện công khai, dân chủ, đúng năng lực, sở trường đào tạo và bảo đảm định mức tiết dạy theo Thông tư số 99/2026/TT-BGDĐT; Thời khóa biểu được sắp xếp khoa học, hợp lý, hạn chế tối đa tiết trống và đáp ứng tốt điều kiện tổ chức dạy học của nhà trường.',
        ),
        ReportPhraseItem(
          title: 'Quản lý dạy thay & tính trả tiền lương dạy thêm giờ',
          tag: 'BGH',
          text:
              '- Nhà trường theo dõi chặt chẽ lịch dạy thay, dạy bù khi có giáo viên nghỉ ốm, đi tập huấn hoặc công tác; tổng hợp chính xác số tiết dạy thực tế và số tiết quy đổi kiêm nhiệm làm căn cứ thanh toán tiền lương dạy thêm giờ đúng định mức, không vượt quá trần 200 tiết/năm học theo Thông tư số 21/2025/TT-BGDĐT và mức lương cơ sở theo Nghị định số 161/2026/NĐ-CP.',
        ),
        ReportPhraseItem(
          title: 'Thực hiện chế độ nâng bậc lương, thâm niên & phụ cấp',
          tag: 'BGH',
          text:
              '- Rà soát định kỳ hồ sơ cán bộ, giáo viên, nhân viên đến hạn nâng bậc lương thường xuyên, nâng bậc lương trước thời hạn và nâng mức phụ cấp thâm niên nhà giáo; lập hồ sơ đề nghị cấp có thẩm quyền giải quyết kịp thời, bảo đảm đầy đủ quyền lợi chính đáng cho đội ngũ.',
        ),
      ],
    ),

    // 9. SINH HOẠT TỔ CHUYÊN MÔN
    ReportPhraseCategory(
      key: 'sinh_hoat_to_chuyen_mon',
      name: '9. Sinh hoạt Tổ chuyên môn & Dự giờ',
      description: 'SHCM định kỳ 2 lần/tháng, nghiên cứu bài học, thao giảng',
      items: [
        ReportPhraseItem(
          title: 'Duy trì nề nếp sinh hoạt tổ chuyên môn định kỳ',
          tag: 'TCM',
          text:
              '- Tổ chuyên môn duy trì nghiêm túc lịch sinh hoạt định kỳ ít nhất 02 lần/tháng theo đúng Điều lệ trường phổ thông; nội dung sinh hoạt thiết thực, đi sâu tháo gỡ vướng mắc chuyên môn, thống nhất tiến độ chương trình, xây dựng ma trận đề kiểm tra và rà soát hồ sơ sổ sách giáo viên.',
        ),
        ReportPhraseItem(
          title: 'Sinh hoạt chuyên môn theo nghiên cứu bài học',
          tag: 'TCM',
          text:
              '- Tổ chức các tiết dạy minh họa, dự giờ theo hướng nghiên cứu bài học; tập trung phân tích hoạt động học của học sinh, rút kinh nghiệm trên tinh thần cởi mở, xây dựng, qua đó nâng cao năng lực thiết kế bài dạy và xử lý tình huống sư phạm cho giáo viên trong tổ.',
        ),
        ReportPhraseItem(
          title: 'Công tác kiểm tra hồ sơ chuyên môn trong tổ',
          tag: 'TCM',
          text:
              '- Thực hiện kiểm tra định kỳ và đột xuất hồ sơ chuyên môn của giáo viên (Kế hoạch giáo dục cá nhân, Kế hoạch bài dạy, Lịch báo giảng, Sổ theo dõi và đánh giá học sinh); kịp thời biểu dương các cá nhân thực hiện tốt và nhắc nhở, hỗ trợ khắc phục những tồn tại.',
        ),
      ],
    ),

    // 10. CÔNG TÁC CHỦ NHIỆM & GIÁO DỤC ĐẠO ĐỨC
    ReportPhraseCategory(
      key: 'cong_tac_chu_nhiem',
      name: '10. Công tác Chủ nhiệm, Nề nếp & An toàn',
      description: 'Nề nếp lớp, giáo dục kỹ năng, an toàn trường học, phối hợp CMHS',
      items: [
        ReportPhraseItem(
          title: 'Duy trì nề nếp, kỷ cương & phong trào thi đua',
          tag: 'GVCN',
          text:
              '- Lớp duy trì tốt nề nếp truy bài đầu giờ, trực nhật vệ sinh trường lớp sạch sẽ, mặc đồng phục đúng quy định; tổ chức hiệu quả các tiết Sinh hoạt lớp cuối tuần nhằm đánh giá thi đua công bằng, kịp thời khen thưởng học sinh tiến bộ và uốn nắn các biểu hiện chưa chuẩn mực.',
        ),
        ReportPhraseItem(
          title: 'Giáo dục đạo đức, kỹ năng sống & an toàn trường học',
          tag: 'Chung',
          text:
              '- Tăng cường tuyên truyền, giáo dục pháp luật về an toàn giao thông, phòng chống bạo lực học đường, phòng chống đuối nước, tai nạn thương tích, kỹ năng sử dụng mạng xã hội an toàn và văn hóa ứng xử học đường; xây dựng môi trường giáo dục an toàn, thân thiện, không có tệ nạn xã hội xâm nhập.',
        ),
        ReportPhraseItem(
          title: 'Phối hợp chặt chẽ giữa Nhà trường – Gia đình – Xã hội',
          tag: 'GVCN',
          text:
              '- Duy trì kênh trao đổi thường xuyên với cha mẹ học sinh thông qua họp phụ huynh định kỳ, tin nhắn/nhóm Zalo lớp và liên hệ trực tiếp với các gia đình có học sinh cần quan tâm đặc biệt, tạo sự thống nhất cao trong giáo dục học sinh.',
        ),
      ],
    ),

    // 11. TỒN TẠI, HẠN CHẾ & NGUYÊN NHÂN
    ReportPhraseCategory(
      key: 'ton_tai_han_che',
      name: '11. Tồn tại, Hạn chế & Nguyên nhân',
      description: 'Chỉ ra hạn chế thực chất, khách quan, chuẩn văn phong hành chính',
      items: [
        ReportPhraseItem(
          title: 'Tồn tại chung cấp Nhà trường',
          tag: 'BGH',
          text:
              '- Tỷ lệ chuyên cần ở một vài thời điểm mùa vụ hoặc thời tiết khắc nghiệt còn giảm nhẹ so với chỉ tiêu đề ra.\n- Chất lượng giáo dục giữa các lớp, các môn học chưa thật sự đồng đều; vẫn còn một bộ phận nhỏ học sinh chưa đạt yêu cầu ở các môn có tính logic cao.\n- Việc cập nhật, ký số hồ sơ điện tử của một vài cá nhân có thời điểm còn chậm so với mốc quy định, cần tiếp tục đôn đốc sát sao hơn.',
        ),
        ReportPhraseItem(
          title: 'Tồn tại của Tổ chuyên môn',
          tag: 'TCM',
          text:
              '- Việc ứng dụng công nghệ số, thí nghiệm ảo và thiết kế bài dạy theo hướng STEM ở một số tiết học chưa thật sự đồng đều giữa các thành viên.\n- Công tác bồi dưỡng học sinh giỏi và phụ đạo học sinh chưa đạt tuy đã triển khai nhưng thời lượng dành cho thực hành chuyên sâu còn hạn chế.',
        ),
        ReportPhraseItem(
          title: 'Tồn tại của Lớp chủ nhiệm / Bộ môn',
          tag: 'GVCN',
          text:
              '- Vẫn còn một số học sinh chưa có ý thức tự giác học bài ở nhà, đôi lúc đi học muộn hoặc nghỉ học chưa xin phép trước.\n- Một số em còn rụt rè, chưa mạnh dạn phát biểu xây dựng bài trong các tiết học.',
        ),
        ReportPhraseItem(
          title: 'Nguyên nhân khách quan & chủ quan',
          tag: 'Chung',
          text:
              '- Nguyên nhân khách quan: Điều kiện kinh tế - xã hội của một bộ phận gia đình học sinh còn khó khăn; thời tiết bất lợi ảnh hưởng đến việc đi lại; cơ sở vật chất, trang thiết bị dạy học ở một số hạng mục chưa đáp ứng đồng bộ.\n- Nguyên nhân chủ quan: Sự phối hợp giữa một số gia đình với nhà trường chưa thường xuyên; một bộ phận học sinh chưa xác định rõ động cơ học tập; công tác kiểm tra, đôn đốc ở một vài khâu có lúc chưa thật quyết liệt.',
        ),
      ],
    ),

    // 12. PHƯƠNG HƯỚNG, NHIỆM VỤ & GIẢI PHÁP TRỌNG TÂM
    ReportPhraseCategory(
      key: 'phuong_huong_nhiem_vu',
      name: '12. Phương hướng & Giải pháp thời gian tới',
      description: 'Nhiệm vụ trọng tâm cho kỳ tiếp theo (BGH, Tổ CM, GVCN, GVBM)',
      items: [
        ReportPhraseItem(
          title: 'Phương hướng trọng tâm của Ban Giám hiệu',
          tag: 'BGH',
          text:
              '1. Tiếp tục quán triệt và thực hiện hiệu quả các văn bản chỉ đạo của ngành, giữ vững kỷ cương, nền nếp dạy và học; đẩy mạnh công tác vận động, duy trì sĩ số và nâng cao tỷ lệ chuyên cần.\n2. Tăng cường công tác kiểm tra nội bộ, kiểm tra hoạt động sư phạm của nhà giáo; chỉ đạo các tổ chuyên môn nâng cao chất lượng sinh hoạt theo nghiên cứu bài học và ôn tập, phụ đạo học sinh chưa đạt.\n3. Thực hiện nghiêm túc chuyển đổi số, chuẩn hóa 100% hồ sơ ký số trên vnEdu đúng tiến độ; quản lý chặt chẽ công tác dạy thay, thừa thiếu giờ và đảm bảo đầy đủ chế độ chính sách cho đội ngũ.\n4. Tham mưu tích cực với cấp ủy, chính quyền địa phương tăng cường đầu tư cơ sở vật chất, thiết bị dạy học và bảo đảm an toàn trường học.',
        ),
        ReportPhraseItem(
          title: 'Phương hướng của Tổ chuyên môn',
          tag: 'TCM',
          text:
              '1. Bám sát khung kế hoạch thời gian năm học, bảo đảm hoàn thành đúng tiến độ chương trình và nâng cao chất lượng thực chất các bộ môn trong tổ.\n2. Duy trì nề nếp sinh hoạt chuyên môn 02 lần/tháng gắn với chuyên đề đổi mới phương pháp dạy học, giáo dục STEM và ứng dụng công nghệ số.\n3. Tăng cường kiểm tra hồ sơ giáo án, lịch báo giảng, sổ đầu bài; tập trung ôn tập nâng cao chất lượng đại trà, giảm tỷ lệ học sinh chưa đạt và bồi dưỡng học sinh năng khiếu.',
        ),
        ReportPhraseItem(
          title: 'Giải pháp của Giáo viên chủ nhiệm',
          tag: 'GVCN',
          text:
              '1. Theo dõi sát sao sĩ số hằng ngày, phối hợp kịp thời với phụ huynh và các đoàn thể để ngăn chặn tình trạng học sinh bỏ học hoặc nghỉ học không phép.\n2. Duy trì phong trào "Đôi bạn cùng tiến", phân công học sinh khá, giỏi kèm cặp học sinh còn yếu; tổ chức sinh hoạt lớp thiết thực, gắn với giáo dục kỹ năng sống và văn hóa ứng xử.\n3. Phối hợp chặt chẽ với giáo viên bộ môn để nắm bắt tiến độ học tập của từng học sinh, kịp thời động viên, khích lệ sự tiến bộ của các em.',
        ),
        ReportPhraseItem(
          title: 'Giải pháp của Giáo viên bộ môn',
          tag: 'GVBM',
          text:
              '1. Tiếp tục đổi mới phương pháp giảng dạy theo hướng phân hóa đối tượng, tăng cường hướng dẫn phương pháp tự học và luyện tập thực hành ngay trên lớp.\n2. Thực hiện đánh giá thường xuyên đa dạng, công bằng, khách quan; lập kế hoạch kèm cặp riêng cho nhóm học sinh có kết quả chưa đạt để cải thiện điểm số trong kỳ tới.\n3. Hoàn thành đầy đủ, đúng hạn các loại hồ sơ chuyên môn điện tử (Lịch báo giảng, Giáo án ký số, Sổ đầu bài, Sổ điểm).',
        ),
      ],
    ),

    // 13. KIẾN NGHỊ, ĐỀ XUẤT
    ReportPhraseCategory(
      key: 'kien_nghi_de_xuat',
      name: '13. Kiến nghị & Đề xuất',
      description: 'Đề xuất với UBND xã, Sở GD&ĐT, Ban Giám hiệu',
      items: [
        ReportPhraseItem(
          title: 'Kiến nghị với UBND xã & Phòng Văn hóa - Xã hội',
          tag: 'BGH',
          text:
              '- Đề nghị Ủy ban nhân dân xã và Phòng Văn hóa - Xã hội tiếp tục quan tâm chỉ đạo các thôn, bản, đoàn thể phối hợp cùng nhà trường trong công tác tuyên truyền, vận động duy trì sĩ số học sinh và bảo đảm an ninh trật tự khu vực cổng trường.\n- Quan tâm bố trí kinh phí duy tu, sửa chữa cơ sở vật chất, bổ sung trang thiết bị dạy học tối thiểu và bảo đảm nguồn kinh phí chi trả kịp thời chế độ dạy thêm giờ cho giáo viên theo quy định hiện hành.',
        ),
        ReportPhraseItem(
          title: 'Kiến nghị với Sở Giáo dục và Đào tạo',
          tag: 'BGH',
          text:
              '- Đề nghị Sở Giáo dục và Đào tạo quan tâm xem xét bổ sung biên chế giáo viên còn thiếu ở các bộ môn đặc thù; tiếp tục tổ chức các lớp tập huấn chuyên sâu về ứng dụng công nghệ số, AI trong dạy học và kiểm tra đánh giá theo Chương trình GDPT 2018.',
        ),
        ReportPhraseItem(
          title: 'Đề xuất của Tổ chuyên môn / GV với BGH',
          tag: 'TCM',
          text:
              '- Kính đề nghị Ban Giám hiệu tiếp tục quan tâm đầu tư, bổ sung kịp thời vật tư tiêu hao, thiết bị thực hành và đường truyền Internet ổn định tại các phòng học phục vụ dạy học số.\n- Tạo điều kiện về thời gian và kinh phí để giáo viên tham gia giao lưu, học tập kinh nghiệm sinh hoạt chuyên môn cụm trường.',
        ),
        ReportPhraseItem(
          title: 'Không có kiến nghị thêm (mẫu ngắn gọn)',
          tag: 'Chung',
          text:
              '- Không có kiến nghị, đề xuất bổ sung; đơn vị tiếp tục bám sát kế hoạch đã phê duyệt để triển khai thực hiện.',
        ),
      ],
    ),

    // 14. LỜI KẾT CHUẨN HÀNH CHÍNH
    ReportPhraseCategory(
      key: 'ket_thuc_cam_ket',
      name: '14. Lời kết báo cáo',
      description: 'Câu kết chuẩn mực gửi cấp trên hoặc Ban Giám hiệu',
      items: [
        ReportPhraseItem(
          title: 'Lời kết trang trọng của Nhà trường gửi cấp trên',
          tag: 'BGH',
          text:
              'Trên đây là nội dung báo cáo của nhà trường. Kính trình cấp có thẩm quyền xem xét, tổng hợp và tiếp tục quan tâm chỉ đạo để nhà trường hoàn thành thắng lợi nhiệm vụ năm học./.',
        ),
        ReportPhraseItem(
          title: 'Lời kết của Tổ chuyên môn gửi Ban Giám hiệu',
          tag: 'TCM',
          text:
              'Trên đây là báo cáo kết quả thực hiện nhiệm vụ của Tổ chuyên môn. Kính trình Ban Giám hiệu xem xét, chỉ đạo và tạo điều kiện để Tổ hoàn thành tốt nhiệm vụ trong thời gian tới./.',
        ),
        ReportPhraseItem(
          title: 'Lời kết của GVCN / GVBM',
          tag: 'GVCN',
          text:
              'Trên đây là báo cáo tình hình thực hiện nhiệm vụ được giao. Kính trình Ban Giám hiệu và Tổ chuyên môn xem xét, cho ý kiến chỉ đạo./.',
        ),
        ReportPhraseItem(
          title: 'Lời kết ngắn gọn cho báo cáo tuần / tháng',
          tag: 'Chung',
          text:
              'Trên đây là báo cáo tổng hợp tình hình thực hiện nhiệm vụ trong kỳ. Trân trọng báo cáo./.',
        ),
      ],
    ),

    // 15. BÁN TRÚ, DÂN TỘC & CHÍNH SÁCH HỖ TRỢ
    ReportPhraseCategory(
      key: 'ban_tru_chinh_sach',
      name: '15. Bán trú, Dân tộc & Chính sách',
      description: 'Quản lý học sinh bán trú, nuôi dưỡng, an toàn thực phẩm & chế độ',
      items: [
        ReportPhraseItem(
          title: 'Thực hiện công khai chế độ hỗ trợ học sinh bán trú',
          tag: 'BGH',
          text:
              '- Nhà trường thực hiện rà soát, xét duyệt đúng đối tượng, công khai minh bạch các chế độ hỗ trợ tiền ăn, tiền nhà ở, hỗ trợ gạo và chi phí học tập cho học sinh dân tộc thiểu số, học sinh bán trú và học sinh thuộc hộ nghèo theo đúng quy định hiện hành.',
        ),
        ReportPhraseItem(
          title: 'Tổ chức ăn ở, vệ sinh ATTP & tự học buổi tối',
          tag: 'BGH',
          text:
              '- Khu bếp ăn tập thể bảo đảm quy trình bếp một chiều, thực hiện nghiêm túc lưu mẫu thức ăn 24 giờ, kiểm thực ba bước và công khai thực đơn hằng ngày; không để xảy ra sự cố mất an toàn thực phẩm.\n- Duy trì phân công giáo viên trực quản lý khu ở bán trú 24/24 giờ, hướng dẫn học sinh ôn bài, tự học buổi tối và rèn luyện kỹ năng tự phục vụ.',
        ),
      ],
    ),

    // 16. PHỔ CẬP GIÁO DỤC, TUYỂN SINH & KHAI GIẢNG
    ReportPhraseCategory(
      key: 'pho_cap_tuyen_sinh',
      name: '16. Phổ cập GD, Tuyển sinh & Khai giảng',
      description: 'Điều tra phổ cập, huy động trẻ ra lớp, ổn định đầu năm học',
      items: [
        ReportPhraseItem(
          title: 'Công tác điều tra, cập nhật dữ liệu Phổ cập giáo dục',
          tag: 'BGH',
          text:
              '- Nhà trường phối hợp chặt chẽ với Ban Chỉ đạo Phổ cập giáo dục cấp xã tổ chức rà soát, điều tra chính xác đối tượng trong độ tuổi trên từng thôn/bản; cập nhật đầy đủ, kịp thời hồ sơ lên hệ thống phần mềm quản lý phổ cập giáo dục, xóa mù chữ và đối chiếu khớp số liệu với cơ sở dữ liệu ngành.',
        ),
        ReportPhraseItem(
          title: 'Ổn định tổ chức & nền nếp ngay sau Khai giảng',
          tag: 'BGH',
          text:
              '- Lễ Khai giảng được tổ chức trang trọng, ngắn gọn, an toàn, tạo không khí phấn khởi cho cán bộ, giáo viên và học sinh bước vào năm học mới.\n- Ngay sau khai giảng, nhà trường đã ổn định biên chế lớp học, phân công chuyên môn, ban hành Thời khóa biểu chính thức và bảo đảm 100% học sinh có đủ sách giáo khoa, vở viết.',
        ),
      ],
    ),

    // 17. AN TOÀN TRƯỜNG HỌC, PCCC, ATGT & Y TẾ HỌC ĐƯỜNG
    ReportPhraseCategory(
      key: 'an_toan_pccc_yte',
      name: '17. An toàn trường học, PCCC & ATGT',
      description: 'Phòng chống bạo lực học đường, đuối nước, PCCC, trực Tết/lễ',
      items: [
        ReportPhraseItem(
          title: 'Xây dựng môi trường giáo dục an toàn, phòng chống BLHĐ',
          tag: 'BGH',
          text:
              '- Nhà trường thành lập và duy trì hiệu quả Tổ tư vấn tâm lý học đường, đường dây nóng tiếp nhận thông tin; tổ chức ký cam kết giữa Nhà trường – Gia đình – Học sinh về thực hiện an toàn giao thông, phòng chống bạo lực học đường, phòng chống ma túy, thuốc lá điện tử, đuối nước và tai nạn thương tích.',
        ),
        ReportPhraseItem(
          title: 'Công tác PCCC, trực bảo vệ & an ninh trường học dịp lễ Tết',
          tag: 'BGH',
          text:
              '- Kiểm tra định kỳ hệ thống điện, bình chữa cháy, lối thoát nạn và thiết bị phòng cháy chữa cháy tại các phòng học, phòng thiết bị và khu bán trú.\n- Phân công lịch trực lãnh đạo và bảo vệ 24/24 giờ trong các dịp nghỉ lễ, Tết; giữ mối liên hệ chặt chẽ với Công an xã bảo đảm tuyệt đối an toàn tài sản, cơ sở vật chất nhà trường.',
        ),
      ],
    ),

    // 18. CƠ SỞ VẬT CHẤT, THIẾT BỊ, TÀI CHÍNH & XÃ HỘI HÓA
    ReportPhraseCategory(
      key: 'csvc_tai_chinh_xhh',
      name: '18. CSVC, Thiết bị, Tài chính & XHH',
      description: 'Quản lý tài sản công, thư viện, công khai tài chính, vận động tài trợ',
      items: [
        ReportPhraseItem(
          title: 'Quản lý, sử dụng hiệu quả CSVC, thiết bị & thư viện',
          tag: 'BGH',
          text:
              '- Nhà trường thực hiện kiểm kê tài sản, trang thiết bị dạy học định kỳ; chủ động tu sửa nhỏ bàn ghế, bảng viết, hệ thống chiếu sáng và công trình vệ sinh nước sạch phục vụ học sinh.\n- Thư viện mở cửa thường xuyên, luân chuyển sách báo và tổ chức các hoạt động phát triển văn hóa đọc trong nhà trường.',
        ),
        ReportPhraseItem(
          title: 'Công khai tài chính & thực hiện đúng quy định thu chi',
          tag: 'BGH',
          text:
              '- Thực hiện nghiêm túc quy chế chi tiêu nội bộ, công khai dự toán, quyết toán ngân sách và các khoản thu – chi đầu năm học theo đúng quy định của Bộ Giáo dục và Đào tạo; tuyệt đối không để xảy ra tình trạng lạm thu. Công tác vận động tài trợ, xã hội hóa giáo dục thực hiện trên nguyên tắc tự nguyện, công khai, minh bạch và đúng mục đích.',
        ),
      ],
    ),

    // 19. KIỂM TRA NỘI BỘ, THI ĐUA & KIỂM ĐỊNH CHẤT LƯỢNG
    ReportPhraseCategory(
      key: 'kiem_tra_noi_bo_thi_dua',
      name: '19. Kiểm tra nội bộ, Thi đua & Kiểm định',
      description: 'KTNB trường học, đánh giá viên chức, chuẩn quốc gia',
      items: [
        ReportPhraseItem(
          title: 'Triển khai kế hoạch Kiểm tra nội bộ đúng quy trình',
          tag: 'BGH',
          text:
              '- Ban Kiểm tra nội bộ nhà trường đã xây dựng kế hoạch cụ thể từ đầu năm học, tổ chức kiểm tra toàn diện và kiểm tra chuyên đề đối với tổ chuyên môn, cá nhân giáo viên, công tác tài chính, bán trú và thiết bị trường học; sau kiểm tra đều có biên bản kết luận rõ ràng và theo dõi việc khắc phục hạn chế.',
        ),
        ReportPhraseItem(
          title: 'Đánh giá, xếp loại viên chức & thi đua khen thưởng khách quan',
          tag: 'BGH',
          text:
              '- Công tác đánh giá, xếp loại chất lượng viên chức và bình xét thi đua khen thưởng được thực hiện dân chủ, công khai, đúng tiêu chuẩn, gắn chặt với hiệu quả thực hiện nhiệm vụ chuyên môn và kết quả giáo dục thực chất của từng cá nhân, tập thể.',
        ),
      ],
    ),

    // 20. BỒI DƯỠNG HSG, PHỤ ĐẠO & ÔN THI
    ReportPhraseCategory(
      key: 'boi_duong_hsg_on_thi',
      name: '20. Bồi dưỡng HSG, Phụ đạo & Ôn thi',
      description: 'Nâng cao chất lượng mũi nhọn, ôn thi vào 10/TN THPT, kèm HS chưa đạt',
      items: [
        ReportPhraseItem(
          title: 'Kế hoạch bồi dưỡng HSG & phụ đạo học sinh chưa đạt',
          tag: 'TCM',
          text:
              '- Ngay sau các đợt kiểm tra khảo sát và kiểm tra định kỳ, giáo viên bộ môn đã rà soát, phân nhóm học sinh theo năng lực: nhóm học sinh có tố chất được tuyển chọn bồi dưỡng chuyên sâu dự thi học sinh giỏi các cấp; nhóm học sinh chưa đạt được lập sổ theo dõi riêng, giao bài tập vừa sức và tổ chức phụ đạo củng cố kiến thức nền tảng.',
        ),
        ReportPhraseItem(
          title: 'Công tác ôn thi tuyển sinh vào lớp 10 / Tốt nghiệp THPT',
          tag: 'BGH',
          text:
              '- Nhà trường xây dựng kế hoạch ôn tập khoa học theo từng giai đoạn, phân công giáo viên giàu kinh nghiệm giảng dạy lớp cuối cấp; tổ chức các đợt thi thử nghiêm túc như thi thật để phân tích phổ điểm, kịp thời điều chỉnh nội dung ôn tập và định hướng phân luồng phù hợp cho học sinh.',
        ),
      ],
    ),
  ];

  static ReportPhraseCategory? byKey(String key) {
    for (final c in categories) {
      if (c.key == key) return c;
    }
    return null;
  }

  static int get totalPhraseCount =>
      categories.fold(0, (sum, c) => sum + c.items.length);
}
