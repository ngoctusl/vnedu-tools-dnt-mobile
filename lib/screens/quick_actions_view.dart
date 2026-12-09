import 'package:flutter/material.dart';
import '../models/account_model.dart';

class QuickActionsView extends StatelessWidget {
  final VnEduAccount? activeAccount;
  final VoidCallback onGoTeacher;
  final Future<void> Function(String tabId) onOpenToolTab;
  final Future<void> Function(String action, {String? openTabAfter}) onRunAction;
  final VoidCallback onOpenAccounts;

  const QuickActionsView({
    super.key,
    required this.activeAccount,
    required this.onGoTeacher,
    required this.onOpenToolTab,
    required this.onRunAction,
    required this.onOpenAccounts,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Account summary card
        Card(
          elevation: 0,
          color: cs.primaryContainer.withValues(alpha: 0.45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: cs.primary.withValues(alpha: 0.2)),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: cs.primary,
              foregroundColor: Colors.white,
              child: const Icon(Icons.person_rounded),
            ),
            title: Text(
              activeAccount != null
                  ? (activeAccount!.label.isNotEmpty
                      ? activeAccount!.label
                      : activeAccount!.username)
                  : 'Chưa cấu hình tài khoản vnEdu',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              activeAccount != null
                  ? 'Tài khoản mặc định: ${activeAccount!.username}'
                  : 'Chạm để thêm tài khoản và bật tự động đăng nhập',
            ),
            trailing: FilledButton.tonal(
              onPressed: onOpenAccounts,
              child: const Text('Quản lý'),
            ),
          ),
        ),
        const SizedBox(height: 14),

        const Text(
          'Điều hướng & Tự động hóa nhanh',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),

        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.42,
          children: [
            _ActionTile(
              icon: Icons.school_rounded,
              color: const Color(0xFF1D4ED8),
              title: 'Vào Giáo viên',
              subtitle: 'Tự mở cổng Giáo viên',
              onTap: onGoTeacher,
            ),
            _ActionTile(
              icon: Icons.notifications_active_rounded,
              color: const Color(0xFFD97706),
              title: 'Quét tiết chưa ký',
              subtitle: 'Kiểm tra SĐB đến hôm nay',
              onTap: () => onRunAction(
                'REFRESH_UNSIGNED_ALERTS',
                openTabAfter: 'autosign',
              ),
            ),
            _ActionTile(
              icon: Icons.edit_document,
              color: const Color(0xFF059669),
              title: 'Tự động ký SĐB',
              subtitle: 'Chạy kịch bản ký sổ',
              onTap: () => onRunAction('START_AUTO', openTabAfter: 'autosign'),
            ),
            _ActionTile(
              icon: Icons.calendar_month_rounded,
              color: const Color(0xFF7C3AED),
              title: 'Xuất & Ký số LBG',
              subtitle: 'Điền người ký & kết chuyển',
              onTap: () => onOpenToolTab('lbg'),
            ),
            _ActionTile(
              icon: Icons.bar_chart_rounded,
              color: const Color(0xFF0284C7),
              title: 'Sơ kết GVCN',
              subtitle: 'Tự điền bảng sơ kết tuần',
              onTap: () => onRunAction('RUN_SO_KET', openTabAfter: 'soket'),
            ),
            _ActionTile(
              icon: Icons.menu_book_rounded,
              color: const Color(0xFFEA580C),
              title: 'Up Giáo án nhanh',
              subtitle: 'Phân công & nộp giáo án',
              onTap: () => onOpenToolTab('upga'),
            ),
            _ActionTile(
              icon: Icons.fact_check_rounded,
              color: const Color(0xFF0D9488),
              title: 'Kiểm tra KHDH & SĐB',
              subtitle: 'Soi nhảy tiết PPCT',
              onTap: () => onOpenToolTab('khdh'),
            ),
            _ActionTile(
              icon: Icons.swap_horiz_rounded,
              color: const Color(0xFFDB2777),
              title: 'Tìm GV dạy thay',
              subtitle: 'Quét lịch trống giáo viên',
              onTap: () => onOpenToolTab('daythay'),
            ),
          ],
        ),
        const SizedBox(height: 14),

        OutlinedButton.icon(
          onPressed: () =>
              onRunAction('REFRESH_LOGIN_INFO', openTabAfter: 'info'),
          icon: const Icon(Icons.verified_user_outlined),
          label: const Text('Quét lại phiên đăng nhập & danh sách lớp (Info)'),
        ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.22)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: color, size: 28),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
