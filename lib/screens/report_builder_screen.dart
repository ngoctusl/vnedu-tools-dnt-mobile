import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../models/report_builder_models.dart';
import '../services/app_shared_data_store.dart';
import '../services/report_data_aggregator.dart';
import '../services/report_docx_export_service.dart';
import '../services/report_phrase_library.dart';
import '../services/report_quick_dispatch_service.dart';
import '../services/legal_standards_service.dart';
import '../services/vnedu_v2_api_service.dart';

class ReportBuilderScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function()? getWebController;

  const ReportBuilderScreen({
    super.key,
    this.openTrigger = 0,
    this.getWebController,
  });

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
  bool _syncingLaws = false;
  bool _syncingVnEdu = false;
  final Set<String> _selectedBlockIds = <String>{};
  ReportRoleGroup? _dispatchRoleFilter; // null = theo đúng thẩm quyền vai trò của tôi

  static const int _kTabIndex = 20;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  int _lastStoreHocKy = AppSharedDataStore.instance.hocKy;
  bool _needsReload = false;

  void _resetScrollToTop() {
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      _loadAll();
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    if (_lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _lastStoreHocKy != st.hocKy) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _lastStoreHocKy = st.hocKy;
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      _loadAll();
    }
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 6, vsync: this);
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant ReportBuilderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger) {
      if (_needsReload) {
        _needsReload = false;
        _resetScrollToTop();
      }
      _loadAll();
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        ReportDataAggregator.collectAppSnapshot(),
        ReportDataAggregator.loadDefaultHeader(),
        ReportDataAggregator.loadSavedDrafts(),
        LegalStandardsService.instance.ensureLoaded(),
      ]);
      if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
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

  Future<void> _syncLatestLaws({bool openSheetAfter = false}) async {
    if (_syncingLaws) return;
    setState(() => _syncingLaws = true);
    try {
      final res = await LegalStandardsService.instance.checkAndSyncLatestLaws();
      if (!mounted) return;
      setState(() => _syncingLaws = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          duration: const Duration(seconds: 4),
        ),
      );
      if (openSheetAfter || res.freshOnlineNotices.isNotEmpty || res.updatedFromRemote > 0) {
        _openLegalStandardsSheet();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncingLaws = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi cập nhật luật: $e')),
      );
    }
  }

  void _openLegalStandardsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _LegalStandardsSheet(
        onUpdated: () {
          if (mounted) setState(() {});
        },
      ),
    );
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
                          'Gửi nhanh số liệu theo vai trò • ${ReportDataAggregator.templates.length} mẫu NĐ 30 (Word/Excel/Zalo)',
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
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.65),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.gavel_rounded, size: 16, color: cs.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: InkWell(
                        onTap: _openLegalStandardsSheet,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Chuẩn luật hiện hành (${LegalStandardsService.instance.documents.length} văn bản)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface,
                              ),
                            ),
                            Text(
                              LegalStandardsService.instance.lastSyncLabel,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: cs.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _openLegalStandardsSheet,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Tra cứu', style: TextStyle(fontSize: 11.5)),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.tonalIcon(
                      onPressed: _syncingLaws ? null : () => _syncLatestLaws(openSheetAfter: true),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: _syncingLaws
                          ? SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: cs.primary,
                              ),
                            )
                          : const Icon(Icons.sync_rounded, size: 15),
                      label: const Text(
                        'Cập nhật luật mới',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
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
              hintText: 'Tìm nhanh trong ${ReportDataAggregator.templates.length} mẫu (báo cáo, kế hoạch, biên bản, đơn, tờ trình...)',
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
            const Tab(text: '⚡ Gửi số liệu'),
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
              _buildQuickDispatchTab(),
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

  Future<void> _syncFreshVnEduForReport() async {
    if (_syncingVnEdu) return;
    setState(() => _syncingVnEdu = true);
    try {
      final ctrl = widget.getWebController?.call();
      final msg = await ReportQuickDispatchService.syncFreshRoleData(ctrl);
      await _loadAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi cập nhật dữ liệu vnEdu: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _syncingVnEdu = false);
    }
  }

  Widget _buildQuickDispatchTab() {
    final cs = Theme.of(context).colorScheme;
    final store = AppSharedDataStore.instance;
    final snap = _snap;
    if (snap == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final authRoles = ReportQuickDispatchService.detectAuthorizedRoles(store);
    final allBlocks = ReportQuickDispatchService.buildAllBlocks(snap, store);
    final q = _searchQuery.trim().toLowerCase();

    final visibleBlocks = allBlocks.where((b) {
      final roleOk = _dispatchRoleFilter == null
          ? b.allowedRoles.any(authRoles.contains)
          : b.allowedRoles.contains(_dispatchRoleFilter);
      if (!roleOk) return false;
      if (q.isEmpty) return true;
      return b.title.toLowerCase().contains(q) ||
          b.subtitle.toLowerCase().contains(q) ||
          b.category.toLowerCase().contains(q);
    }).toList();

    final visiblePresets = ReportQuickDispatchService.presets
        .where((p) => authRoles.contains(p.primaryRole))
        .toList();

    final selectedBlocks = allBlocks
        .where((b) => _selectedBlockIds.contains(b.id))
        .toList();

    final activeRole = _dispatchRoleFilter ??
        (authRoles.contains(ReportRoleGroup.bgh)
            ? ReportRoleGroup.bgh
            : (authRoles.contains(ReportRoleGroup.tcm)
                ? ReportRoleGroup.tcm
                : (authRoles.contains(ReportRoleGroup.gvcn)
                    ? ReportRoleGroup.gvcn
                    : ReportRoleGroup.gvbm)));

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
            children: [
              // Thanh thẩm quyền vai trò + Đồng bộ vnEdu 1 chạm
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.verified_user_rounded,
                            size: 16, color: cs.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Thẩm quyền: ${store.shortRoles.isNotEmpty ? store.shortRoles.join(' • ') : authRoles.map((r) => r.shortLabel).join(' • ')}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _syncingVnEdu
                              ? null
                              : _syncFreshVnEduForReport,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: _syncingVnEdu
                              ? SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: cs.primary,
                                  ),
                                )
                              : const Icon(Icons.cloud_sync_rounded, size: 15),
                          label: const Text(
                            'Cập nhật vnEdu',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('Quyền của tôi',
                                style: TextStyle(fontSize: 11.5)),
                            selected: _dispatchRoleFilter == null,
                            onSelected: (_) =>
                                setState(() => _dispatchRoleFilter = null),
                            visualDensity: VisualDensity.compact,
                          ),
                          for (final r in ReportRoleGroup.values) ...[
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: Text(r.shortLabel,
                                  style: const TextStyle(fontSize: 11.5)),
                              selected: _dispatchRoleFilter == r,
                              onSelected: (_) =>
                                  setState(() => _dispatchRoleFilter = r),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Gói tổng hợp nhanh 1 chạm theo vai trò
              if (visiblePresets.isNotEmpty) ...[
                Text(
                  'Gói tổng hợp nhanh 1 chạm',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 84,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: visiblePresets.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final p = visiblePresets[idx];
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          final picked = allBlocks
                              .where((b) => p.blockIds.contains(b.id))
                              .toList();
                          if (picked.isEmpty) return;
                          setState(() {
                            _selectedBlockIds
                              ..clear()
                              ..addAll(picked.map((e) => e.id));
                          });
                          _openDispatchSheet(
                            picked,
                            activeRole: p.primaryRole,
                            presetTitle: p.title,
                          );
                        },
                        child: Container(
                          width: 220,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: cs.primary.withValues(alpha: 0.09),
                            border: Border.all(
                              color: cs.primary.withValues(alpha: 0.30),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.bolt_rounded,
                                      size: 16, color: cs.primary),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      p.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                        color: cs.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                p.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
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
              ],

              // Danh sách mảng số liệu thực tế để chọn gửi lẻ hoặc gộp nhiều mảng
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chọn 1 hoặc nhiều mảng số liệu để gộp gửi (${visibleBlocks.length})',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (_selectedBlockIds.length >= visibleBlocks.length &&
                            visibleBlocks.isNotEmpty) {
                          _selectedBlockIds.clear();
                        } else {
                          _selectedBlockIds
                              .addAll(visibleBlocks.map((e) => e.id));
                        }
                      });
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _selectedBlockIds.length >= visibleBlocks.length &&
                              visibleBlocks.isNotEmpty
                          ? 'Bỏ chọn hết'
                          : 'Chọn tất cả',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final b in visibleBlocks)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        if (_selectedBlockIds.contains(b.id)) {
                          _selectedBlockIds.remove(b.id);
                        } else {
                          _selectedBlockIds.add(b.id);
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 8, 8),
                      child: Row(
                        children: [
                          Checkbox(
                            value: _selectedBlockIds.contains(b.id),
                            onChanged: (v) {
                              setState(() {
                                if (v == true) {
                                  _selectedBlockIds.add(b.id);
                                } else {
                                  _selectedBlockIds.remove(b.id);
                                }
                              });
                            },
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  b.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  b.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: b.hasData
                                            ? const Color(0xFF059669)
                                                .withValues(alpha: 0.14)
                                            : cs.surfaceContainerHighest,
                                        borderRadius:
                                            BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        b.hasData
                                            ? '✓ ${b.kpiBadge}'
                                            : b.kpiBadge,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: b.hasData
                                              ? const Color(0xFF059669)
                                              : cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color:
                                            cs.primary.withValues(alpha: 0.10),
                                        borderRadius:
                                            BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        b.allowedRoles
                                            .map((r) => r.shortLabel)
                                            .join('/'),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: cs.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Xem & gửi nhanh mục này',
                            icon: Icon(Icons.send_rounded,
                                size: 20, color: cs.primary),
                            onPressed: () => _openDispatchSheet(
                              [b],
                              activeRole: activeRole,
                              presetTitle: b.title,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Thanh hành động nổi khi đã chọn >= 1 mảng số liệu
        if (selectedBlocks.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(
                top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Đã chọn ${selectedBlocks.length} mảng số liệu',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        'Gộp thành 1 báo cáo: Zalo • Word NĐ 30 • Excel',
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () => _openDispatchSheet(
                    selectedBlocks,
                    activeRole: activeRole,
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                  label: const Text(
                    'Tổng hợp & Gửi',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _openDispatchSheet(
    List<ReportDispatchBlock> selected, {
    required ReportRoleGroup activeRole,
    String presetTitle = '',
  }) async {
    final store = AppSharedDataStore.instance;
    final selectedIds = selected.map((e) => e.id).toSet();
    var currentBlocks = List<ReportDispatchBlock>.from(selected);
    final titleCtrl = TextEditingController(
      text: presetTitle.isNotEmpty
          ? presetTitle
          : (currentBlocks.length == 1
              ? currentBlocks.first.title
              : 'Báo cáo tổng hợp số liệu (${currentBlocks.length} nội dung)'),
    );
    bool busy = false;
    bool syncingMissing = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final missingBlocks =
                currentBlocks.where((b) => !b.hasData).toList();
            final hasWebCtrl = widget.getWebController?.call() != null;
            final previewText = ReportQuickDispatchService.buildZaloSummaryText(
              currentBlocks,
              store: store,
              customTitle: titleCtrl.text,
              fallbackSchoolName: (_snap?.schoolName.isNotEmpty == true)
                  ? _snap!.schoolName
                  : _defaultHeader.issuingOrg,
            );
            final canSendSll = (store.isGvcn || store.isGvbm) &&
                store.activeHomeroomLopId.isNotEmpty &&
                hasWebCtrl;

            return DraggableScrollableSheet(
              initialChildSize: 0.85,
              minChildSize: 0.55,
              maxChildSize: 0.95,
              expand: false,
              builder: (_, scrollCtrl) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: cs.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(Icons.send_and_archive_rounded,
                            color: cs.primary, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tổng hợp & Gửi báo cáo (${currentBlocks.length} mảng)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: titleCtrl,
                      onChanged: (_) => setModalState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Tiêu đề báo cáo / bản tin gửi',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (missingBlocks.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.50),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded,
                                size: 17, color: Colors.amber),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Còn ${missingBlocks.length}/${currentBlocks.length} mảng chưa có số liệu từ vnEdu.',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (hasWebCtrl)
                              FilledButton.tonalIcon(
                                onPressed: (busy || syncingMissing)
                                    ? null
                                    : () async {
                                        setModalState(
                                            () => syncingMissing = true);
                                        try {
                                          await ReportQuickDispatchService
                                              .syncFreshRoleData(
                                            widget.getWebController?.call(),
                                          );
                                          final freshSnap =
                                              await ReportDataAggregator
                                                  .collectAppSnapshot();
                                          if (mounted) {
                                            setState(() => _snap = freshSnap);
                                          }
                                          final rebuilt =
                                              ReportQuickDispatchService
                                                  .buildAllBlocks(
                                            freshSnap,
                                            store,
                                          )
                                                  .where((b) =>
                                                      selectedIds.contains(b.id))
                                                  .toList();
                                          if (ctx.mounted &&
                                              rebuilt.isNotEmpty) {
                                            setModalState(() {
                                              currentBlocks = rebuilt;
                                            });
                                          }
                                        } finally {
                                          if (ctx.mounted) {
                                            setModalState(
                                                () => syncingMissing = false);
                                          }
                                        }
                                      },
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: syncingMissing
                                    ? const SizedBox(
                                        width: 13,
                                        height: 13,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.cloud_sync_rounded,
                                        size: 14),
                                label: const Text(
                                  'Tải ngay',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.6),
                          ),
                        ),
                        child: SingleChildScrollView(
                          controller: scrollCtrl,
                          child: SelectableText(
                            previewText,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (busy) const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: busy
                              ? null
                              : () async {
                                  await ReportQuickDispatchService
                                      .shareZaloSummary(
                                    previewText,
                                    subject: titleCtrl.text.trim(),
                                  );
                                },
                          icon: const Icon(Icons.share_rounded, size: 17),
                          label: const Text('Gửi Zalo / Chia sẻ'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: busy
                              ? null
                              : () async {
                                  setModalState(() => busy = true);
                                  try {
                                    await ReportQuickDispatchService
                                        .exportBlocksDocx(
                                      currentBlocks,
                                      baseHeader: _defaultHeader,
                                      store: store,
                                      activeRole: activeRole,
                                      customTitle: titleCtrl.text.trim(),
                                    );
                                  } finally {
                                    if (ctx.mounted) {
                                      setModalState(() => busy = false);
                                    }
                                  }
                                },
                          icon: const Icon(Icons.description_rounded, size: 17),
                          label: const Text('Xuất Word NĐ 30'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: busy
                              ? null
                              : () async {
                                  setModalState(() => busy = true);
                                  try {
                                    await ReportQuickDispatchService
                                        .exportBlocksCsv(
                                      currentBlocks,
                                      store: store,
                                      customTitle: titleCtrl.text.trim(),
                                    );
                                  } finally {
                                    if (ctx.mounted) {
                                      setModalState(() => busy = false);
                                    }
                                  }
                                },
                          icon: const Icon(Icons.table_chart_rounded, size: 17),
                          label: const Text('Xuất Excel (.csv)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () async {
                                  await Clipboard.setData(
                                      ClipboardData(text: previewText));
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                            'Đã sao chép bản tin báo cáo vào bộ nhớ tạm!'),
                                      ),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          label: const Text('Sao chép'),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () async {
                                  final draft = ReportQuickDispatchService
                                      .buildCombinedDecree30Draft(
                                    currentBlocks,
                                    baseHeader: _defaultHeader,
                                    store: store,
                                    activeRole: activeRole,
                                    customTitle: titleCtrl.text.trim(),
                                  );
                                  Navigator.pop(ctx);
                                  await _openSavedDraft(draft);
                                },
                          icon: const Icon(Icons.edit_document, size: 17),
                          label: const Text('Soạn thảo NĐ 30'),
                        ),
                        if (canSendSll)
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    setModalState(() => busy = true);
                                    try {
                                      final res = await VnEduV2ApiService
                                          .sendQuickSll(
                                        widget.getWebController!.call(),
                                        mode: store.isGvcn ? 'gvcn' : 'gvbm',
                                        lopId: store.activeHomeroomLopId,
                                        content: previewText.length > 480
                                            ? '${previewText.substring(0, 477)}...'
                                            : previewText,
                                      );
                                      if (mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              res['ok'] == true
                                                  ? 'Đã gửi bản tin lên SLL vnEdu lớp ${store.activeHomeroomLopName}!'
                                                  : 'Gửi SLL chưa thành công: ${res['error'] ?? res['status']}',
                                            ),
                                          ),
                                        );
                                      }
                                    } finally {
                                      if (ctx.mounted) {
                                        setModalState(() => busy = false);
                                      }
                                    }
                                  },
                            icon: const Icon(Icons.sms_rounded, size: 17),
                            label: Text('Gửi SLL ${store.activeHomeroomLopName}'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    titleCtrl.dispose();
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
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  margin: const EdgeInsets.only(right: 6),
                                  decoration: BoxDecoration(
                                    color: cs.secondaryContainer,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    tpl.defaultTitleType,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: cs.onSecondaryContainer,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    tpl.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ],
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

  void _openEditorLegalSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _LegalStandardsSheet(
        onUpdated: () {
          if (mounted) setState(() {});
        },
        onInsertCitation: (citation) {
          final line = 'Căn cứ $citation;';
          final cur = _openingCtrl.text.trim();
          _openingCtrl.text = cur.isEmpty ? line : '$line\n$cur';
          _syncDraftFromControllers();
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Đã chèn căn cứ pháp lý vào phần mở đầu văn bản.')),
          );
        },
        onNormalizeDraft: () {
          final svc = LegalStandardsService.instance;
          _openingCtrl.text = svc.normalizeLegalCitations(_openingCtrl.text);
          _closingCtrl.text = svc.normalizeLegalCitations(_closingCtrl.text);
          for (int i = 0; i < _secBodyCtrls.length; i++) {
            _secBodyCtrls[i].text = svc.normalizeLegalCitations(_secBodyCtrls[i].text);
          }
          _syncDraftFromControllers();
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Đã rà soát & chuẩn hóa dẫn chứng theo kho luật v${svc.registryVersion}.',
              ),
            ),
          );
        },
      ),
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
            tooltip: 'Cập nhật & Chèn dẫn chứng luật hiện hành',
            icon: const Icon(Icons.gavel_rounded),
            onPressed: _openEditorLegalSheet,
          ),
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
                      ? SizedBox(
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

/// Bottom sheet tra cứu, cập nhật trực tuyến và chỉnh sửa Kho Văn bản Luật hiện hành
class _LegalStandardsSheet extends StatefulWidget {
  final VoidCallback? onUpdated;
  final ValueChanged<String>? onInsertCitation;
  final VoidCallback? onNormalizeDraft;

  const _LegalStandardsSheet({
    this.onUpdated,
    this.onInsertCitation,
    this.onNormalizeDraft,
  });

  @override
  State<_LegalStandardsSheet> createState() => _LegalStandardsSheetState();
}

class _LegalStandardsSheetState extends State<_LegalStandardsSheet> {
  final _svc = LegalStandardsService.instance;
  bool _syncing = false;
  String _query = '';
  String _statusMsg = '';

  @override
  void initState() {
    super.initState();
    _svc.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _runOnlineSync() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _statusMsg = 'Đang kiểm tra công văn & luật giáo dục mới nhất...';
    });
    final res = await _svc.checkAndSyncLatestLaws();
    if (!mounted) return;
    setState(() {
      _syncing = false;
      _statusMsg = res.message;
    });
    widget.onUpdated?.call();
  }

  Future<void> _showAddOrEditDialog({LegalDocumentItem? existing}) async {
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final issuedCtrl = TextEditingController(text: existing?.issuedDate ?? '');
    final replacesCtrl = TextEditingController(text: existing?.replaces ?? '');
    final citationCtrl = TextEditingController(text: existing?.citation ?? '');
    final summaryCtrl = TextEditingController(text: existing?.summary ?? '');
    final catCtrl = TextEditingController(text: existing?.category ?? 'Công văn địa phương');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Thêm văn bản / Công văn mới' : 'Chỉnh sửa văn bản luật'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Số hiệu văn bản *',
                  hintText: 'VD: Công văn 123/SGDĐT-GDTrH',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Trích yếu / Tên văn bản *',
                  hintText: 'VD: Hướng dẫn nhiệm vụ năm học...',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: issuedCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ngày ban hành / Hiệu lực',
                  hintText: 'VD: 15/08/2026',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: catCtrl,
                decoration: const InputDecoration(labelText: 'Nhóm lĩnh vực'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: replacesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Thay thế văn bản cũ (nếu có)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: citationCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Câu dẫn chứng chuẩn (sau chữ "Căn cứ ...")',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: summaryCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Tóm tắt quy định chính',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (codeCtrl.text.trim().isEmpty || titleCtrl.text.trim().isEmpty) {
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final code = codeCtrl.text.trim();
      final title = titleCtrl.text.trim();
      final item = LegalDocumentItem(
        id: existing?.id ?? 'custom_${DateTime.now().millisecondsSinceEpoch}',
        code: code,
        title: title,
        issuedDate: issuedCtrl.text.trim(),
        effectiveDate: issuedCtrl.text.trim(),
        replaces: replacesCtrl.text.trim(),
        category: catCtrl.text.trim().isEmpty ? 'Công văn địa phương' : catCtrl.text.trim(),
        summary: summaryCtrl.text.trim(),
        citation: citationCtrl.text.trim().isNotEmpty
            ? citationCtrl.text.trim()
            : '$code về $title',
        isCustom: true,
      );
      await _svc.upsertDocument(item);
      if (mounted) {
        setState(() {});
        widget.onUpdated?.call();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final docs = _svc.documents.where((d) {
      if (q.isEmpty) return true;
      return d.code.toLowerCase().contains(q) ||
          d.title.toLowerCase().contains(q) ||
          d.category.toLowerCase().contains(q) ||
          d.summary.toLowerCase().contains(q);
    }).toList();
    final notices = _svc.lastOnlineNotices;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
            child: Row(
              children: [
                Icon(Icons.gavel_rounded, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Kho Văn bản Luật & Thể thức hiện hành',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      Text(
                        _svc.lastSyncLabel,
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: _syncing ? null : _runOnlineSync,
                  icon: _syncing
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: cs.onPrimary,
                          ),
                        )
                      : const Icon(Icons.cloud_sync_rounded, size: 17),
                  label: const Text('Cập nhật luật mới'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showAddOrEditDialog(),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Thêm công văn'),
                ),
                if (widget.onNormalizeDraft != null)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      widget.onNormalizeDraft?.call();
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                    label: const Text('Chuẩn hóa bản nháp'),
                  ),
              ],
            ),
          ),
          if (_statusMsg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _statusMsg,
                  style: TextStyle(fontSize: 12, color: cs.onSurface),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded, size: 19),
                hintText: 'Tìm số hiệu luật, Thông tư, Nghị định, Công văn...',
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              children: [
                if (notices.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: cs.tertiaryContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: cs.tertiary.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.new_releases_rounded, size: 17, color: cs.tertiary),
                            const SizedBox(width: 6),
                            Text(
                              'Văn bản mới phát hiện trực tuyến (${notices.length})',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                                color: cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final n in notices)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    '• ${n.code}: ${n.title}',
                                    style: const TextStyle(fontSize: 11.8),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                TextButton(
                                  onPressed: () async {
                                    await _svc.upsertDocument(
                                      LegalDocumentItem(
                                        id: 'online_${n.code.hashCode}',
                                        code: n.code,
                                        title: n.title,
                                        issuedDate: 'Mới cập nhật',
                                        effectiveDate: 'Hiện hành',
                                        category: 'Văn bản mới (${n.source})',
                                        summary: n.title,
                                        citation: '${n.code} (${n.title})',
                                        url: n.url,
                                        isCustom: true,
                                      ),
                                    );
                                    if (mounted) {
                                      setState(() {});
                                      widget.onUpdated?.call();
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Đã lưu ${n.code} vào kho luật.')),
                                      );
                                    }
                                  },
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text('Lưu', style: TextStyle(fontSize: 11.5)),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                for (final d in docs)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: cs.primary.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  d.code,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: cs.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  d.category,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (d.isCustom)
                                Icon(Icons.edit_note_rounded, size: 16, color: cs.tertiary),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            d.title,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          if (d.replaces.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Thay thế: ${d.replaces}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: cs.error,
                              ),
                            ),
                          ],
                          if (d.summary.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              d.summary,
                              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                          ],
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (widget.onInsertCitation != null)
                                FilledButton.tonalIcon(
                                  onPressed: () {
                                    widget.onInsertCitation?.call(d.citation);
                                    Navigator.pop(context);
                                  },
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.add_task_rounded, size: 14),
                                  label: const Text('Chèn căn cứ', style: TextStyle(fontSize: 11.5)),
                                ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: 'Căn cứ ${d.citation};'));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Đã sao chép dẫn chứng ${d.code}.')),
                                  );
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.copy_rounded, size: 14),
                                label: const Text('Chép dẫn chứng', style: TextStyle(fontSize: 11.5)),
                              ),
                              TextButton(
                                onPressed: () => _showAddOrEditDialog(existing: d),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text('Sửa', style: TextStyle(fontSize: 11.5)),
                              ),
                              if (d.isCustom)
                                TextButton(
                                  onPressed: () async {
                                    await _svc.deleteCustomDocument(d.id);
                                    if (mounted) {
                                      setState(() {});
                                      widget.onUpdated?.call();
                                    }
                                  },
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text('Xóa / Mặc định', style: TextStyle(fontSize: 11.5)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
