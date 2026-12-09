import 'package:flutter/material.dart';
import '../services/offline_cache_service.dart';

class NotificationsScreen extends StatelessWidget {
  final OfflineDashboardData data;
  final bool hasAccount;
  final bool isSyncing;
  final Future<void> Function() onSyncOfflineData;
  final void Function(int tuan, int thuNum) onJumpToTimetable;
  final VoidCallback onJumpToKhdhIssues;
  final VoidCallback onJumpToAccounts;

  const NotificationsScreen({
    super.key,
    required this.data,
    required this.hasAccount,
    required this.isSyncing,
    required this.onSyncOfflineData,
    required this.onJumpToTimetable,
    required this.onJumpToKhdhIssues,
    required this.onJumpToAccounts,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasAnyAlert =
        !hasAccount || data.unsignedAlerts.isNotEmpty || data.ppctIssueCount > 0;

    return RefreshIndicator(
      onRefresh: onSyncOfflineData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          // Sync summary card
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: cs.primary.withValues(alpha: 0.12),
                foregroundColor: cs.primary,
                child: const Icon(Icons.sync_rounded),
              ),
              title: const Text(
                'Trạng thái đồng bộ dữ liệu',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
              ),
              subtitle: Text(
                data.lastSyncedAt.isNotEmpty
                    ? 'Đã lưu offline lúc ${data.lastSyncedAt} • ${data.lessons.length} tiết TKB, ${data.students.length} HS'
                    : 'Chưa đồng bộ dữ liệu offline về máy',
                style: const TextStyle(fontSize: 12.5),
              ),
              trailing: FilledButton.tonal(
                onPressed: isSyncing ? null : onSyncOfflineData,
                child: Text(isSyncing ? 'Đang tải' : 'Đồng bộ'),
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (!hasAccount)
            Card(
              color: isDark ? const Color(0xFF172554) : const Color(0xFFE0F2FE),
              child: ListTile(
                leading: const Icon(Icons.key_rounded, color: Color(0xFF1D4ED8)),
                title: const Text(
                  'Chưa lưu tài khoản đăng nhập',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                subtitle: const Text(
                  'Lưu tài khoản trong tab Tài khoản để tự động đăng nhập SSO vnEdu.',
                  style: TextStyle(fontSize: 12.5),
                ),
                trailing: TextButton(
                  onPressed: onJumpToAccounts,
                  child: const Text('Cài đặt'),
                ),
              ),
            ),

          if (data.ppctIssueCount > 0) ...[
            const SizedBox(height: 6),
            Card(
              color: isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2),
              child: ListTile(
                leading:
                    Icon(Icons.rule_folder_rounded, color: Colors.red.shade700),
                title: Text(
                  'Cảnh báo nhảy tiết PPCT (${data.ppctIssueCount} dòng)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: isDark ? const Color(0xFFFCA5A5) : Colors.red.shade800,
                  ),
                ),
                subtitle: const Text(
                  'Chạm để mở Kế hoạch dạy học kiểm tra và sửa lại phân phối chương trình.',
                  style: TextStyle(fontSize: 12.5),
                ),
                trailing: TextButton(
                  onPressed: onJumpToKhdhIssues,
                  child: const Text('Kiểm tra'),
                ),
                onTap: onJumpToKhdhIssues,
              ),
            ),
          ],

          const SizedBox(height: 14),
          Row(
            children: [
              const Text(
                'Cảnh báo tiết chưa ký Sổ đầu bài',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (data.unsignedAlerts.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '${data.unsignedAlerts.length} lượt',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isDark ? const Color(0xFFFDBA74) : Colors.orange.shade900,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          if (data.unsignedAlerts.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      hasAnyAlert
                          ? Icons.check_circle_outline_rounded
                          : Icons.notifications_none_rounded,
                      size: 42,
                      color: Colors.teal,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.lastSyncedAt.isEmpty
                          ? 'Chưa có dữ liệu cảnh báo. Hãy đăng nhập vnEdu và bấm Đồng bộ.'
                          : 'Tuyệt vời! Hiện không có tiết nào chưa ký Sổ đầu bài.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          else
            ...data.unsignedAlerts.map(
              (a) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Colors.orange.withValues(alpha: 0.14),
                    foregroundColor: isDark ? const Color(0xFFFDBA74) : Colors.orange.shade900,
                    child: Text(
                      a.lop,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  title: Text(
                    '${a.mon} • Tuần ${a.tuan}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    '${a.thuBuoi} • ${a.tiet} • Ngày ${a.ngay} (${a.soTiet} tiết)',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => onJumpToTimetable(a.tuan, a.thuNum),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
