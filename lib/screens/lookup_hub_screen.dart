import 'package:flutter/material.dart';
import '../services/offline_cache_service.dart';
import 'khdh_lbg_screen.dart';
import 'students_search_screen.dart';

class LookupHubScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final int initialSubTab; // 0: Học sinh, 1: KHDH/LBG
  final Future<void> Function(String uniqueKey, LocalLbgEdit edit)
      onSaveLocalEdit;
  final Future<void> Function() onSyncAll;
  final Future<Map<String, dynamic>> Function(String pattern)
      onSearchStudentOnline;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> rawItem)
      onGetStudentDetailOnline;

  const LookupHubScreen({
    super.key,
    required this.data,
    this.initialSubTab = 0,
    required this.onSaveLocalEdit,
    required this.onSyncAll,
    required this.onSearchStudentOnline,
    required this.onGetStudentDetailOnline,
  });

  @override
  State<LookupHubScreen> createState() => _LookupHubScreenState();
}

class _LookupHubScreenState extends State<LookupHubScreen> {
  late int _subTab;

  @override
  void initState() {
    super.initState();
    _subTab = widget.initialSubTab;
  }

  @override
  void didUpdateWidget(covariant LookupHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSubTab != oldWidget.initialSubTab) {
      _subTab = widget.initialSubTab;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: [
                const ButtonSegment<int>(
                  value: 0,
                  icon: Icon(Icons.person_search_rounded, size: 18),
                  label: Text('Học sinh'),
                ),
                ButtonSegment<int>(
                  value: 1,
                  icon: const Icon(Icons.edit_calendar_rounded, size: 18),
                  label: Text(
                    widget.data.ppctIssueCount > 0
                        ? 'KHDH / LBG (${widget.data.ppctIssueCount})'
                        : 'KHDH / LBG',
                  ),
                ),
              ],
              selected: {_subTab},
              onSelectionChanged: (sel) => setState(() => _subTab = sel.first),
            ),
          ),
        ),
        Expanded(
          child: _subTab == 0
              ? StudentsSearchScreen(
                  data: widget.data,
                  onSyncStudents: widget.onSyncAll,
                  onSearchOnline: widget.onSearchStudentOnline,
                  onGetDetailOnline: widget.onGetStudentDetailOnline,
                )
              : KhdhLbgScreen(
                  data: widget.data,
                  onSaveLocalEdit: widget.onSaveLocalEdit,
                  onSyncLbgFromWeb: widget.onSyncAll,
                ),
        ),
      ],
    );
  }
}
