import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/report_builder_models.dart';
import '../services/report_data_aggregator.dart';
import '../services/report_docx_export_service.dart';
import '../services/report_phrase_library.dart';

class ReportBuilderScreen extends StatefulWidget {
  final int openTrigger;

  const ReportBuilderScreen({super.key, this.openTrigger = 0});

  @override
  State<ReportBuilderScreen> createState() => _ReportBuilderScreenState();
}

class _ReportBuilderScreenState extends State<ReportBuilderScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = true;
  ReportAppSnapshot? _snap;
  ReportHeaderConfig _defaultHeader = ReportHeaderConfig();
  List<SavedReportDraft> _savedDrafts = [];
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 5, vsync: this);
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant ReportBuilderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        ReportDataAggregator.collectAppSnapshot(),
        ReportDataAggregator.loadDefaultHeader(),
        ReportDataAggregator.loadSavedDrafts(),
      ]);
      if (!mounted) return;
      setState(() {
        _snap = results[0] as ReportAppSnapshot;
        _defaultHeader = results[1] as ReportHeaderConfig;
        _savedDrafts = results[2] as List<SavedReportDraft>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _openTemplate(ReportTemplateInfo tpl) async {
    final snap = _snap ?? await ReportDataAggregator.collectAppSnapshot();
    final draft = ReportDataAggregator.generateDraft(
      template: tpl,
      snap: snap,
      baseHeader: _defaultHeader,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ReportEditorPage(
          draft: draft,
          onSaved: () => _loadAll(),
        ),
      ),
    );
    _loadAll();
  }

  Future<void> _openSavedDraft(SavedReportDraft draft) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ReportEditorPage(
          draft: draft,
          onSaved: () => _loadAll(),
        ),
      ),
    );
    _loadAll();
  }

  void _openPhraseLibrarySheet({
    String? initialCategoryKey,
    void Function(String text, bool replace)? onPick,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _PhraseLibrarySheet(
        initialCategoryKey: initialCategoryKey,
        onPick: onPick,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final badges = _snap?.availableSourceBadges ?? const [];

    return Column(
      children: [
        // Banner tổng quan dữ liệu tự động & Thư viện lời văn
        Container(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      cs.primary.withValues(alpha: 0.22),
                      cs.secondary.withValues(alpha: 0.12),
                    ]
                  : [
                      cs.primary.withValues(alpha: 0.12),
                      cs.secondary.withValues(alpha: 0.06),
                    ],
            ),
            border: Border.all(color: cs.primary.withValues(alpha: 0.30)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.description_rounded, color: cs.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tạo báo cáo chuẩn Nghị định 30/2020/NĐ-CP',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            color: cs.onSurface,
                          ),
                        ),
                        Text(
                          '${ReportDataAggregator.templates.length} mẫu BGH / Tổ CM / GVCN / GVBM • Tự điền số liệu & xuất Word A4',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Thư viện lời văn mẫu',
                    icon: const Icon(Icons.menu_book_rounded, size: 20),
                    onPressed: () => _openPhraseLibrarySheet(),
                  ),
                  IconButton(
                    tooltip: 'Làm mới dữ liệu từ app',
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    onPressed: _loadAll,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_loading)
                const LinearProgressIndicator(minHeight: 2)
              else if (badges.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final b in badges)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '✓ $b',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: cs.primary,
                          ),
                        ),
                      ),
                  ],
                )
              else
                Text(
                  'Chưa có dữ liệu đồng bộ: các mục số liệu sẽ tự để trống (......) để bạn điền hoặc xuất mẫu.',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ),

        // Ô tìm nhanh trong 36 mẫu báo cáo
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: TextField(
            onChanged: (v) => setState(() => _searchQuery = v),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              hintText: 'Tìm nhanh mẫu báo cáo (VD: bán trú, phổ cập, KTNB, họp PH...)',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => setState(() => _searchQuery = ''),
                    )
                  : null,
            ),
          ),
        ),

        // Tab vai trò
        TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelStyle:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          tabs: [
            Tab(
              text:
                  'BGH (${ReportDataAggregator.templates.where((t) => t.roleGroup == ReportRoleGroup.bgh).length})',
            ),
            Tab(
              text:
                  'Tổ CM (${ReportDataAggregator.templates.where((t) => t.roleGroup == ReportRoleGroup.tcm).length})',
            ),
            Tab(
              text:
                  'GVCN (${ReportDataAggregator.templates.where((t) => t.roleGroup == ReportRoleGroup.gvcn).length})',
            ),
            Tab(
              text:
                  'GVBM (${ReportDataAggregator.templates.where((t) => t.roleGroup == ReportRoleGroup.gvbm).length})',
            ),
            Tab(text: 'Đã lưu (${_savedDrafts.length})'),
          ],
        ),

        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildTemplateList(ReportRoleGroup.bgh),
              _buildTemplateList(ReportRoleGroup.tcm),
              _buildTemplateList(ReportRoleGroup.gvcn),
              _buildTemplateList(ReportRoleGroup.gvbm),
              _buildSavedList(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTemplateList(ReportRoleGroup group) {
    final q = _searchQuery.trim().toLowerCase();
    final list = ReportDataAggregator.templates.where((t) {
      if (q.isEmpty) return t.roleGroup == group;
      return t.name.toLowerCase().contains(q) ||
          t.subtitle.toLowerCase().contains(q) ||
          t.legalBasis.toLowerCase().contains(q);
    }).toList();
    final cs = Theme.of(context).colorScheme;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final tpl = list[idx];
        return Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openTemplate(tpl),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.article_rounded,
                          color: cs.primary,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tpl.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tpl.subtitle,
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          color: cs.onSurfaceVariant),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.gavel_rounded,
                          size: 13, color: cs.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          tpl.legalBasis,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (tpl.autoDataSources.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        for (final src in tpl.autoDataSources)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest
                                  .withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              src,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSavedList() {
    final cs = Theme.of(context).colorScheme;
    if (_savedDrafts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.folder_open_rounded,
                  size: 44, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
              const SizedBox(height: 8),
              const Text(
                'Chưa có báo cáo nào được lưu',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Chọn một mẫu báo cáo ở các tab BGH / Tổ CM / GVCN / GVBM để tạo và lưu lại.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: _savedDrafts.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final d = _savedDrafts[idx];
        final dt = DateTime.fromMillisecondsSinceEpoch(d.updatedAtMs);
        final timeStr =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            onTap: () => _openSavedDraft(d),
            leading: CircleAvatar(
              backgroundColor: cs.primary.withValues(alpha: 0.14),
              child: Text(
                d.roleGroup.shortLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: cs.primary,
                ),
              ),
            ),
            title: Text(
              d.header.extractTitle.isNotEmpty ? d.header.extractTitle : d.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            ),
            subtitle: Text(
              '${d.header.issuingOrg} • Cập nhật $timeStr',
              style: const TextStyle(fontSize: 11.5),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              onPressed: () async {
                await ReportDataAggregator.deleteDraft(d.id);
                _loadAll();
              },
            ),
          ),
        );
      },
    );
  }
}

/// Màn hình soạn thảo chi tiết, chèn lời văn mẫu, xem trước A4 và xuất Word (.docx)
class _ReportEditorPage extends StatefulWidget {
  final SavedReportDraft draft;
  final VoidCallback onSaved;

  const _ReportEditorPage({required this.draft, required this.onSaved});

  @override
  State<_ReportEditorPage> createState() => _ReportEditorPageState();
}

class _ReportEditorPageState extends State<_ReportEditorPage> {
  late SavedReportDraft _draft;
  late TextEditingController _govCtrl;
  late TextEditingController _issuingCtrl;
  late TextEditingController _abbrCtrl;
  late TextEditingController _numCtrl;
  late TextEditingController _placeCtrl;
  late TextEditingController _extractCtrl;
  late TextEditingController _kinhGuiCtrl;
  late TextEditingController _authCtrl;
  late TextEditingController _signerCtrl;
  late TextEditingController _noiNhanCtrl;
  late TextEditingController _openingCtrl;
  late TextEditingController _closingCtrl;
  final List<TextEditingController> _secHeadingCtrls = [];
  final List<TextEditingController> _secBodyCtrls = [];
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
    final h = _draft.header;
    _govCtrl = TextEditingController(text: h.governingOrg);
    _issuingCtrl = TextEditingController(text: h.issuingOrg);
    _abbrCtrl = TextEditingController(text: h.orgAbbr);
    _numCtrl = TextEditingController(text: h.reportNumber);
    _placeCtrl = TextEditingController(text: h.placeName);
    _extractCtrl = TextEditingController(text: h.extractTitle);
    _kinhGuiCtrl = TextEditingController(text: h.kinhGui.join('\n'));
    _authCtrl = TextEditingController(text: h.signerAuthority);
    _signerCtrl = TextEditingController(text: h.signerName);
    _noiNhanCtrl = TextEditingController(text: h.noiNhan.join('\n'));
    _openingCtrl = TextEditingController(text: _draft.openingParagraph);
    _closingCtrl = TextEditingController(text: _draft.closingParagraph);
    for (final s in _draft.sections) {
      _secHeadingCtrls.add(TextEditingController(text: s.heading));
      _secBodyCtrls.add(TextEditingController(text: s.body));
    }
  }

  @override
  void dispose() {
    _govCtrl.dispose();
    _issuingCtrl.dispose();
    _abbrCtrl.dispose();
    _numCtrl.dispose();
    _placeCtrl.dispose();
    _extractCtrl.dispose();
    _kinhGuiCtrl.dispose();
    _authCtrl.dispose();
    _signerCtrl.dispose();
    _noiNhanCtrl.dispose();
    _openingCtrl.dispose();
    _closingCtrl.dispose();
    for (final c in _secHeadingCtrls) {
      c.dispose();
    }
    for (final c in _secBodyCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  SavedReportDraft _syncDraftFromControllers() {
    _draft.header = _draft.header.copyWith(
      governingOrg: _govCtrl.text.trim(),
      issuingOrg: _issuingCtrl.text.trim(),
      orgAbbr: _abbrCtrl.text.trim(),
      reportNumber: _numCtrl.text.trim(),
      placeName: _placeCtrl.text.trim(),
      extractTitle: _extractCtrl.text.trim(),
      kinhGui: _kinhGuiCtrl.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      signerAuthority: _authCtrl.text.trim(),
      signerName: _signerCtrl.text.trim(),
      noiNhan: _noiNhanCtrl.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
    );
    _draft.openingParagraph = _openingCtrl.text.trim();
    _draft.closingParagraph = _closingCtrl.text.trim();
    for (int i = 0; i < _draft.sections.length; i++) {
      _draft.sections[i].heading = _secHeadingCtrls[i].text.trim();
      _draft.sections[i].body = _secBodyCtrls[i].text.trim();
    }
    return _draft;
  }

  Future<void> _saveDraft({bool showSnack = true}) async {
    final d = _syncDraftFromControllers();
    await ReportDataAggregator.saveDraft(d);
    widget.onSaved();
    if (showSnack && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã lưu bản nháp báo cáo.')),
      );
    }
  }

  Future<void> _saveDefaultSchoolHeader() async {
    final d = _syncDraftFromControllers();
    await ReportDataAggregator.saveDefaultHeader(d.header);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã lưu thông tin cơ quan làm mặc định cho các báo cáo sau.'),
      ),
    );
  }

  Future<void> _exportWord() async {
    setState(() => _exporting = true);
    try {
      final d = _syncDraftFromControllers();
      await ReportDataAggregator.saveDraft(d);
      await ReportDocxExportService.exportReportDocx(d);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi xuất Word: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _copyPlainText() async {
    final d = _syncDraftFromControllers();
    final txt = ReportDocxExportService.formatPlainText(d);
    await Clipboard.setData(ClipboardData(text: txt));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép toàn bộ nội dung báo cáo.')),
    );
  }

  void _openPreviewA4() {
    final d = _syncDraftFromControllers();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ReportA4PreviewPage(
          draft: d,
          onExportWord: _exportWord,
        ),
      ),
    );
  }

  void _pickPhraseFor(TextEditingController ctrl, String categoryKey) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PhraseLibrarySheet(
        initialCategoryKey: categoryKey,
        onPick: (text, replace) {
          setState(() {
            if (replace || ctrl.text.trim().isEmpty) {
              ctrl.text = text;
            } else {
              ctrl.text = '${ctrl.text.trim()}\n$text';
            }
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _draft.name,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Xem trước chuẩn A4',
            icon: const Icon(Icons.preview_rounded),
            onPressed: _openPreviewA4,
          ),
          IconButton(
            tooltip: 'Sao chép văn bản',
            icon: const Icon(Icons.copy_rounded),
            onPressed: _copyPlainText,
          ),
          IconButton(
            tooltip: 'Lưu nháp',
            icon: const Icon(Icons.save_rounded),
            onPressed: () => _saveDraft(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 96),
        children: [
          // 1. Thể thức hành chính
          Card(
            child: ExpansionTile(
              initiallyExpanded: false,
              leading: Icon(Icons.account_balance_rounded, color: cs.primary),
              title: const Text(
                '1. Thể thức hành chính (NĐ 30/2020/NĐ-CP)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: Text(
                '${_issuingCtrl.text} • ${_draft.header.formattedNumberLine}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                _field(_govCtrl, 'Cơ quan chủ quản trực tiếp (in hoa)'),
                const SizedBox(height: 8),
                _field(_issuingCtrl, 'Cơ quan / Tổ chức ban hành (in hoa đậm)'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _field(_numCtrl, 'Số văn bản (trống = ......)')),
                    const SizedBox(width: 8),
                    Expanded(child: _field(_abbrCtrl, 'Ký hiệu đơn vị (VD: THCS)')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _field(_placeCtrl, 'Địa danh (VD: Mường Bám)')),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today_rounded, size: 16),
                        label: Text(
                          '${_draft.header.reportDate.day.toString().padLeft(2, '0')}/${_draft.header.reportDate.month.toString().padLeft(2, '0')}/${_draft.header.reportDate.year}',
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _draft.header.reportDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (picked != null) {
                            setState(() {
                              _draft.header =
                                  _draft.header.copyWith(reportDate: picked);
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _field(_extractCtrl, 'Trích yếu nội dung báo cáo', maxLines: 2),
                const SizedBox(height: 8),
                _field(_kinhGuiCtrl, 'Kính gửi (mỗi nơi 1 dòng)', maxLines: 2),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _field(_authCtrl, 'Chức vụ / Quyền hạn ký')),
                    const SizedBox(width: 8),
                    Expanded(child: _field(_signerCtrl, 'Họ và tên người ký')),
                  ],
                ),
                const SizedBox(height: 8),
                _field(_noiNhanCtrl, 'Nơi nhận (mỗi nơi 1 dòng)', maxLines: 2),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.bookmark_added_rounded, size: 18),
                    label: const Text('Lưu làm mặc định cho trường'),
                    onPressed: _saveDefaultSchoolHeader,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // 2. Đoạn mở đầu
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Mở đầu & Căn cứ pháp lý',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.auto_stories_rounded, size: 16),
                        label: const Text('Lời văn mẫu'),
                        onPressed: () =>
                            _pickPhraseFor(_openingCtrl, 'mo_dau_can_cu'),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _openingCtrl,
                    maxLines: 4,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // 3. Các mục nội dung
          for (int i = 0; i < _draft.sections.length; i++) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Switch(
                          value: _draft.sections[i].included,
                          onChanged: (v) => setState(
                              () => _draft.sections[i].included = v),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _secHeadingCtrls[i],
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.auto_stories_rounded, size: 16),
                          label: const Text('Mẫu'),
                          onPressed: () => _pickPhraseFor(
                            _secBodyCtrls[i],
                            _draft.sections[i].phraseCategoryKey,
                          ),
                        ),
                      ],
                    ),
                    if (_draft.sections[i].included) ...[
                      TextField(
                        controller: _secBodyCtrls[i],
                        maxLines: null,
                        minLines: 4,
                        style: const TextStyle(fontSize: 13, height: 1.4),
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      for (final tbl in _draft.sections[i].tables) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: cs.primary.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: cs.primary.withValues(alpha: 0.2)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Bảng số liệu tự động: ${tbl.title} (${tbl.rows.length} dòng)',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: cs.primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  headingRowHeight: 30,
                                  dataRowMinHeight: 26,
                                  dataRowMaxHeight: 32,
                                  columnSpacing: 12,
                                  columns: [
                                    for (final h in tbl.headers)
                                      DataColumn(
                                        label: Text(
                                          h,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                  rows: [
                                    for (final row in tbl.rows.take(8))
                                      DataRow(
                                        cells: [
                                          for (final cell in row)
                                            DataCell(
                                              Text(
                                                cell,
                                                style: const TextStyle(
                                                    fontSize: 11),
                                              ),
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                              if (tbl.rows.length > 8)
                                Text(
                                  '... và ${tbl.rows.length - 8} dòng khác (đầy đủ khi xem A4 & xuất Word)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],

          // 4. Đoạn kết
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Lời kết báo cáo',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13.5),
                        ),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.auto_stories_rounded, size: 16),
                        label: const Text('Lời văn mẫu'),
                        onPressed: () =>
                            _pickPhraseFor(_closingCtrl, 'ket_thuc_cam_ket'),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _closingCtrl,
                    maxLines: 3,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(
              top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.4)),
            ),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.preview_rounded, size: 18),
                label: const Text('Xem A4'),
                onPressed: _openPreviewA4,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  icon: _exporting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: cs.onPrimary),
                        )
                      : const Icon(Icons.description_rounded, size: 18),
                  label: Text(
                    _exporting
                        ? 'Đang tạo Word...'
                        : 'Xuất Word (.docx chuẩn NĐ 30)',
                  ),
                  onPressed: _exporting ? null : _exportWord,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label, {int maxLines = 1}) {
    return TextField(
      controller: c,
      maxLines: maxLines,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }
}

/// Xem trước tờ giấy A4 trắng theo đúng bố cục Nghị định 30/2020/NĐ-CP
class _ReportA4PreviewPage extends StatelessWidget {
  final SavedReportDraft draft;
  final VoidCallback onExportWord;

  const _ReportA4PreviewPage({
    required this.draft,
    required this.onExportWord,
  });

  @override
  Widget build(BuildContext context) {
    final h = draft.header;
    const serif = TextStyle(
      fontFamily: 'serif',
      color: Colors.black,
      fontSize: 12.5,
      height: 1.38,
    );
    return Scaffold(
      backgroundColor: const Color(0xFF334155),
      appBar: AppBar(
        title: const Text('Xem trước chuẩn A4 (NĐ 30/2020)'),
        actions: [
          FilledButton.icon(
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Xuất Word'),
            onPressed: onExportWord,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 20, 16, 26),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
            boxShadow: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 14,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Bảng tiêu đề 2 cột
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 42,
                    child: Column(
                      children: [
                        if (h.governingOrg.trim().isNotEmpty)
                          Text(
                            h.governingOrg.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: serif.copyWith(fontSize: 10.5),
                          ),
                        Text(
                          h.issuingOrg.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: serif.copyWith(
                              fontSize: 10.5, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Container(width: 56, height: 1, color: Colors.black),
                        const SizedBox(height: 4),
                        Text(
                          h.formattedNumberLine,
                          textAlign: TextAlign.center,
                          style: serif.copyWith(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 58,
                    child: Column(
                      children: [
                        Text(
                          'CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM',
                          textAlign: TextAlign.center,
                          style: serif.copyWith(
                              fontSize: 10.5, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Độc lập - Tự do - Hạnh phúc',
                          textAlign: TextAlign.center,
                          style: serif.copyWith(
                              fontSize: 11.5, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Container(width: 115, height: 1, color: Colors.black),
                        const SizedBox(height: 4),
                        Text(
                          h.formattedDateLine,
                          textAlign: TextAlign.center,
                          style: serif.copyWith(
                              fontSize: 11, fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                h.titleType.toUpperCase(),
                textAlign: TextAlign.center,
                style:
                    serif.copyWith(fontSize: 13.5, fontWeight: FontWeight.bold),
              ),
              if (h.extractTitle.trim().isNotEmpty)
                Text(
                  h.extractTitle,
                  textAlign: TextAlign.center,
                  style:
                      serif.copyWith(fontSize: 13, fontWeight: FontWeight.bold),
                ),
              const SizedBox(height: 4),
              Center(
                child: Container(width: 84, height: 1, color: Colors.black),
              ),
              const SizedBox(height: 10),
              if (h.kinhGui.length == 1)
                Text(
                  'Kính gửi: ${h.kinhGui.first}.',
                  textAlign: TextAlign.center,
                  style: serif,
                )
              else if (h.kinhGui.length > 1) ...[
                Text('Kính gửi:', style: serif),
                for (int i = 0; i < h.kinhGui.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(left: 18),
                    child: Text(
                      '- ${h.kinhGui[i]}${i == h.kinhGui.length - 1 ? '.' : ';'}',
                      style: serif,
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              if (draft.openingParagraph.trim().isNotEmpty)
                Text(
                  '    ${draft.openingParagraph.trim()}',
                  textAlign: TextAlign.justify,
                  style: serif,
                ),
              for (final sec in draft.sections)
                if (sec.included) ...[
                  const SizedBox(height: 10),
                  Text(
                    '    ${sec.heading}',
                    style: serif.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sec.body,
                    textAlign: TextAlign.justify,
                    style: serif,
                  ),
                  for (final tbl in sec.tables) ...[
                    const SizedBox(height: 8),
                    if (tbl.title.isNotEmpty)
                      Text(
                        tbl.title,
                        textAlign: TextAlign.center,
                        style: serif.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Table(
                      border: TableBorder.all(color: Colors.black, width: 0.6),
                      children: [
                        TableRow(
                          decoration:
                              const BoxDecoration(color: Color(0xFFEFEFEF)),
                          children: [
                            for (final hd in tbl.headers)
                              Padding(
                                padding: const EdgeInsets.all(4),
                                child: Text(
                                  hd,
                                  textAlign: TextAlign.center,
                                  style: serif.copyWith(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        for (final r in tbl.rows)
                          TableRow(
                            children: [
                              for (int c = 0; c < tbl.headers.length; c++)
                                Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Text(
                                    c < r.length ? r[c] : '',
                                    textAlign: tbl.numericCols.contains(c)
                                        ? TextAlign.center
                                        : TextAlign.left,
                                    style: serif.copyWith(fontSize: 10.5),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ],
              const SizedBox(height: 10),
              if (draft.closingParagraph.trim().isNotEmpty)
                Text(
                  '    ${draft.closingParagraph.trim()}',
                  textAlign: TextAlign.justify,
                  style: serif,
                ),
              const SizedBox(height: 18),
              // Nơi nhận & Chữ ký
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nơi nhận:',
                          style: serif.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        for (int i = 0; i < h.noiNhan.length; i++)
                          Text(
                            '- ${h.noiNhan[i]}${i == h.noiNhan.length - 1 ? '.' : ';'}',
                            style: serif.copyWith(fontSize: 10),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          h.signerAuthority.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: serif.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 46),
                        Text(
                          h.signerName.trim().isEmpty
                              ? '..........................'
                              : h.signerName.trim(),
                          textAlign: TextAlign.center,
                          style: serif.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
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

/// Bottom sheet tra cứu & chèn lời văn từ Thư viện 14 nhóm
class _PhraseLibrarySheet extends StatefulWidget {
  final String? initialCategoryKey;
  final void Function(String text, bool replace)? onPick;

  const _PhraseLibrarySheet({this.initialCategoryKey, this.onPick});

  @override
  State<_PhraseLibrarySheet> createState() => _PhraseLibrarySheetState();
}

class _PhraseLibrarySheetState extends State<_PhraseLibrarySheet> {
  late String _selectedKey;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selectedKey = widget.initialCategoryKey ??
        ReportPhraseLibrary.categories.first.key;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cats = ReportPhraseLibrary.categories;
    final activeCat =
        ReportPhraseLibrary.byKey(_selectedKey) ?? cats.first;
    final items = _query.trim().isEmpty
        ? activeCat.items
        : [
            for (final c in cats)
              for (final it in c.items)
                if (it.title.toLowerCase().contains(_query.toLowerCase()) ||
                    it.text.toLowerCase().contains(_query.toLowerCase()))
                  it,
          ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, scrollCtrl) => Column(
        children: [
          const SizedBox(height: 8),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: cs.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Icon(Icons.auto_stories_rounded, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Thư viện lời văn báo cáo (${ReportPhraseLibrary.totalPhraseCount} mẫu)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded, size: 19),
                hintText: 'Tìm nhanh lời văn (VD: bán trú, STEM, TT 99/2026...)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_query.trim().isEmpty)
            SizedBox(
              height: 38,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                scrollDirection: Axis.horizontal,
                itemCount: cats.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final c = cats[idx];
                  final sel = c.key == _selectedKey;
                  return ChoiceChip(
                    label: Text(c.name, style: const TextStyle(fontSize: 11.5)),
                    selected: sel,
                    onSelected: (_) => setState(() => _selectedKey = c.key),
                  );
                },
              ),
            ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView.separated(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final it = items[idx];
                return Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                it.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: cs.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                it.tag,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: cs.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          it.text,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: cs.onSurface.withValues(alpha: 0.88),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              icon: const Icon(Icons.copy_rounded, size: 15),
                              label: const Text('Sao chép'),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: it.text));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('Đã sao chép đoạn văn.')),
                                );
                              },
                            ),
                            if (widget.onPick != null) ...[
                              TextButton(
                                onPressed: () {
                                  widget.onPick!(it.text, false);
                                  Navigator.of(context).pop();
                                },
                                child: const Text('Chèn thêm'),
                              ),
                              FilledButton.tonal(
                                onPressed: () {
                                  widget.onPick!(it.text, true);
                                  Navigator.of(context).pop();
                                },
                                child: const Text('Thay thế'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
