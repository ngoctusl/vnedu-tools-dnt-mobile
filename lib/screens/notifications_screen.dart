import 'package:flutter/material.dart';
import '../services/offline_cache_service.dart';
import '../services/auto_activity_log_service.dart';
import '../services/lesson_alarm_service.dart';
import '../services/law_update_service.dart';

class NotificationsScreen extends StatelessWidget {
  final OfflineDashboardData data;
  final LessonBellSettings bellSettings;
  final bool hasAccount;
  final bool isSyncing;
  final Future<void> Function() onSyncOfflineData;
  final void Function(int tuan, int thuNum) onJumpToTimetable;
  final VoidCallback onJumpToKhdhIssues;
  final VoidCallback onJumpToLbgExport;
  final VoidCallback onJumpToAccounts;
  final VoidCallback onJumpToKySoSdb;
  final void Function({int subTab, String? mineFilter, bool autoSelectAll}) onJumpToGiaoAn;
  final Future<void> Function() onAutoFillSoKetGvcn;
  final bool isFillingSoKet;
  final ValueChanged<bool>? onToggleLockScreenTodo;
  final ValueChanged<String>? onChangeLiveLessonDisplayMode;
  final PendingLawUpdate? pendingLawUpdate;
  final AppliedLawConfig appliedLawConfig;
  final int lastLawCheckMs;
  final bool isCheckingLaw;
  final Future<void> Function()? onCheckLawNow;
  final Future<void> Function()? onApplyLawUpdate;
  final Future<void> Function()? onDismissLawUpdate;

  const NotificationsScreen({
    super.key,
    required this.data,
    required this.bellSettings,
    required this.hasAccount,
    required this.isSyncing,
    required this.onSyncOfflineData,
    required this.onJumpToTimetable,
    required this.onJumpToKhdhIssues,
    required this.onJumpToLbgExport,
    required this.onJumpToAccounts,
    required this.onJumpToKySoSdb,
    required this.onJumpToGiaoAn,
    required this.onAutoFillSoKetGvcn,
    this.isFillingSoKet = false,
    this.onToggleLockScreenTodo,
    this.onChangeLiveLessonDisplayMode,
    this.pendingLawUpdate,
    this.appliedLawConfig = const AppliedLawConfig(),
    this.lastLawCheckMs = 0,
    this.isCheckingLaw = false,
    this.onCheckLawNow,
    this.onApplyLawUpdate,
    this.onDismissLawUpdate,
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
    final rawFilteredPpct = LessonAlarmService.countFilteredPpctIssues(
      data.lessons,
      data.ppctIssueCount,
      bellSettings,
    );
    // Không ẩn lỗi PPCT trong Thông báo ngay cả khi người dùng lọc môn chính
    final filteredPpctIssueCount =
        rawFilteredPpct > 0 ? rawFilteredPpct : data.ppctIssueCount;
    final showGiaoAnUnsigned = data.giaoAnUnsignedGvCount > 0;
    final showGiaoAnPendingReview = data.giaoAnPendingReviewCount > 0;
    final showGiaoAnRejected = data.giaoAnRejectedCount > 0;
    final showGiaoAnMissing = data.giaoAnMissingSubjects.isNotEmpty && data.giaoAnMissingWeekNum > 0;
    final totalTaskCount = (!hasAccount ? 1 : 0) +
        (showKySoAlert ? 1 : 0) +
        (showGiaoAnUnsigned ? 1 : 0) +
        (showGiaoAnPendingReview ? 1 : 0) +
        (showGiaoAnRejected ? 1 : 0) +
        (showGiaoAnMissing ? 1 : 0) +
        (showSoKetAlert ? 1 : 0) +
        (needCreateNextWeekLbg ? 1 : 0) +
        (filteredPpctIssueCount > 0 ? 1 : 0) +
        (data.lbgMissingTransferWeeks.isNotEmpty ? 1 : 0) +
        finishedUnsignedAlerts.length +
        (pendingLawUpdate != null ? 1 : 0);
    final hasAnyAlert = totalTaskCount > 0;

    return RefreshIndicator(
      onRefresh: onSyncOfflineData,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Row(
            children: [
              const Text(
                'Nhắc nhở việc cần làm',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (totalTaskCount > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '$totalTaskCount việc',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? const Color(0xFFFDBA74)
                          : Colors.orange.shade900,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (pendingLawUpdate != null) ...[
            Card(
              elevation: 0,
              color: isDark
                  ? const Color(0xFF0F2942)
                  : const Color(0xFFEFF6FF),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.45),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.gavel_rounded,
                          color: Color(0xFF2563EB),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Phát hiện cập nhật luật mới cho giáo viên',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final line in pendingLawUpdate!.changeSummaries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• $line',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    for (final h in pendingLawUpdate!.newsHeadlines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          '📰 $h',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (pendingLawUpdate!.sourceLabel.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Nguồn: ${pendingLawUpdate!.sourceLabel}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: onApplyLawUpdate,
                            icon: const Icon(Icons.system_update_alt_rounded, size: 17),
                            label: const Text('Cập nhật dữ liệu theo luật mới'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: onDismissLawUpdate,
                          child: const Text('Bỏ qua'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (!hasAnyAlert)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      size: 42,
                      color: isDark
                          ? const Color(0xFF2DD4BF)
                          : Colors.teal.shade700,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.lastSyncedAt.isEmpty
                          ? 'Chưa có dữ liệu nhắc nhở. Hãy kéo xuống để đồng bộ với vnEdu.'
                          : 'Tuyệt vời! Hiện không có việc nào cần làm.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                      ),
                    ),
                    if (data.lastSyncedAt.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Sổ đầu bài, Ký số SmartCA, Sơ kết GVCN và Lịch báo giảng đều đã hoàn tất. Kéo xuống để kiểm tra lại.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else ...[
            if (!hasAccount)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF172554)
                    : const Color(0xFFE0F2FE),
                child: ListTile(
                  leading: Icon(
                    Icons.key_rounded,
                    color: isDark
                        ? const Color(0xFF60A5FA)
                        : const Color(0xFF1D4ED8),
                  ),
                  title: const Text(
                    'Chưa lưu tài khoản đăng nhập',
                    style:
                        TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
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

            if (showKySoAlert)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF1E1B4B)
                    : const Color(0xFFEEF2FF),
                child: ListTile(
                  leading: Icon(
                    Icons.draw_rounded,
                    color: isDark
                        ? const Color(0xFFA5B4FC)
                        : const Color(0xFF4338CA),
                  ),
                  title: Text(
                    'Có $kySoTotalPending tệp SĐB điện tử cần ký số',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFE0E7FF)
                          : const Color(0xFF312E81),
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

            if (showGiaoAnUnsigned)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF2E1065)
                    : const Color(0xFFF5F3FF),
                child: ListTile(
                  leading: Icon(
                    Icons.draw_rounded,
                    color: isDark
                        ? const Color(0xFFC4B5FD)
                        : const Color(0xFF6D28D9),
                  ),
                  title: Text(
                    'Có ${data.giaoAnUnsignedGvCount} giáo án của tôi chưa ký số',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFEDE9FE)
                          : const Color(0xFF4C1D95),
                    ),
                  ),
                  subtitle: Text(
                    data.giaoAnUnsignedNames.isNotEmpty
                        ? data.giaoAnUnsignedNames.take(3).join(', ') +
                            (data.giaoAnUnsignedNames.length > 3 ? '...' : '')
                        : 'Chạm để mở Quản lý Giáo án và ký số SmartCA.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: TextButton(
                    onPressed: () => onJumpToGiaoAn(
                      subTab: 0,
                      mineFilter: 'unsigned',
                      autoSelectAll: true,
                    ),
                    child: const Text('Ký số ngay'),
                  ),
                  onTap: () => onJumpToGiaoAn(
                    subTab: 0,
                    mineFilter: 'unsigned',
                    autoSelectAll: true,
                  ),
                ),
              ),

            if (showGiaoAnPendingReview)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF172554)
                    : const Color(0xFFEFF6FF),
                child: ListTile(
                  leading: Icon(
                    Icons.rate_review_rounded,
                    color: isDark
                        ? const Color(0xFF93C5FD)
                        : const Color(0xFF1D4ED8),
                  ),
                  title: Text(
                    'Có ${data.giaoAnPendingReviewCount} giáo án Tổ BM chờ duyệt',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFDBEAFE)
                          : const Color(0xFF1E3A8A),
                    ),
                  ),
                  subtitle: Text(
                    data.giaoAnPendingReviewNames.isNotEmpty
                        ? data.giaoAnPendingReviewNames.take(3).join(', ') +
                            (data.giaoAnPendingReviewNames.length > 3 ? '...' : '')
                        : 'Chạm để mở Quản lý Giáo án và duyệt bài.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: TextButton(
                    onPressed: () => onJumpToGiaoAn(subTab: 1),
                    child: const Text('Duyệt ngay'),
                  ),
                  onTap: () => onJumpToGiaoAn(subTab: 1),
                ),
              ),

            if (showGiaoAnRejected)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF450A0A)
                    : const Color(0xFFFEF2F2),
                child: ListTile(
                  leading: Icon(
                    Icons.assignment_late_rounded,
                    color: isDark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFB91C1C),
                  ),
                  title: Text(
                    'Có ${data.giaoAnRejectedCount} giáo án bị từ chối cần sửa',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFFEE2E2)
                          : const Color(0xFF7F1D1D),
                    ),
                  ),
                  subtitle: const Text(
                    'Chạm để mở Quản lý Giáo án, xem lý do và nộp lại.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  trailing: TextButton(
                    onPressed: () => onJumpToGiaoAn(
                      subTab: 0,
                      mineFilter: 'rejected',
                    ),
                    child: const Text('Xem ngay'),
                  ),
                  onTap: () => onJumpToGiaoAn(
                    subTab: 0,
                    mineFilter: 'rejected',
                  ),
                ),
              ),

            if (showGiaoAnMissing)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF422006)
                    : const Color(0xFFFFFBEB),
                child: ListTile(
                  leading: Icon(
                    Icons.warning_amber_rounded,
                    color: isDark
                        ? const Color(0xFFFCD34D)
                        : const Color(0xFFD97706),
                  ),
                  title: Text(
                    'Tuần ${data.giaoAnMissingWeekNum} còn thiếu ${data.giaoAnMissingSubjects.length} giáo án (theo LBG)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFFEF3C7)
                          : const Color(0xFF78350F),
                    ),
                  ),
                  subtitle: Text(
                    data.giaoAnMissingSubjects.join(', '),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: TextButton(
                    onPressed: () => onJumpToGiaoAn(subTab: 0),
                    child: const Text('Mở ngay'),
                  ),
                  onTap: () => onJumpToGiaoAn(subTab: 0),
                ),
              ),

            if (showSoKetAlert)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF042F2E)
                    : const Color(0xFFF0FDFA),
                child: ListTile(
                  leading: Icon(
                    Icons.fact_check_rounded,
                    color: isDark
                        ? const Color(0xFF2DD4BF)
                        : const Color(0xFF0F766E),
                  ),
                  title: Text(
                    'Chưa điền Sơ kết GVCN Tháng ${data.soKetMonth} (${data.soKetMissingWeekLabels.length} tuần)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFCCFBF1)
                          : const Color(0xFF115E59),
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

            if (needCreateNextWeekLbg)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF422006)
                    : const Color(0xFFFFFBEB),
                child: ListTile(
                  leading: Icon(
                    Icons.event_note_rounded,
                    color: isDark
                        ? const Color(0xFFFBBF24)
                        : const Color(0xFFD97706),
                  ),
                  title: Text(
                    'Chưa tạo Lịch báo giảng tuần sau',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFFDE68A)
                          : const Color(0xFF92400E),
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

            if (data.lbgMissingTransferWeeks.isNotEmpty)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                color: isDark
                    ? const Color(0xFFF59E0B).withValues(alpha: 0.14)
                    : const Color(0xFFFFFBEB),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: isDark
                        ? const Color(0xFFFBBF24).withValues(alpha: 0.45)
                        : const Color(0xFFFDE68A),
                  ),
                ),
                child: ListTile(
                  leading: Icon(
                    Icons.drive_file_move_rounded,
                    color: isDark
                        ? const Color(0xFFFCD34D)
                        : Colors.amber.shade800,
                  ),
                  title: Text(
                    'Chưa kết chuyển LBG đã duyệt (Tuần ${data.lbgMissingTransferWeeks.join(', ')})',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: isDark
                          ? const Color(0xFFFDE68A)
                          : Colors.amber.shade900,
                    ),
                  ),
                  subtitle: Text(
                    'BGH đã duyệt tới Tuần ${data.lbgMaxApprovedWeek}. Mở Xuất Lịch báo giảng để kết chuyển & ký số.',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: onJumpToLbgExport,
                ),
              ),
            if (filteredPpctIssueCount > 0)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: isDark
                    ? const Color(0xFF450A0A)
                    : const Color(0xFFFEF2F2),
                child: ListTile(
                  leading: Icon(
                    Icons.rule_folder_rounded,
                    color: isDark
                        ? const Color(0xFFFCA5A5)
                        : Colors.red.shade700,
                  ),
                  title: Text(
                    'Cảnh báo nhảy tiết PPCT ($filteredPpctIssueCount dòng)',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: isDark
                          ? const Color(0xFFFCA5A5)
                          : Colors.red.shade800,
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

            ...finishedUnsignedAlerts.map(
              (a) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Colors.orange.withValues(alpha: 0.14),
                    foregroundColor: isDark
                        ? const Color(0xFFFDBA74)
                        : Colors.orange.shade900,
                    child: Text(
                      a.lop,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  title: Text(
                    'Chưa ký SĐB • ${a.mon} • Tuần ${a.tuan}',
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
          FutureBuilder<List<AutoActivityLogEntry>>(
            future: AutoActivityLogService.loadLogs(),
            builder: (context, snap) {
              final all = snap.data ?? const <AutoActivityLogEntry>[];
              final cutoff = DateTime.now().subtract(const Duration(hours: 24));
              final recentErrors = all
                  .where((e) =>
                      (e.category == 'error' || e.status == 'error') &&
                      e.timestamp.isAfter(cutoff))
                  .take(5)
                  .toList();
              if (recentErrors.isEmpty) return const SizedBox.shrink();
              return Card(
                margin: const EdgeInsets.only(top: 6, bottom: 10),
                color: isDark
                    ? const Color(0xFF450A0A).withValues(alpha: 0.65)
                    : const Color(0xFFFEF2F2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: Colors.red.withValues(alpha: isDark ? 0.5 : 0.35),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.bug_report_rounded,
                              size: 19,
                              color: isDark
                                  ? const Color(0xFFFCA5A5)
                                  : Colors.red.shade700),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Cảnh báo lỗi hệ thống 24h qua (${recentErrors.length})',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: isDark
                                    ? const Color(0xFFFECACA)
                                    : Colors.red.shade900,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (final err in recentErrors)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${err.title}${err.count > 1 ? ' (×${err.count})' : ''}${err.detail.isNotEmpty ? ': ${err.detail.split('\n').first}' : ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      Text(
                        'Mở Tiện ích → Nhật ký tự động → tab Báo lỗi để xem chi tiết hoặc sao chép gửi sửa lỗi.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Card(
            elevation: 0,
            color: isDark
                ? Colors.white.withValues(alpha: 0.04)
                : const Color(0xFFF8FAFC),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  const Icon(
                    Icons.balance_rounded,
                    size: 20,
                    color: Color(0xFF059669),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Chuẩn pháp lý: ${appliedLawConfig.quotaLaw} • ${appliedLawConfig.salaryDecree}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'ĐM: TH ${appliedLawConfig.quotaTh}t • THCS ${appliedLawConfig.quotaThcs}t • THPT ${appliedLawConfig.quotaThpt}t • ${appliedLawConfig.overtimeLaw} (tự kiểm tra mỗi 3 ngày)',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: isCheckingLaw ? null : onCheckLawNow,
                    child: isCheckingLaw
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Kiểm tra'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
