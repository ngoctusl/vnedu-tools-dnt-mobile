import 'package:flutter/material.dart';
import '../main.dart';
import '../services/vip_feature_gate.dart';

class UtilityLayoutSpec {
  final String id;
  final int number;
  final String name;
  final String shortTag;
  final String description;
  final IconData icon;
  final Color accent;
  // Whole-app shell & ThemeData design tokens
  final String navStyle; // 'classic_bar' | 'compact_bar' | 'left_rail' | 'floating_pill' | 'minimal_line'
  final String headerStyle; // 'gradient' | 'compact' | 'clean_flat'
  final double cardRadius;
  final double cardElevation;
  final double cardBorderWidth;
  final double buttonRadius;
  final String densityMode; // 'compact' | 'standard' | 'comfortable'

  const UtilityLayoutSpec({
    required this.id,
    required this.number,
    required this.name,
    required this.shortTag,
    required this.description,
    required this.icon,
    required this.accent,
    this.navStyle = 'classic_bar',
    this.headerStyle = 'gradient',
    this.cardRadius = 18,
    this.cardElevation = 0,
    this.cardBorderWidth = 1.0,
    this.buttonRadius = 14,
    this.densityMode = 'standard',
  });

  VisualDensity get visualDensity {
    switch (densityMode) {
      case 'compact':
        return VisualDensity.compact;
      case 'comfortable':
        return VisualDensity.comfortable;
      default:
        return VisualDensity.standard;
    }
  }
}

const List<UtilityLayoutSpec> kUtilityLayoutSpecs = [
  UtilityLayoutSpec(
    id: 'layout_1',
    number: 1,
    name: 'Workspace 3.0 (Chuẩn VIP)',
    shortTag: 'Thanh chuẩn • Bo 18px',
    description: 'Toàn app thanh đáy chuẩn VIP + thẻ bo 18px cân đối; Tab Tiện ích 5 tab & Bento 2×2',
    icon: Icons.dashboard_customize_rounded,
    accent: Color(0xFF0068B7),
    navStyle: 'classic_bar',
    headerStyle: 'gradient',
    cardRadius: 18,
    cardElevation: 0,
    cardBorderWidth: 1.0,
    buttonRadius: 14,
    densityMode: 'standard',
  ),
  UtilityLayoutSpec(
    id: 'layout_2',
    number: 2,
    name: 'Super-App Siêu gọn',
    shortTag: 'Thanh mỏng • Nén chặt',
    description: 'Thanh tiêu đề & đáy siêu mỏng 54px, thẻ bo 12px nén gọn khắp 26 màn hình; Tiện ích 4 cột',
    icon: Icons.grid_view_rounded,
    accent: Color(0xFF0284C7),
    navStyle: 'compact_bar',
    headerStyle: 'compact',
    cardRadius: 12,
    cardElevation: 0,
    cardBorderWidth: 1.0,
    buttonRadius: 10,
    densityMode: 'compact',
  ),
  UtilityLayoutSpec(
    id: 'layout_3',
    number: 3,
    name: 'Thanh điều hướng cạnh trái',
    shortTag: 'Rail trái toàn app',
    description: 'Đưa thanh điều hướng cả app sang cạnh trái (bỏ thanh đáy) mở rộng tối đa chiều cao đọc dữ liệu',
    icon: Icons.view_sidebar_rounded,
    accent: Color(0xFF4F46E5),
    navStyle: 'left_rail',
    headerStyle: 'clean_flat',
    cardRadius: 14,
    cardElevation: 0,
    cardBorderWidth: 1.0,
    buttonRadius: 12,
    densityMode: 'standard',
  ),
  UtilityLayoutSpec(
    id: 'layout_4',
    number: 4,
    name: 'Floating Pill & Carousel',
    shortTag: 'Thanh bay • Nút tròn',
    description: 'Thanh đáy nổi bo tròn Floating Dock + nút bấm bo viên thuốc toàn app; Tiện ích vuốt ngang',
    icon: Icons.view_carousel_rounded,
    accent: Color(0xFF0D9488),
    navStyle: 'floating_pill',
    headerStyle: 'gradient',
    cardRadius: 22,
    cardElevation: 1.5,
    cardBorderWidth: 1.0,
    buttonRadius: 999,
    densityMode: 'standard',
  ),
  UtilityLayoutSpec(
    id: 'layout_5',
    number: 5,
    name: 'Tối giản Công việc hôm nay',
    shortTag: 'Phẳng thoáng • 4 nút nóng',
    description: 'Header phẳng tối giản, thanh đáy gạch chân tinh tế, thẻ thoáng mắt; ưu tiên 4 nút dạy hằng ngày',
    icon: Icons.today_rounded,
    accent: Color(0xFFEA580C),
    navStyle: 'minimal_line',
    headerStyle: 'clean_flat',
    cardRadius: 16,
    cardElevation: 0,
    cardBorderWidth: 1.0,
    buttonRadius: 14,
    densityMode: 'comfortable',
  ),
  UtilityLayoutSpec(
    id: 'layout_6',
    number: 6,
    name: 'Bento KPI Nổi khối',
    shortTag: 'Thanh bay • Bo lớn 24px',
    description: 'Thẻ bo lớn 24px nổi bóng nhẹ toàn app + thanh đáy nổi Floating Dock; Tiện ích Bento KPI',
    icon: Icons.auto_awesome_mosaic_rounded,
    accent: Color(0xFFD97706),
    navStyle: 'floating_pill',
    headerStyle: 'gradient',
    cardRadius: 24,
    cardElevation: 2.0,
    cardBorderWidth: 1.1,
    buttonRadius: 16,
    densityMode: 'standard',
  ),
  UtilityLayoutSpec(
    id: 'layout_7',
    number: 7,
    name: 'Xếp gọn Accordion',
    shortTag: 'Sạch mắt • Đóng/Mở',
    description: 'Header phẳng sạch, mật độ gọn khắp các màn hình con; Tab Tiện ích 4 khung đóng/mở gọn gàng',
    icon: Icons.unfold_more_double_rounded,
    accent: Color(0xFF10B981),
    navStyle: 'classic_bar',
    headerStyle: 'clean_flat',
    cardRadius: 16,
    cardElevation: 0,
    cardBorderWidth: 1.0,
    buttonRadius: 12,
    densityMode: 'compact',
  ),
  UtilityLayoutSpec(
    id: 'layout_8',
    number: 8,
    name: 'Pro List Tối giản',
    shortTag: 'Vuông nét • Dễ đọc',
    description: 'Phong cách phẳng doanh nghiệp (bo 10px, viền rõ, khoảng rộng dễ đọc); Tiện ích danh sách đủ chữ',
    icon: Icons.view_agenda_rounded,
    accent: Color(0xFF6366F1),
    navStyle: 'minimal_line',
    headerStyle: 'clean_flat',
    cardRadius: 10,
    cardElevation: 0,
    cardBorderWidth: 1.25,
    buttonRadius: 10,
    densityMode: 'comfortable',
  ),
  UtilityLayoutSpec(
    id: 'layout_9',
    number: 9,
    name: 'Luồng công việc gọn',
    shortTag: 'Thanh mỏng • Theo buổi',
    description: 'Thanh đáy mỏng gọn tiết kiệm không gian toàn app; Tiện ích gom theo trình tự giảng dạy thực tế',
    icon: Icons.route_rounded,
    accent: Color(0xFFEC4899),
    navStyle: 'compact_bar',
    headerStyle: 'gradient',
    cardRadius: 15,
    cardElevation: 0,
    cardBorderWidth: 1.0,
    buttonRadius: 12,
    densityMode: 'compact',
  ),
  UtilityLayoutSpec(
    id: 'layout_10',
    number: 10,
    name: 'Thuận tay 1 ngón (Dock)',
    shortTag: 'Header gọn • Dock nổi',
    description: 'Header gọn + thanh điều hướng nổi ở đáy dễ với 1 tay toàn app; Tiện ích có thanh 4 Hub sát đáy',
    icon: Icons.touch_app_rounded,
    accent: Color(0xFFEF4444),
    navStyle: 'floating_pill',
    headerStyle: 'compact',
    cardRadius: 20,
    cardElevation: 1.0,
    cardBorderWidth: 1.0,
    buttonRadius: 999,
    densityMode: 'standard',
  ),
];

UtilityLayoutSpec utilityLayoutSpecById(String id) {
  for (final s in kUtilityLayoutSpecs) {
    if (s.id == id) return s;
  }
  return kUtilityLayoutSpecs.first;
}

class _HubDef {
  final String id;
  final String title;
  final String shortTitle;
  final String sub;
  final IconData icon;
  final String tier;
  final Color color;

  const _HubDef(
    this.id,
    this.title,
    this.shortTitle,
    this.sub,
    this.icon,
    this.tier,
    this.color,
  );
}

const List<_HubDef> _kHubDefs = [
  _HubDef(
    '__native_school_info',
    'Trường học',
    'Trường',
    'Lịch tuần, Công văn, Hồ sơ',
    Icons.campaign_rounded,
    'free',
    Color(0xFF10B981),
  ),
  _HubDef(
    '__native_gvbm_hub',
    'Trung tâm GVBM',
    'GVBM',
    'Thiếu điểm, SLL & Học bạ',
    Icons.auto_stories_rounded,
    'vip1',
    Color(0xFF0284C7),
  ),
  _HubDef(
    '__native_gvcn_hub',
    'Trợ lý GVCN',
    'GVCN',
    'Hạnh kiểm TT22, Bán trú',
    Icons.school_rounded,
    'vip2',
    Color(0xFFEA580C),
  ),
  _HubDef(
    '__native_bgh_dashboard',
    'Điều hành BGH',
    'BGH',
    'Giám sát, Tổ CM & Khóa sổ',
    Icons.workspace_premium_rounded,
    'vip3',
    Color(0xFFD97706),
  ),
];

class UtilityLayoutsV3 extends StatefulWidget {
  final String layoutId;
  final bool isDark;
  final List<Map<String, dynamic>> visibleFeatures;
  final List<Map<String, dynamic>> favFeatures;
  final List<Map<String, dynamic>> suggestedFeatures;
  final List<String> favIds;
  final int hiddenCount;
  final List<String> shortRoles;
  final List<String> heroSubParts;
  final String vipPillLabel;
  final bool roleDetectRunning;
  final bool fullSdbRescanRunning;
  final TextEditingController searchController;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onOpenSyncCenter;
  final VoidCallback onOpenCustomize;
  final VoidCallback onRefreshRoles;
  final void Function(String id, String title) onOpenFeature;
  final void Function(String id) onToggleFav;

  const UtilityLayoutsV3({
    super.key,
    required this.layoutId,
    required this.isDark,
    required this.visibleFeatures,
    required this.favFeatures,
    required this.suggestedFeatures,
    required this.favIds,
    required this.hiddenCount,
    required this.shortRoles,
    required this.heroSubParts,
    required this.vipPillLabel,
    required this.roleDetectRunning,
    required this.fullSdbRescanRunning,
    required this.searchController,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onOpenSyncCenter,
    required this.onOpenCustomize,
    required this.onRefreshRoles,
    required this.onOpenFeature,
    required this.onToggleFav,
  });

  @override
  State<UtilityLayoutsV3> createState() => _UtilityLayoutsV3State();
}

class _UtilityLayoutsV3State extends State<UtilityLayoutsV3> {
  String _l1Tab = 'foryou'; // layout_1
  String _l3Rail = 'all'; // layout_3: 'all' | 'fav' | 'free' | 'vip1' | 'vip2' | 'vip3'
  String _l5Tier = 'all'; // layout_5
  String _l8Tier = 'all'; // layout_8
  String _l10Tier = 'free'; // layout_10: 'free' | 'vip1' | 'vip2' | 'vip3'
  final Set<String> _l7Expanded = {'free', 'vip1'}; // layout_7

  List<Map<String, dynamic>> _byTier(String tier) => widget.visibleFeatures
      .where((f) => (f['tier'] as String? ?? 'free') == tier)
      .toList();

  List<Map<String, dynamic>> get _searchMatches {
    final q = widget.searchQuery.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return widget.visibleFeatures.where((f) {
      final t = (f['title'] as String? ?? '').toLowerCase();
      final sub = (f['sub'] as String? ?? '').toLowerCase();
      final nav = (f['navLabel'] as String? ?? '').toLowerCase();
      return t.contains(q) || sub.contains(q) || nav.contains(q);
    }).toList();
  }

  void _showQuickLayoutPicker(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, scrollCtrl) {
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_mosaic_rounded, color: cs.primary, size: 22),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Đổi nhanh 10 mẫu bố cục Toàn App',
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    itemCount: kUtilityLayoutSpecs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final spec = kUtilityLayoutSpecs[idx];
                      final selected = appUtilityLayoutNotifier.value == spec.id;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          await setAppUtilityLayout(spec.id);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: selected
                                ? spec.accent.withValues(alpha: widget.isDark ? 0.24 : 0.12)
                                : (widget.isDark ? const Color(0xFF162032) : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? spec.accent : cs.outlineVariant.withValues(alpha: 0.5),
                              width: selected ? 1.6 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: spec.accent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Icon(spec.icon, size: 20, color: spec.accent),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            'Mẫu ${spec.number}: ${spec.name}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      spec.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11.2, color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                color: selected ? spec.accent : cs.onSurfaceVariant.withValues(alpha: 0.45),
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ==================== SHARED BUILDING BLOCKS ====================

  Widget _buildSearchBar(ColorScheme cs, {bool compact = false}) {
    final currentSpec = utilityLayoutSpecById(widget.layoutId);
    return Row(
      children: [
        Expanded(
          child: Container(
            height: compact ? 38 : 40,
            decoration: BoxDecoration(
              color: widget.isDark ? const Color(0xFF162032) : Colors.white,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0),
              ),
            ),
            child: TextField(
              controller: widget.searchController,
              onChanged: widget.onSearchChanged,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Tìm nhanh ${widget.visibleFeatures.length} công cụ...',
                hintStyle: TextStyle(fontSize: 12.2, color: cs.onSurfaceVariant),
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: cs.onSurfaceVariant),
                suffixIcon: widget.searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 17),
                        onPressed: widget.onClearSearch,
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 9),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filledTonal(
          onPressed: () => _showQuickLayoutPicker(context),
          tooltip: 'Đổi bố cục (Đang dùng Mẫu ${currentSpec.number})',
          style: IconButton.styleFrom(
            minimumSize: const Size(38, 38),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: Icon(currentSpec.icon, size: 18),
        ),
        const SizedBox(width: 5),
        IconButton.filledTonal(
          onPressed: widget.onOpenSyncCenter,
          tooltip: 'Đồng bộ dữ liệu',
          style: IconButton.styleFrom(
            minimumSize: const Size(38, 38),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: Icon(
            widget.fullSdbRescanRunning ? Icons.autorenew_rounded : Icons.sync_rounded,
            size: 18,
          ),
        ),
        const SizedBox(width: 5),
        IconButton.filledTonal(
          onPressed: widget.onOpenCustomize,
          tooltip: 'Tùy biến Yêu thích & Ẩn/hiện',
          style: IconButton.styleFrom(
            minimumSize: const Size(38, 38),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.tune_rounded, size: 18),
        ),
      ],
    );
  }

  Widget _buildRoleStrip(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            cs.primary.withValues(alpha: widget.isDark ? 0.22 : 0.11),
            cs.primary.withValues(alpha: widget.isDark ? 0.08 : 0.03),
          ],
        ),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: cs.primary.withValues(alpha: widget.isDark ? 0.36 : 0.24)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: cs.primary,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              widget.vipPillLabel,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.roleDetectRunning
                      ? 'Đang nhận diện chức vị từ vnEdu...'
                      : (widget.shortRoles.isNotEmpty
                          ? widget.shortRoles.join(' • ')
                          : 'Chạm làm mới để nhận diện chức vị'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: cs.primary,
                  ),
                ),
                if (widget.heroSubParts.isNotEmpty)
                  Text(
                    widget.heroSubParts.join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.8, color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: widget.roleDetectRunning ? null : widget.onRefreshRoles,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: widget.roleDetectRunning
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
                    )
                  : Icon(Icons.refresh_rounded, size: 17, color: cs.primary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIconTile(
    Map<String, dynamic> f,
    ColorScheme cs, {
    bool dense4Col = false,
    bool showTierPill = false,
  }) {
    final id = f['id'] as String;
    final title = (f['title'] as String? ?? '');
    final icon = f['icon'] as IconData? ?? Icons.apps_rounded;
    final color = f['color'] as Color? ?? cs.primary;
    final tier = f['tier'] as String? ?? 'free';
    final unlocked = VipFeatureGate.isUnlocked(tier);
    final isFav = widget.favIds.contains(id);

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(dense4Col ? 13 : 15),
      child: InkWell(
        borderRadius: BorderRadius.circular(dense4Col ? 13 : 15),
        onTap: () => widget.onOpenFeature(id, title),
        onLongPress: () => widget.onToggleFav(id),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: dense4Col ? 5 : 8,
            vertical: dense4Col ? 7 : 9,
          ),
          decoration: BoxDecoration(
            color: widget.isDark ? const Color(0xFF162032) : Colors.white,
            borderRadius: BorderRadius.circular(dense4Col ? 13 : 15),
            border: Border.all(
              color: isFav
                  ? const Color(0xFFF59E0B).withValues(alpha: 0.65)
                  : (widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
              width: isFav ? 1.3 : 1,
            ),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: dense4Col ? 36 : 42,
                      height: dense4Col ? 36 : 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: widget.isDark ? 0.22 : 0.13),
                        borderRadius: BorderRadius.circular(dense4Col ? 11 : 13),
                      ),
                      child: Icon(
                        icon,
                        size: dense4Col ? 19 : 22,
                        color: unlocked ? color : cs.onSurfaceVariant,
                      ),
                    ),
                    SizedBox(height: dense4Col ? 5 : 7),
                    Text(
                      dense4Col ? (f['navLabel'] as String? ?? title) : title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: dense4Col ? 10.3 : 11.4,
                        fontWeight: FontWeight.w700,
                        height: 1.18,
                        color: unlocked ? cs.onSurface : cs.onSurfaceVariant,
                      ),
                    ),
                    if (showTierPill && tier != 'free') ...[
                      const SizedBox(height: 3),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          VipFeatureGate.badgeForUtilityTier(tier),
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w900,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (isFav)
                const Positioned(
                  top: 0,
                  right: 0,
                  child: Icon(Icons.star_rounded, size: 13, color: Color(0xFFF59E0B)),
                ),
              if (!unlocked)
                Positioned(
                  top: 0,
                  left: 0,
                  child: Icon(
                    Icons.lock_rounded,
                    size: 12,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideRowCard(
    Map<String, dynamic> f,
    ColorScheme cs, {
    bool showStarButton = true,
  }) {
    final id = f['id'] as String;
    final title = (f['title'] as String? ?? '');
    final sub = (f['sub'] as String? ?? '');
    final icon = f['icon'] as IconData? ?? Icons.apps_rounded;
    final color = f['color'] as Color? ?? cs.primary;
    final tier = f['tier'] as String? ?? 'free';
    final unlocked = VipFeatureGate.isUnlocked(tier);
    final isFav = widget.favIds.contains(id);
    final badge = VipFeatureGate.badgeForUtilityTier(tier);

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => widget.onOpenFeature(id, title),
        onLongPress: () => widget.onToggleFav(id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            color: widget.isDark ? const Color(0xFF162032) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isFav
                  ? const Color(0xFFF59E0B).withValues(alpha: 0.55)
                  : (widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: widget.isDark ? 0.22 : 0.13),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 21, color: unlocked ? color : cs.onSurfaceVariant),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.2,
                              fontWeight: FontWeight.w800,
                              color: unlocked ? cs.onSurface : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: unlocked
                                ? color.withValues(alpha: 0.14)
                                : Colors.grey.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w900,
                              color: unlocked ? color : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.4, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              if (showStarButton) ...[
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () => widget.onToggleFav(id),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 20,
                    color: isFav ? const Color(0xFFF59E0B) : cs.onSurfaceVariant.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchResults(ColorScheme cs) {
    final matches = _searchMatches;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Kết quả tìm kiếm (${matches.length})',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant),
          ),
        ),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                'Không tìm thấy công cụ nào khớp "${widget.searchQuery}".',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 9,
            crossAxisSpacing: 9,
            childAspectRatio: 0.96,
            children: matches.map((f) => _buildIconTile(f, cs)).toList(),
          ),
      ],
    );
  }

  Widget _buildHiddenFooter() {
    if (widget.hiddenCount <= 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Center(
        child: TextButton.icon(
          onPressed: widget.onOpenCustomize,
          icon: const Icon(Icons.visibility_outlined, size: 16),
          label: Text('Đang ẩn ${widget.hiddenCount} tiện ích • Chạm để khôi phục'),
        ),
      ),
    );
  }

  // ==================== LAYOUT 1: WORKSPACE 3.0 ====================

  Widget _buildLayout1(ColorScheme cs) {
    const tabs = [
      ('foryou', 'Dành cho tôi', Icons.auto_awesome_rounded),
      ('free', 'Cơ bản', Icons.apps_rounded),
      ('vip1', 'GVBM', Icons.auto_stories_rounded),
      ('vip2', 'GVCN', Icons.school_rounded),
      ('vip3', 'BGH', Icons.workspace_premium_rounded),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        _buildSearchBar(cs),
        const SizedBox(height: 9),
        _buildRoleStrip(cs),
        const SizedBox(height: 10),
        if (widget.searchQuery.trim().isNotEmpty)
          _buildSearchResults(cs)
        else ...[
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tabs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 7),
              itemBuilder: (_, idx) {
                final t = tabs[idx];
                final selected = _l1Tab == t.$1;
                return InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => setState(() => _l1Tab = t.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? cs.primary
                          : (widget.isDark ? const Color(0xFF162032) : Colors.white),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: selected
                            ? cs.primary
                            : (widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(t.$3, size: 14, color: selected ? Colors.white : cs.onSurfaceVariant),
                        const SizedBox(width: 5),
                        Text(
                          t.$2,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                            color: selected ? Colors.white : cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          if (_l1Tab == 'foryou') ...[
            const Text('Trung tâm theo vai trò', style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.92,
              children: _kHubDefs.map((h) => _buildBentoHubMini(h, cs)).toList(),
            ),
            if (widget.suggestedFeatures.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('Gợi ý theo chức vị', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(height: 7),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: widget.suggestedFeatures.take(6).map((f) {
                  final color = f['color'] as Color? ?? cs.primary;
                  return ActionChip(
                    avatar: Icon(f['icon'] as IconData? ?? Icons.star_rounded, size: 16, color: color),
                    label: Text(f['title'] as String? ?? '', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    onPressed: () => widget.onOpenFeature(f['id'] as String, f['title'] as String? ?? ''),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.star_rounded, size: 16, color: Color(0xFFF59E0B)),
                const SizedBox(width: 5),
                Text('Yêu thích (${widget.favFeatures.length})',
                    style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w800)),
                const Spacer(),
                Text('Nhấn giữ để ghim', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 8),
            if (widget.favFeatures.isNotEmpty)
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 9,
                crossAxisSpacing: 9,
                childAspectRatio: 0.96,
                children: widget.favFeatures.map((f) => _buildIconTile(f, cs)).toList(),
              )
            else
              _buildEmptyFavBox(cs),
          ] else ...[
            _buildTierBanner(_kHubDefs.firstWhere((h) => h.tier == _l1Tab), cs),
            const SizedBox(height: 11),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 9,
              crossAxisSpacing: 9,
              childAspectRatio: 0.96,
              children: _byTier(_l1Tab).map((f) => _buildIconTile(f, cs)).toList(),
            ),
          ],
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  Widget _buildBentoHubMini(_HubDef h, ColorScheme cs) {
    final unlocked = VipFeatureGate.isUnlocked(h.tier);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () => widget.onOpenFeature(h.id, h.title),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                h.color.withValues(alpha: widget.isDark ? 0.28 : 0.14),
                h.color.withValues(alpha: widget.isDark ? 0.10 : 0.04),
              ],
            ),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: h.color.withValues(alpha: widget.isDark ? 0.44 : 0.30)),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: h.color, borderRadius: BorderRadius.circular(10)),
                child: Icon(h.icon, size: 19, color: Colors.white),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            h.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (!unlocked)
                          Icon(Icons.lock_rounded, size: 12, color: cs.onSurfaceVariant),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      h.sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.2, color: cs.onSurfaceVariant, height: 1.15),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTierBanner(_HubDef h, ColorScheme cs) {
    final unlocked = VipFeatureGate.isUnlocked(h.tier);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => widget.onOpenFeature(h.id, h.title),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                h.color.withValues(alpha: widget.isDark ? 0.30 : 0.16),
                h.color.withValues(alpha: widget.isDark ? 0.10 : 0.05),
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: h.color.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: h.color, borderRadius: BorderRadius.circular(13)),
                child: Icon(h.icon, size: 23, color: Colors.white),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(h.title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: unlocked ? h.color.withValues(alpha: 0.18) : Colors.grey.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            unlocked ? 'Đã mở' : 'Cần nâng cấp',
                            style: TextStyle(
                              fontSize: 9.8,
                              fontWeight: FontWeight.w800,
                              color: unlocked ? h.color : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(h.sub, style: TextStyle(fontSize: 11.8, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, size: 14, color: h.color),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyFavBox(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: widget.isDark ? const Color(0xFF162032) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
      ),
      child: Text(
        'Chưa ghim công cụ nào. Nhấn giữ vào bất kỳ công cụ nào để ghim vào Yêu thích.',
        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
      ),
    );
  }

  // ==================== LAYOUT 2: SUPER-APP 4 CỘT ====================

  Widget _buildLayout2(ColorScheme cs) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      children: [
        _buildSearchBar(cs, compact: true),
        const SizedBox(height: 10),
        if (widget.searchQuery.trim().isNotEmpty)
          _buildSearchResults(cs)
        else ...[
          // 4 Nút tròn Trung tâm (Super-App style)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: widget.isDark ? const Color(0xFF162032) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: _kHubDefs.map((h) {
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => widget.onOpenFeature(h.id, h.title),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [h.color, h.color.withValues(alpha: 0.72)],
                          ),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: h.color.withValues(alpha: 0.3),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(h.icon, size: 22, color: Colors.white),
                      ),
                      const SizedBox(height: 5),
                      Text(h.shortTitle, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          if (widget.favFeatures.isNotEmpty) ...[
            const SizedBox(height: 11),
            const Text('Ghim nhanh', style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 7,
              crossAxisSpacing: 7,
              childAspectRatio: 0.86,
              children: widget.favFeatures.map((f) => _buildIconTile(f, cs, dense4Col: true)).toList(),
            ),
          ],
          for (final h in _kHubDefs) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: h.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  '${h.title} (${_byTier(h.tier).length})',
                  style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: h.color),
                ),
              ],
            ),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 7,
              crossAxisSpacing: 7,
              childAspectRatio: 0.86,
              children: _byTier(h.tier).map((f) => _buildIconTile(f, cs, dense4Col: true)).toList(),
            ),
          ],
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  // ==================== LAYOUT 3: THANH VAI TRÒ CẠNH TRÁI (SIDEBAR RAIL) ====================

  Widget _buildLayout3(ColorScheme cs) {
    const railItems = [
      ('all', 'Tất cả', Icons.apps_rounded, Color(0xFF64748B)),
      ('fav', 'Đã ghim', Icons.star_rounded, Color(0xFFF59E0B)),
      ('free', 'FREE', Icons.check_circle_rounded, Color(0xFF10B981)),
      ('vip1', 'GVBM', Icons.auto_stories_rounded, Color(0xFF0284C7)),
      ('vip2', 'GVCN', Icons.school_rounded, Color(0xFFEA580C)),
      ('vip3', 'BGH', Icons.workspace_premium_rounded, Color(0xFFD97706)),
    ];

    final List<Map<String, dynamic>> activeItems;
    if (widget.searchQuery.trim().isNotEmpty) {
      activeItems = _searchMatches;
    } else if (_l3Rail == 'all') {
      activeItems = widget.visibleFeatures;
    } else if (_l3Rail == 'fav') {
      activeItems = widget.favFeatures;
    } else {
      activeItems = _byTier(_l3Rail);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: _buildSearchBar(cs, compact: true),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Fixed Left Rail
              Container(
                width: 74,
                margin: const EdgeInsets.only(left: 8, bottom: 12),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: widget.isDark ? const Color(0xFF131C2E) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: widget.isDark ? const Color(0xFF263348) : const Color(0xFFE2E8F0)),
                ),
                child: ListView.separated(
                  itemCount: railItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder: (_, idx) {
                    final r = railItems[idx];
                    final selected = _l3Rail == r.$1;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _l3Rail = r.$1),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: selected ? r.$4.withValues(alpha: widget.isDark ? 0.25 : 0.14) : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: selected ? Border.all(color: r.$4, width: 1.3) : null,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(r.$3, size: 20, color: selected ? r.$4 : cs.onSurfaceVariant),
                            const SizedBox(height: 4),
                            Text(
                              r.$2,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10.2,
                                fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                                color: selected ? r.$4 : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              // Right Full-Title Cards
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(0, 0, 12, 24),
                  itemCount: activeItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 7),
                  itemBuilder: (_, idx) => _buildWideRowCard(activeItems[idx], cs, showStarButton: false),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==================== LAYOUT 4: THẺ TRƯỢT NGANG (CAROUSEL) ====================

  Widget _buildLayout4(ColorScheme cs) {
    Widget buildCarouselCard(Map<String, dynamic> f) {
      final id = f['id'] as String;
      final title = f['title'] as String? ?? '';
      final sub = f['sub'] as String? ?? '';
      final icon = f['icon'] as IconData? ?? Icons.apps_rounded;
      final color = f['color'] as Color? ?? cs.primary;
      final tier = f['tier'] as String? ?? 'free';
      final unlocked = VipFeatureGate.isUnlocked(tier);
      final isFav = widget.favIds.contains(id);

      return SizedBox(
        width: 146,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => widget.onOpenFeature(id, title),
            onLongPress: () => widget.onToggleFav(id),
            child: Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: widget.isDark ? const Color(0xFF162032) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isFav
                      ? const Color(0xFFF59E0B).withValues(alpha: 0.65)
                      : (widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: widget.isDark ? 0.24 : 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, size: 19, color: unlocked ? color : cs.onSurfaceVariant),
                      ),
                      const Spacer(),
                      if (isFav)
                        const Icon(Icons.star_rounded, size: 15, color: Color(0xFFF59E0B))
                      else if (!unlocked)
                        Icon(Icons.lock_rounded, size: 14, color: cs.onSurfaceVariant),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w800, height: 1.18),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.4, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        _buildSearchBar(cs),
        const SizedBox(height: 9),
        _buildRoleStrip(cs),
        const SizedBox(height: 10),
        if (widget.searchQuery.trim().isNotEmpty)
          _buildSearchResults(cs)
        else ...[
          if (widget.favFeatures.isNotEmpty) ...[
            const Text('★ Đã ghim Yêu thích', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
            const SizedBox(height: 7),
            SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: widget.favFeatures.length,
                separatorBuilder: (_, __) => const SizedBox(width: 9),
                itemBuilder: (_, i) => buildCarouselCard(widget.favFeatures[i]),
              ),
            ),
            const SizedBox(height: 12),
          ],
          for (final h in _kHubDefs) ...[
            Row(
              children: [
                Icon(h.icon, size: 17, color: h.color),
                const SizedBox(width: 6),
                Text(h.title, style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900, color: h.color)),
                const Spacer(),
                TextButton(
                  onPressed: () => widget.onOpenFeature(h.id, h.title),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Mở Hub →', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _byTier(h.tier).length,
                separatorBuilder: (_, __) => const SizedBox(width: 9),
                itemBuilder: (_, i) => buildCarouselCard(_byTier(h.tier)[i]),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  // ==================== LAYOUT 5: CÔNG VIỆC HÔM NAY + NGĂN KÉO NHANH ====================

  Widget _buildLayout5(ColorScheme cs) {
    final now = DateTime.now();
    const weekdays = ['Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'Chủ nhật'];
    final wd = weekdays[(now.weekday - 1).clamp(0, 6)];
    final dateStr =
        '$wd, ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';

    const hotIds = ['__tab_tkb', '__native_diem_danh', '__native_kyso_sdth', '__native_so_diem_gv'];
    final hotFeatures = hotIds
        .map((hid) => widget.visibleFeatures.where((f) => f['id'] == hid).toList())
        .where((l) => l.isNotEmpty)
        .map((l) => l.first)
        .toList();

    final drawerList = _l5Tier == 'all' ? widget.visibleFeatures : _byTier(_l5Tier);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        _buildSearchBar(cs),
        const SizedBox(height: 10),
        if (widget.searchQuery.trim().isNotEmpty)
          _buildSearchResults(cs)
        else ...[
          // Today Hero Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  cs.primary,
                  cs.primary.withValues(alpha: 0.72),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.wb_sunny_rounded, color: Colors.white, size: 28),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hôm nay • $dateStr',
                        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.shortRoles.isNotEmpty
                            ? 'Vai trò: ${widget.shortRoles.join(' • ')}'
                            : '4 lối tắt giảng dạy nhanh mỗi ngày',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // 4 Big Hot Action Cards
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.05,
            children: hotFeatures.map((f) {
              final color = f['color'] as Color? ?? cs.primary;
              return Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(15),
                child: InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () => widget.onOpenFeature(f['id'] as String, f['title'] as String? ?? ''),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: widget.isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: color.withValues(alpha: 0.42)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(11)),
                          child: Icon(f['icon'] as IconData? ?? Icons.apps_rounded, size: 20, color: Colors.white),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            f['title'] as String? ?? '',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, height: 1.15),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          // Segmented Drawer Filter
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in const [
                  ('all', 'Tất cả'),
                  ('free', 'FREE'),
                  ('vip1', 'GVBM'),
                  ('vip2', 'GVCN'),
                  ('vip3', 'BGH'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(t.$2, style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700)),
                      selected: _l5Tier == t.$1,
                      onSelected: (_) => setState(() => _l5Tier = t.$1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.96,
            children: drawerList.map((f) => _buildIconTile(f, cs)).toList(),
          ),
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  // ==================== LAYOUT 6: BENTO KPI WIDGET ====================

  Widget _buildLayout6(ColorScheme cs) {
    Widget buildKpiHubCard(_HubDef h) {
      final count = _byTier(h.tier).length;
      final unlocked = VipFeatureGate.isUnlocked(h.tier);
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => widget.onOpenFeature(h.id, h.title),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  h.color.withValues(alpha: widget.isDark ? 0.30 : 0.16),
                  h.color.withValues(alpha: widget.isDark ? 0.10 : 0.04),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: h.color.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: h.color, borderRadius: BorderRadius.circular(10)),
                      child: Icon(h.icon, size: 18, color: Colors.white),
                    ),
                    const Spacer(),
                    Text(
                      '$count',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: h.color),
                    ),
                  ],
                ),
                const Spacer(),
                Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900)),
                const SizedBox(height: 2),
                Text(
                  unlocked ? '${h.sub}' : 'Cần nâng cấp gói',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.6, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        _buildSearchBar(cs),
        const SizedBox(height: 9),
        _buildRoleStrip(cs),
        const SizedBox(height: 10),
        if (widget.searchQuery.trim().isNotEmpty)
          _buildSearchResults(cs)
        else ...[
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 9,
            crossAxisSpacing: 9,
            childAspectRatio: 1.38,
            children: _kHubDefs.map(buildKpiHubCard).toList(),
          ),
          const SizedBox(height: 13),
          const Text('Tất cả công cụ (Bento 2 cột)', style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.35,
            children: widget.visibleFeatures.map((f) {
              final color = f['color'] as Color? ?? cs.primary;
              final id = f['id'] as String;
              final isFav = widget.favIds.contains(id);
              return Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => widget.onOpenFeature(id, f['title'] as String? ?? ''),
                  onLongPress: () => widget.onToggleFav(id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: widget.isDark ? const Color(0xFF162032) : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isFav
                            ? const Color(0xFFF59E0B).withValues(alpha: 0.6)
                            : (widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: widget.isDark ? 0.22 : 0.13),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(f['icon'] as IconData? ?? Icons.apps_rounded, size: 18, color: color),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            f['title'] as String? ?? '',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.6, fontWeight: FontWeight.w800, height: 1.15),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  // ==================== LAYOUT 7: THẺ XẾP GỌN (ACCORDION) ====================

  Widget _buildLayout7(ColorScheme cs) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        _buildSearchBar(cs),
        const SizedBox(height: 9),
        _buildRoleStrip(cs),
        const SizedBox(height: 10),
        if (widget.searchQuery.trim().isNotEmpty)
          _buildSearchResults(cs)
        else ...[
          for (final h in _kHubDefs) ...[
            (() {
              final expanded = _l7Expanded.contains(h.tier);
              final items = _byTier(h.tier);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: widget.isDark ? const Color(0xFF162032) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: expanded
                        ? h.color.withValues(alpha: 0.55)
                        : (widget.isDark ? const Color(0xFF283548) : const Color(0xFFE2E8F0)),
                  ),
                ),
                child: Column(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setState(() {
                        if (expanded) {
                          _l7Expanded.remove(h.tier);
                        } else {
                          _l7Expanded.add(h.tier);
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: h.color,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(h.icon, size: 19, color: Colors.white),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${h.title} (${items.length})',
                                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
                                  Text(h.sub,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                                ],
                              ),
                            ),
                            Icon(
                              expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                              color: h.color,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (expanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                        child: GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.96,
                          children: items.map((f) => _buildIconTile(f, cs)).toList(),
                        ),
                      ),
                  ],
                ),
              );
            })(),
          ],
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  // ==================== LAYOUT 8: DANH SÁCH TỐI GIẢN (PRO LIST) ====================

  Widget _buildLayout8(ColorScheme cs) {
    final List<Map<String, dynamic>> rows;
    if (widget.searchQuery.trim().isNotEmpty) {
      rows = _searchMatches;
    } else if (_l8Tier == 'all') {
      rows = widget.visibleFeatures;
    } else if (_l8Tier == 'fav') {
      rows = widget.favFeatures;
    } else {
      rows = _byTier(_l8Tier);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        _buildSearchBar(cs),
        const SizedBox(height: 9),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final t in const [
                ('all', 'Tất cả'),
                ('fav', '★ Yêu thích'),
                ('free', 'FREE'),
                ('vip1', 'GVBM'),
                ('vip2', 'GVCN'),
                ('vip3', 'BGH'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(t.$2, style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700)),
                    selected: _l8Tier == t.$1,
                    onSelected: (_) => setState(() => _l8Tier = t.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final f in rows) ...[
          _buildWideRowCard(f, cs, showStarButton: true),
          const SizedBox(height: 7),
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  // ==================== LAYOUT 9: THEO LUỒNG CÔNG VIỆC (WORKFLOW) ====================

  Widget _buildLayout9(ColorScheme cs) {
    const groups = [
      (
        'Đầu giờ & Hàng ngày',
        Icons.wb_twilight_rounded,
        Color(0xFF10B981),
        {
          '__tab_tkb',
          '__native_daily_reminder',
          '__native_diem_danh',
          '__native_student_count',
          '__tab_alerts',
          '__tab_search',
          '__tab_vnedu',
          '__native_school_info',
        },
      ),
      (
        'Trong tiết & Giảng dạy',
        Icons.menu_book_rounded,
        Color(0xFF0284C7),
        {
          '__native_kyso_sdth',
          'lbg',
          '__native_so_diem_gv',
          '__native_handwriting_scan',
          '__native_gvbm_hub',
          '__native_giao_an',
          '__native_khdh',
          'sdb',
        },
      ),
      (
        'Chủ nhiệm & Hệ thống',
        Icons.school_rounded,
        Color(0xFFEA580C),
        {
          '__native_gvcn_hub',
          '__native_lop_va_anh',
          'soket',
          '__native_auto_log',
          'info',
          '__tab_settings',
        },
      ),
      (
        'Điều hành BGH & Báo cáo',
        Icons.workspace_premium_rounded,
        Color(0xFFD97706),
        {
          '__native_bgh_dashboard',
          '__native_tkb_builder',
          '__native_report_builder',
          '__native_exam_schedule',
          'school-ot',
          '__native_salary_allowance',
          'daythay',
          '__native_free_periods',
        },
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        _buildSearchBar(cs),
        const SizedBox(height: 9),
        _buildRoleStrip(cs),
        const SizedBox(height: 10),
        if (widget.searchQuery.trim().isNotEmpty)
          _buildSearchResults(cs)
        else ...[
          for (final g in groups) ...[
            (() {
              final items = widget.visibleFeatures
                  .where((f) => g.$4.contains(f['id'] as String))
                  .toList();
              if (items.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(g.$2, size: 17, color: g.$3),
                      const SizedBox(width: 6),
                      Text(
                        '${g.$1} (${items.length})',
                        style: TextStyle(fontSize: 13.2, fontWeight: FontWeight.w900, color: g.$3),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.90,
                    children: items.map((f) => _buildIconTile(f, cs, showTierPill: true)).toList(),
                  ),
                  const SizedBox(height: 14),
                ],
              );
            })(),
          ],
        ],
        _buildHiddenFooter(),
      ],
    );
  }

  // ==================== LAYOUT 10: THANH HUB THUẬN TAY 1 NGÓN (BOTTOM THUMB BAR) ====================

  Widget _buildLayout10(ColorScheme cs) {
    final activeHub = _kHubDefs.firstWhere(
      (h) => h.tier == _l10Tier,
      orElse: () => _kHubDefs.first,
    );
    final items = _byTier(activeHub.tier);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            children: [
              _buildSearchBar(cs),
              const SizedBox(height: 10),
              if (widget.searchQuery.trim().isNotEmpty)
                _buildSearchResults(cs)
              else ...[
                _buildTierBanner(activeHub, cs),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 9,
                  crossAxisSpacing: 9,
                  childAspectRatio: 0.96,
                  children: items.map((f) => _buildIconTile(f, cs)).toList(),
                ),
                if (widget.favFeatures.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('★ Đã ghim Yêu thích', style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 7),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.96,
                    children: widget.favFeatures.map((f) => _buildIconTile(f, cs)).toList(),
                  ),
                ],
              ],
              _buildHiddenFooter(),
            ],
          ),
        ),
        // Docked Bottom Floating 4-Hub Thumb Bar
        Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: widget.isDark ? const Color(0xFF162032) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cs.primary.withValues(alpha: 0.35), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: widget.isDark ? 0.35 : 0.10),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: _kHubDefs.map((h) {
              final selected = _l10Tier == h.tier;
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(13),
                  onTap: () => setState(() => _l10Tier = h.tier),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: selected ? h.color : Colors.transparent,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(h.icon, size: 18, color: selected ? Colors.white : h.color),
                        const SizedBox(height: 2),
                        Text(
                          h.shortTitle,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: selected ? Colors.white : cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    switch (widget.layoutId) {
      case 'layout_2':
        return _buildLayout2(cs);
      case 'layout_3':
        return _buildLayout3(cs);
      case 'layout_4':
        return _buildLayout4(cs);
      case 'layout_5':
        return _buildLayout5(cs);
      case 'layout_6':
        return _buildLayout6(cs);
      case 'layout_7':
        return _buildLayout7(cs);
      case 'layout_8':
        return _buildLayout8(cs);
      case 'layout_9':
        return _buildLayout9(cs);
      case 'layout_10':
        return _buildLayout10(cs);
      case 'layout_1':
      default:
        return _buildLayout1(cs);
    }
  }
}
