import 'package:flutter/material.dart';
import '../main.dart';

class VipTierOverview {
  final String tierId; // 'free' | 'gvbm' | 'gvcn' | 'bgh'
  final String utilityTierId; // 'free' | 'vip1' | 'vip2' | 'vip3'
  final String badge;
  final String title;
  final String tagline;
  final List<String> highlights;
  final Color accent;
  final IconData icon;

  const VipTierOverview({
    required this.tierId,
    required this.utilityTierId,
    required this.badge,
    required this.title,
    required this.tagline,
    required this.highlights,
    required this.accent,
    required this.icon,
  });
}

/// Hệ thống phân tầng & kiểm soát quyền truy cập theo gói VIP tập trung (v2.0):
/// Thang bậc cộng dồn: FREE (0) < GVBM (1) < GVCN (2) < BGH (3) < ADMIN (4).
class VipFeatureGate {
  VipFeatureGate._();

  static const List<VipTierOverview> tierOverviews = [
    VipTierOverview(
      tierId: 'free',
      utilityTierId: 'free',
      badge: 'FREE',
      title: 'Cơ bản (Miễn phí)',
      tagline: 'Tra cứu, TKB, báo thức & thông báo vnEdu hằng ngày',
      accent: Color(0xFF10B981),
      icon: Icons.check_circle_rounded,
      highlights: [
        'Tự động đăng nhập vnEdu WebView & lưu nhiều tài khoản',
        'Xem Thời khóa biểu cá nhân, chuông nhắc tiết & nhắc việc',
        'Tra cứu nhanh học sinh, SĐT phụ huynh & thông báo mới',
        'Lương & Chế độ (hạng bậc, thâm niên), Kho dữ liệu & Nhật ký tự động',
      ],
    ),
    VipTierOverview(
      tierId: 'gvbm',
      utilityTierId: 'vip1',
      badge: 'GVBM',
      title: 'Giáo viên bộ môn',
      tagline: 'Kế thừa FREE + Sổ điểm, Giáo án, LBG, KHCN & Ký số',
      accent: Color(0xFF0284C7),
      icon: Icons.auto_stories_rounded,
      highlights: [
        'Sổ điểm GV nâng cao: cảnh báo thiếu cột điểm & trạng thái khóa sổ',
        'Trung tâm GVBM 2.0: Kế hoạch cá nhân (KHCN) & SLL đột xuất',
        'Sổ đầu bài, Lịch báo giảng, Giáo án & Ký số SmartCA tự động',
        'Báo cáo & Gửi số liệu theo vai trò (Zalo/Word/Excel) & Scan chữ viết tay',
      ],
    ),
    VipTierOverview(
      tierId: 'gvcn',
      utilityTierId: 'vip2',
      badge: 'GVCN',
      title: 'Giáo viên chủ nhiệm',
      tagline: 'Kế thừa GVBM + Điểm danh, Hạnh kiểm, Học bạ & Nề nếp',
      accent: Color(0xFFEA580C),
      icon: Icons.school_rounded,
      highlights: [
        'Trợ lý GVCN 2.0: Chốt Rèn luyện & Nhận xét Học bạ 1 chạm (TT 22)',
        'Học bạ số & Kết chuyển, SLL thông minh, Nề nếp/KT-KL & Tạo báo cáo NĐ 30',
        'Điểm danh lớp nhanh, Đếm học sinh AI & Sơ kết GVCN tuần',
        'Quản lý Lớp, cập nhật hồ sơ & ghép ảnh thẻ học sinh AI',
      ],
    ),
    VipTierOverview(
      tierId: 'bgh',
      utilityTierId: 'vip3',
      badge: 'BGH',
      title: 'Ban giám hiệu & Quản trị',
      tagline: 'Kế thừa GVCN + Giám sát toàn trường, Phê duyệt & Khóa sổ',
      accent: Color(0xFFF59E0B),
      icon: Icons.workspace_premium_rounded,
      highlights: [
        'Dashboard Giám sát tiến độ nhập điểm & duyệt giáo án toàn trường',
        'Phê duyệt nhanh Sổ chủ nhiệm, Giáo án tổ/trường, KHCN & Đổi tên HS',
        'Công tắc Khóa/Mở sổ điểm – điểm danh – hạnh kiểm & Nhật ký cứu hộ',
        'Xếp TKB thông minh (đồng bộ PCGD), Xếp lịch coi thi & Tiết trống/Dạy thay',
      ],
    ),
  ];

  static int tierRank(String rawTier) {
    switch (rawTier.trim().toLowerCase()) {
      case 'admin':
        return 4;
      case 'bgh':
      case 'vip3':
        return 3;
      case 'gvcn':
      case 'vip2':
        return 2;
      case 'gvbm':
      case 'vip1':
        return 1;
      case 'free':
      default:
        return 0;
    }
  }

  static String utilityToVipId(String utilityTier) {
    switch (utilityTier.trim().toLowerCase()) {
      case 'vip1':
      case 'gvbm':
        return 'gvbm';
      case 'vip2':
      case 'gvcn':
        return 'gvcn';
      case 'vip3':
      case 'bgh':
        return 'bgh';
      case 'admin':
        return 'admin';
      default:
        return 'free';
    }
  }

  static String badgeForUtilityTier(String utilityTier) {
    switch (utilityToVipId(utilityTier)) {
      case 'gvbm':
        return 'GVBM';
      case 'gvcn':
        return 'GVCN';
      case 'bgh':
        return 'BGH';
      case 'admin':
        return 'ADMIN';
      default:
        return 'FREE';
    }
  }

  static bool isUnlocked(String utilityTier, {String? activeTier}) {
    final current = activeTier ?? appVipThemeNotifier.value;
    return tierRank(current) >= tierRank(utilityTier);
  }

  static VipTierOverview overviewForUtilityTier(String utilityTier) {
    final vipId = utilityToVipId(utilityTier);
    return tierOverviews.firstWhere(
      (t) => t.tierId == vipId,
      orElse: () => tierOverviews.first,
    );
  }

  /// Kiểm tra quyền truy cập theo gói VIP hiện tại.
  /// Nếu chưa đủ cấp, hiển thị bottom sheet giới thiệu quyền lợi gói tương ứng.
  static Future<bool> ensureAccess(
    BuildContext context, {
    required String utilityTier,
    required String featureTitle,
    String? featureSub,
    VoidCallback? onOpenVipSettings,
  }) async {
    if (isUnlocked(utilityTier)) return true;

    final req = overviewForUtilityTier(utilityTier);
    final currentSpec = appVipThemeSpec(appVipThemeNotifier.value);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(
              color: req.accent.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: req.accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(req.icon, color: req.accent, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: req.accent,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'GÓI ${req.badge}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Đang dùng: ${currentSpec.badge}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isDark
                                      ? Colors.white60
                                      : Colors.black54,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            featureTitle,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (featureSub != null && featureSub.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    featureSub,
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: req.accent.withValues(alpha: isDark ? 0.12 : 0.07),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: req.accent.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quyền lợi gói ${req.title}:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: req.accent,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final h in req.highlights)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 15,
                                color: req.accent,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  h,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Để sau'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onOpenVipSettings?.call();
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: req.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.workspace_premium_rounded, size: 18),
                        label: Text(
                          'Mở gói ${req.badge} trong Cài đặt',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    return false;
  }
}
