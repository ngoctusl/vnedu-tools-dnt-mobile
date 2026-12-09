import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/offline_cache_service.dart';

class StudentsSearchScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final Future<void> Function() onSyncStudents;

  const StudentsSearchScreen({
    super.key,
    required this.data,
    required this.onSyncStudents,
  });

  @override
  State<StudentsSearchScreen> createState() => _StudentsSearchScreenState();
}

class _StudentsSearchScreenState extends State<StudentsSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedClass = 'ALL';
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final classes = widget.data.students
        .map((s) => s.lop)
        .toSet()
        .toList()
      ..sort();

    final normQuery = OfflineCacheService.normalizeVn(_query);
    final results = widget.data.students.where((s) {
      if (_selectedClass != 'ALL' && s.lop != _selectedClass) return false;
      if (normQuery.isEmpty) return true;
      final normName = OfflineCacheService.normalizeVn(s.hoTen);
      final normClass = OfflineCacheService.normalizeVn(s.lop);
      return normName.contains(normQuery) || normClass.contains(normQuery);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Tìm tên học sinh hoặc lớp (hỗ trợ không dấu)...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Đồng bộ DS học sinh từ vnEdu',
                onPressed: widget.onSyncStudents,
                icon: const Icon(Icons.sync_rounded),
              ),
            ],
          ),
        ),

        // Class filter chips
        if (classes.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: _selectedClass == 'ALL',
                    label: Text('Tất cả (${widget.data.students.length})'),
                    onSelected: (_) => setState(() => _selectedClass = 'ALL'),
                  ),
                ),
                ...classes.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      selected: _selectedClass == c,
                      label: Text(c),
                      onSelected: (_) => setState(() => _selectedClass = c),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Results
        Expanded(
          child: widget.data.students.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.people_outline_rounded,
                            size: 48, color: Colors.grey.shade400),
                        const SizedBox(height: 10),
                        Text(
                          'Chưa có dữ liệu học sinh offline.\nĐăng nhập vnEdu rồi bấm nút Đồng bộ ở góc trên.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ),
                )
              : results.isEmpty
                  ? Center(
                      child: Text(
                        'Không tìm thấy học sinh phù hợp với "$_query".',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                      itemCount: results.length,
                      itemBuilder: (ctx, idx) {
                        final st = results[idx];
                        return Card(
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 6),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: Colors.grey.shade300),
                          ),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: cs.primaryContainer,
                              foregroundColor: cs.primary,
                              child: Text(
                                st.lop,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            title: Text(
                              st.hoTen,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              'Lớp ${st.lop} • Sĩ số: ${st.classTotal}'
                              '${st.classFemale > 0 ? " • Nữ: ${st.classFemale}" : ""}'
                              '${st.classBoarding > 0 ? " • Bán trú: ${st.classBoarding}" : ""}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: IconButton(
                              tooltip: 'Sao chép tên & lớp',
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: '${st.hoTen} (${st.lop})'),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        'Đã sao chép: ${st.hoTen} (${st.lop})'),
                                  ),
                                );
                              },
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
