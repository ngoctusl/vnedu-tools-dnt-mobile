import 'package:flutter/material.dart';
import '../services/offline_cache_service.dart';
import '../services/lesson_alarm_service.dart';

class NotificationsScreen extends StatelessWidget {
  final OfflineDashboardData data;
  final LessonBellSettings bellSettings;
  final bool hasAccount;
  final bool isSyncing;
  final Future<void> Function() onSyncOfflineData;
  final void Function(int tuan, int thuNum) onJumpToTimetable;
  final VoidCallback onJumpToKhdhIssues;
  final VoidCallback onJumpToAccounts;
  final VoidCallback onJumpToKySoSdb;
  final Future<void> Function() onAutoFillSoKetGvcn;
  final bool isFillingSoKet;

  const NotificationsScreen({
    super.key,
    required this.data,
    required this.bellSettings,
    required this.hasAccount,
    required this.isSyncing,
    required this.onSyncOfflineData,
    required this.onJumpToTimetable,
    required this.onJumpToKhdhIssues,
    required this.onJumpToAccounts,
    required this.onJumpToKySoSdb,
    required this.onAutoFillSoKetGvcn,
    this.isFillingSoKet = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final finishedUnsignedAlerts =
        LessonAlarmService.filterFinishedUnsignedAlerts(
      data.unsignedAlerts,
      bellSettings,
    );
    final needCreateNextWeekLbg =
        LessonAlarmService.shouldShowNextWeekLbgReminder(
      data.lessons,
      bellSettings,
    );
    final kySoTotalPending = data.kySoGvbmPendingCount +
        data.kySoGvcnReadyCount +
        data.kySoBghPendingCount;
    final showKySoAlert =
        bellSettings.kySoSdbReminderEnabled && kySoTotalPending > 0;
    final showSoKetAlert = bellSettings.soKetGvcnReminderEnabled &&
        data.soKetMissingWeekLabels.isNotEmpty;
    final hasAnyAlert = !hasAccount ||
        showKySoAlert ||
        showSoKetAlert ||
        needCreateNextWeekLbg ||
        finishedUnsignedAlerts.isNotEmpty ||
        data.ppctIssueCount > 0;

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
                leading: Icon(Icons.key_rounded, color: isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8)),
                title: const Text(
                  'Chưa lưu tài khoản đăng nhập',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                subtitle: const Text(
                  'Lưu tài khoản trong tab Cài đặt để tự động đăng nhập SSO vnEdu.',
                  style: TextStyle(fontSize: 12.5),
                ),
                trailing: TextButton(
                  onPressed: onJumpToAccounts,
                  child: const Text('Cài đặt'),
                ),
              ),
            ),

          if (showKySoAlert) ...[
            const SizedBox(height: 6),
            Card(
              color: isDark ? const Color(0xFF1E1B4B) : const Color(0xFFEEF2FF),
              child: ListTile(
                leading: Icon(
                  Icons.draw_rounded,
                  color: isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4338CA),
                ),
                title: Text(
                  'Có $kySoTotalPending tệp SĐB điện tử cần ký số',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: isDark ? const Color(0xFFE0E7FF) : const Color(0xFF312E81),
                  ),
                ),
                subtitle: Text(
                  [
                    if (data.kySoGvbmPendingCount > 0)
                      '${data.kySoGvbmPendingCount} tệp GVBM',
                    if (data.kySoGvcnReadyCount > 0)
                      '${data.kySoGvcnReadyCount} tệp GVCN đã đủ môn phụ',
                    if (data.kySoBghPendingCount > 0)
                      '${data.kySoBghPendingCount} tệp BGH',
                    if (data.kySoPendingNames.isNotEmpty)
                      data.kySoPendingNames.take(3).join(', ') +
                          (data.kySoPendingNames.length > 3 ? '...' : ''),
                  ].join(' • '),
                  style: const TextStyle(fontSize: 12.5),
                ),
                trailing: TextButton(
                  onPressed: onJumpToKySoSdb,
                  child: const Text('Ký số ngay'),
                ),
                onTap: onJumpToKySoSdb,
              ),
            ),
          ],

          if (showSoKetAlert) ...[
            const SizedBox(height: 6),
            Card(
              color: isDark ? const Color(0xFF042F2E) : const Color(0xFFF0FDFA),
              child: ListTile(
                leading: Icon(
                  Icons.fact_check_rounded,
                  color: isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
                ),
                title: Text(
                  'Chưa điền Sơ kết GVCN Tháng ${data.soKetMonth} (${data.soKetMissingWeekLabels.length} tuần)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: isDark ? const Color(0xFFCCFBF1) : const Color(0xFF115E59),
                  ),
                ),
                subtitle: Text(
                  '${data.soKetLopName.isNotEmpty ? 'Lớp ${data.soKetLopName} • ' : ''}${data.soKetMissingWeekLabels.join(', ')}${data.soKetTotalWeeksInMonth > 0 ? ' (Tháng có ${data.soKetTotalWeeksInMonth} tuần theo LBG)' : ''}',
                  style: const TextStyle(fontSize: 12.5),
                ),
                trailing: FilledButton.tonal(
                  onPressed: isFillingSoKet ? null : onAutoFillSoKetGvcn,
                  child: Text(isFillingSoKet ? 'Đang điền...' : 'Điền ngay'),
                ),
              ),
            ),
          ],

          if (needCreateNextWeekLbg) ...[
            const SizedBox(height: 6),
            Card(
              color: isDark ? const Color(0xFF422006) : const Color(0xFFFFFBEB),
              child: ListTile(
                leading: Icon(
                  Icons.event_note_rounded,
                  color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                ),
                title: Text(
                  'Chưa tạo Lịch báo giảng tuần sau',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E),
                  ),
                ),
                subtitle: Text(
                  'Tuần tới (${LessonAlarmService.nextWeekRangeLabel()}) chưa có tiết nào trong LBG (nhắc từ ${LessonAlarmService.weekdayLabel(bellSettings.lbgNextWeekReminderWeekday)}). Chạm để mở Lịch báo giảng.',
                  style: const TextStyle(fontSize: 12.5),
                ),
                trailing: TextButton(
                  onPressed: onJumpToKhdhIssues,
                  child: const Text('Tạo LBG'),
                ),
                onTap: onJumpToKhdhIssues,
              ),
            ),
          ],

          if (data.ppctIssueCount > 0) ...[
            const SizedBox(height: 6),
            Card(
              color: isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2),
              child: ListTile(
                leading:
                    Icon(Icons.rule_folder_rounded, color: isDark ? const Color(0xFFFCA5A5) : Colors.red.shade700),
                title: Text(
                  'Cảnh báo nhảy tiết PPCT (${data.ppctIssueCount} dòng)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: isDark ? const Color(0xFFFCA5A5) : Colors.red.shade800,
                  ),
                ),
                subtitle: const Text(
                  'Chạm để mở Lịch báo giảng kiểm tra và phân tích KHDH.',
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
              if (finishedUnsignedAlerts.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '${finishedUnsignedAlerts.length} lượt',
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

          if (finishedUnsignedAlerts.isEmpty)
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
                      color: isDark ? const Color(0xFF2DD4BF) : Colors.teal.shade700,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.lastSyncedAt.isEmpty
                          ? 'Chưa có dữ liệu cảnh báo. Hãy đăng nhập vnEdu và bấm Đồng bộ.'
                          : (data.unsignedAlerts.isNotEmpty ? 'Hiện chưa có tiết nào đã dạy xong mà chưa ký Sổ đầu bài (tiết chưa hết giờ sẽ tự hiện sau khi hết tiết).' : 'Tuyệt vời! Hiện không có tiết nào chưa ký Sổ đầu bài.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          else
            ...finishedUnsignedAlerts.map(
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
