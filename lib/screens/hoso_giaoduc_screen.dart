import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:share_plus/share_plus.dart';
import '../services/app_shared_data_store.dart';
import '../services/hoso_giaoduc_service.dart';

/// Màn hình Hồ sơ giáo dục & Ký số 100% Native (KHÔNG nhảy qua web).
/// Hỗ trợ:
/// - Duyệt cây thư mục & hộp tài liệu (`app.kyso.serv.thumuc.*`) với breadcrumb ngang tối ưu cho di động.
/// - Xem danh sách tệp, tải về & chia sẻ trực tiếp (`app.kyso.serv.file.*`), xem lịch sử ký, ghi chú & thùng rác.
/// - Đánh dấu sao (★) yêu thích cả Thư mục lẫn Tệp, lưu bền vững và truy cập 1 chạm ở tab Yêu thích.
/// - Đầy đủ 4 cơ chế ký số (VNPT SmartCA, Viettel MySign, Ban Cơ yếu CP, VNPT Plugin / IT3), ký đơn & ký hàng loạt.
class HoSoGiaoDucScreen extends StatefulWidget {
  final int openTrigger;
  final InAppWebViewController? Function() getWebController;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;

  const HoSoGiaoDucScreen({
    super.key,
    required this.openTrigger,
    required this.getWebController,
    required this.onBridgeCall,
  });

  @override
  State<HoSoGiaoDucScreen> createState() => _HoSoGiaoDucScreenState();
}

class _HoSoGiaoDucScreenState extends State<HoSoGiaoDucScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();

  // Tree & Navigation state
  bool _hopTaiLieuMode = false;
  bool _loadingTree = false;
  bool _loadingFiles = false;
  bool _loadingTrash = false;
  String? _treeError;
  String? _filesError;
  String _namHoc = HoSoGiaoDucService.resolveAppNamHoc();
  String _quotaLabel = '';

  List<HoSoFolder> _rootFolders = [];
  List<HoSoFolder> _breadcrumb = [];
  String _activeFolderId = '';
  String _activeFolderName = '';
  List<HoSoFile> _currentFiles = [];
  List<HoSoFile> _trashFiles = [];

  // Filter & Selection
  String _searchQuery = '';
  int _fileStatusFilter = 0; // 0: Tất cả, 1: Chưa ký, 2: Đã ký
  bool _multiSelectMode = false;
  final Set<String> _selectedFileIds = <String>{};

  // Favorites
  List<HoSoFavoriteFolder> _favFolders = [];
  List<HoSoFavoriteFile> _favFiles = [];

  // Digital Signature state
  KySoConfig _kySoConfig = const KySoConfig();
  bool _signing = false;
  bool _cancelSignRequested = false;
  bool _forcePollNow = false;
  Completer<void>? _pollWakeup;
  String _signProgressText = '';
  int _signDone = 0;
  int _signTotal = 0;
  final List<Map<String, dynamic>> _signSessionLogs = [];
  final Set<String> _downloadingIds = <String>{};

  static const int _kTabIndex = 27;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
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
      _loadYearSnapshotAndRefresh();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && _tabController.index == 2 && _trashFiles.isEmpty) {
        _loadTrashFiles();
      }
    });
    _bootstrap();
  }

  @override
  void didUpdateWidget(covariant HoSoGiaoDucScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger) {
      if (_needsReload) {
        _needsReload = false;
        _resetScrollToTop();
        _loadYearSnapshotAndRefresh();
      } else if (_rootFolders.isEmpty && !_loadingTree) {
        _loadFolderTree(force: false);
      }
      _loadFavorites();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _signing) {
      _triggerImmediatePoll();
    }
  }

  void _triggerImmediatePoll() {
    _forcePollNow = true;
    if (_pollWakeup != null && !_pollWakeup!.isCompleted) {
      _pollWakeup!.complete();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    final sharedYear = st.appNamHocCode;
    final epochChanged = _lastStoreEpoch != st.sessionEpoch;
    if (epochChanged || (sharedYear.isNotEmpty && sharedYear != _namHoc)) {
      _lastStoreEpoch = st.sessionEpoch;
      setState(() {
        if (sharedYear.isNotEmpty) _namHoc = sharedYear;
        _breadcrumb = [];
        _activeFolderId = '';
        _activeFolderName = '';
        _currentFiles = [];
        _rootFolders = [];
        _trashFiles = [];
      });
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      _loadYearSnapshotAndRefresh();
    }
  }

  Future<void> _loadYearSnapshotAndRefresh() async {
    try {
      final cached = await HoSoGiaoDucService.loadCachedFolderTree(namHoc: _namHoc);
      if (mounted && cached.isNotEmpty && _rootFolders.isEmpty) {
        setState(() => _rootFolders = cached);
      }
    } catch (e) {
      if (mounted) setState(() => _treeError = e.toString());
    }
    await _loadFavorites();
    await _loadFolderTree(force: true);
  }

  Future<void> _bootstrap() async {
    try {
      final cached = await HoSoGiaoDucService.loadCachedFolderTree(namHoc: _namHoc);
      if (mounted && cached.isNotEmpty) {
        setState(() => _rootFolders = cached);
      }
    } catch (e) {
      if (mounted) setState(() => _treeError = e.toString());
    }
    await Future.wait([
      _loadFavorites(),
      _loadKySoConfigAndAutoFetch(),
    ]);
    await _loadFolderTree(force: false);
  }

  Future<void> _loadFavorites() async {
    final results = await Future.wait([
      HoSoGiaoDucService.loadFavoriteFolders(namHoc: _namHoc),
      HoSoGiaoDucService.loadFavoriteFiles(namHoc: _namHoc),
    ]);
    if (!mounted) return;
    setState(() {
      _favFolders = results[0] as List<HoSoFavoriteFolder>;
      _favFiles = results[1] as List<HoSoFavoriteFile>;
    });
  }

  Future<void> _loadKySoConfigAndAutoFetch({bool showFeedback = false}) async {
    var cfg = await HoSoGiaoDucService.loadKySoConfig();
    if (cfg.account.isEmpty || cfg.serial.isEmpty || showFeedback) {
      final cred = await HoSoGiaoDucService.fetchKySoCredentials(
        widget.getWebController(),
        onBridgeCall: widget.onBridgeCall,
        namHocOverride: _namHoc,
      );
      if (cred['ok'] == true) {
        final acc = (cred['account'] ?? '').toString().trim();
        final ser = (cred['serial'] ?? '').toString().trim();
        if (acc.isNotEmpty || ser.isNotEmpty) {
          cfg = cfg.copyWith(
            account: acc.isNotEmpty ? acc : cfg.account,
            serial: ser.isNotEmpty ? ser : cfg.serial,
          );
          await HoSoGiaoDucService.saveKySoConfig(cfg);
        }
      }
    }
    if (!mounted) return;
    setState(() => _kySoConfig = cfg);
    if (showFeedback) {
      _showSnack(
        cfg.account.isNotEmpty && cfg.serial.isNotEmpty
            ? 'Đã tự lấy chứng thư số: ${cfg.account}'
            : 'Chưa tự lấy được đủ Tài khoản/Serial CTS từ vnEdu. Bạn có thể nhập tay trong cấu hình.',
      );
    }
  }

  Future<void> _loadFolderTree({bool force = false}) async {
    if (_loadingTree) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loadingTree = true;
      _treeError = null;
    });

    final res = await HoSoGiaoDucService.fetchFolderTree(
      widget.getWebController(),
      force: force,
      hopTaiLieu: _hopTaiLieuMode,
      namHocOverride: _namHoc,
    );
    if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;

    if (res['ok'] == true) {
      final folders = (res['folders'] as List<HoSoFolder>?) ?? [];
      final quota = res['quota'];
      String quotaText = '';
      if (quota is Map && quota['success'] != false) {
        final used = quota['used'] ?? quota['da_dung'] ?? quota['dung_luong'];
        final total = quota['total'] ?? quota['tong'] ?? quota['max'];
        if (used != null && total != null) {
          quotaText = '$used / $total';
        }
      }
      setState(() {
        _loadingTree = false;
        _rootFolders = folders;
        _namHoc = (res['namHoc'] ?? '').toString();
        _quotaLabel = quotaText;
        // Giữ breadcrumb nếu vẫn hợp lệ, ngược lại quay về gốc
        if (_breadcrumb.isNotEmpty) {
          final rebuilt = _findPathById(folders, _breadcrumb.last.id);
          if (rebuilt != null) {
            _breadcrumb = rebuilt;
          } else {
            _breadcrumb = [];
            _activeFolderId = '';
            _activeFolderName = '';
            _currentFiles = [];
          }
        }
      });
    } else {
      setState(() {
        _loadingTree = false;
        _treeError = (res['error'] ?? 'Không tải được cây thư mục Hồ sơ giáo dục.').toString();
      });
    }
  }

  List<HoSoFolder>? _findPathById(List<HoSoFolder> nodes, String targetId) {
    for (final f in nodes) {
      if (f.id == targetId) return [f];
      if (f.children.isNotEmpty) {
        final sub = _findPathById(f.children, targetId);
        if (sub != null) return [f, ...sub];
      }
    }
    return null;
  }

  List<HoSoFolder> get _visibleSubfolders {
    final base = _breadcrumb.isEmpty ? _rootFolders : _breadcrumb.last.children;
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return base;
    return base.where((f) => f.name.toLowerCase().contains(q)).toList();
  }

  List<HoSoFile> get _visibleFiles {
    final q = _searchQuery.trim().toLowerCase();
    return _currentFiles.where((f) {
      if (_fileStatusFilter == 1 && f.isSigned) return false;
      if (_fileStatusFilter == 2 && !f.isSigned) return false;
      if (q.isNotEmpty &&
          !f.name.toLowerCase().contains(q) &&
          !f.creator.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openFolder(HoSoFolder folder) async {
    final path = _findPathById(_rootFolders, folder.id);
    setState(() {
      if (path != null) {
        _breadcrumb = path;
      } else {
        _breadcrumb = [..._breadcrumb, folder];
      }
      _activeFolderId = folder.id;
      _activeFolderName = folder.name;
      _selectedFileIds.clear();
      _multiSelectMode = false;
    });
    await _loadFilesForFolder(folder.id, folder.name, force: false);
  }

  Future<void> _openFolderById(String folderId, String folderName) async {
    _tabController.animateTo(0);
    final path = _findPathById(_rootFolders, folderId);
    setState(() {
      if (path != null) {
        _breadcrumb = path;
      } else {
        _breadcrumb = [HoSoFolder(id: folderId, name: folderName)];
      }
      _activeFolderId = folderId;
      _activeFolderName = folderName;
      _selectedFileIds.clear();
      _multiSelectMode = false;
    });
    await _loadFilesForFolder(folderId, folderName, force: false);
  }

  Future<void> _navigateBreadcrumb(int index) async {
    if (index < 0) {
      setState(() {
        _breadcrumb = [];
        _activeFolderId = '';
        _activeFolderName = '';
        _currentFiles = [];
        _filesError = null;
        _selectedFileIds.clear();
        _multiSelectMode = false;
      });
      return;
    }
    final nextPath = _breadcrumb.sublist(0, index + 1);
    final target = nextPath.last;
    setState(() {
      _breadcrumb = nextPath;
      _activeFolderId = target.id;
      _activeFolderName = target.name;
      _selectedFileIds.clear();
      _multiSelectMode = false;
    });
    await _loadFilesForFolder(target.id, target.name, force: false);
  }

  Future<void> _loadFilesForFolder(
    String folderId,
    String folderName, {
    bool force = false,
  }) async {
    if (folderId.isEmpty) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() {
      _loadingFiles = true;
      _filesError = null;
    });
    final res = await HoSoGiaoDucService.fetchFolderFiles(
      widget.getWebController(),
      folderId: folderId,
      folderName: folderName,
      namHocOverride: _namHoc,
      force: force,
    );
    if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
    if (res['ok'] == true) {
      final partial = res['partialError'] == true;
      final partialMsg = (res['error'] ?? '').toString().trim();
      setState(() {
        _loadingFiles = false;
        _currentFiles = (res['files'] as List<HoSoFile>?) ?? [];
        _filesError = partial && partialMsg.isNotEmpty ? partialMsg : null;
      });
    } else {
      setState(() {
        _loadingFiles = false;
        _filesError = (res['error'] ?? '[app.kyso.serv.file.getList] Không tải được danh sách tệp.').toString();
      });
    }
  }

  Future<void> _loadTrashFiles({bool force = false}) async {
    if (_loadingTrash) return;
    final int reqEpoch = AppSharedDataStore.instance.sessionEpoch;
    setState(() => _loadingTrash = true);
    final res = await HoSoGiaoDucService.fetchDeletedFiles(
      widget.getWebController(),
      namHocOverride: _namHoc,
      force: force,
    );
    if (!mounted || AppSharedDataStore.instance.sessionEpoch != reqEpoch) return;
    final partial = res['partialError'] == true;
    final errMsg = (res['error'] ?? '').toString().trim();
    setState(() {
      _loadingTrash = false;
      if (res['ok'] == true) {
        _trashFiles = (res['files'] as List<HoSoFile>?) ?? [];
        if (partial && errMsg.isNotEmpty) _treeError = errMsg;
      } else if (errMsg.isNotEmpty) {
        _treeError = errMsg;
      }
    });
  }

  bool _isFolderFav(String id) => _favFolders.any((e) => e.id == id);
  bool _isFileFav(String id) => _favFiles.any((e) => e.id == id);

  Future<void> _toggleFolderFavorite(HoSoFolder folder) async {
    final wasFav = _isFolderFav(folder.id);
    final updated = await HoSoGiaoDucService.toggleFavoriteFolder(folder, namHoc: _namHoc);
    if (!mounted) return;
    setState(() => _favFolders = updated);
    _showSnack(
      wasFav
          ? 'Đã bỏ ghim thư mục "${folder.name}".'
          : 'Đã đánh dấu yêu thích thư mục "${folder.name}".',
    );
  }

  Future<void> _toggleFileFavorite(HoSoFile file) async {
    final wasFav = _isFileFav(file.id);
    final updated = await HoSoGiaoDucService.toggleFavoriteFile(file, namHoc: _namHoc);
    if (!mounted) return;
    setState(() => _favFiles = updated);
    _showSnack(
      wasFav
          ? 'Đã bỏ ghim tệp "${file.name}".'
          : 'Đã đánh dấu yêu thích tệp "${file.name}".',
    );
  }

  Future<void> _downloadAndShareFile(HoSoFile file) async {
    if (_downloadingIds.contains(file.id)) return;
    setState(() => _downloadingIds.add(file.id));
    final res = await HoSoGiaoDucService.downloadFileLocal(
      widget.getWebController(),
      fileId: file.id,
      fileName: file.name,
      namHocOverride: _namHoc,
    );
    if (!mounted) return;
    setState(() => _downloadingIds.remove(file.id));

    if (res['ok'] == true && res['path'] != null) {
      final path = res['path'].toString();
      await Share.shareXFiles(
        [XFile(path)],
        text: 'Hồ sơ giáo dục: ${file.name}',
      );
    } else {
      _showSnack((res['error'] ?? 'Không tải được tệp.').toString(), isError: true);
    }
  }

  // ---------------- Digital Signature Flows ----------------

  Future<void> _openSignSheet(List<HoSoFile> filesToSign) async {
    if (filesToSign.isEmpty) return;
    if (_kySoConfig.account.isEmpty || _kySoConfig.serial.isEmpty) {
      await _loadKySoConfigAndAutoFetch();
      if (!mounted) return;
    }

    var draft = _kySoConfig;
    final accCtrl = TextEditingController(text: draft.account);
    final serCtrl = TextEditingController(text: draft.serial);
    final reasonCtrl = TextEditingController(text: draft.reason);

    final confirmed = await showModalBottomSheet<KySoConfig>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.verified_rounded, color: Color(0xFF059669)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            filesToSign.length == 1
                                ? 'Ký số tệp hồ sơ'
                                : 'Ký số hàng loạt (${filesToSign.length} tệp)',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    if (filesToSign.length == 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          filesToSign.first.name,
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    const Text(
                      'Cơ chế ký số',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: KySoProvider.values.map((prov) {
                        final selected = draft.provider == prov;
                        return ChoiceChip(
                          label: Text(prov.label),
                          selected: selected,
                          onSelected: (_) {
                            setModalState(() => draft = draft.copyWith(provider: prov));
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      draft.provider.subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Thông tin chứng thư số',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            final cred = await HoSoGiaoDucService.fetchKySoCredentials(
                              widget.getWebController(),
                              onBridgeCall: widget.onBridgeCall,
                            );
                            if (cred['ok'] == true) {
                              final a = (cred['account'] ?? '').toString().trim();
                              final s = (cred['serial'] ?? '').toString().trim();
                              if (a.isNotEmpty) accCtrl.text = a;
                              if (s.isNotEmpty) serCtrl.text = s;
                              setModalState(() {
                                draft = draft.copyWith(
                                  account: accCtrl.text.trim(),
                                  serial: serCtrl.text.trim(),
                                );
                              });
                            }
                          },
                          icon: const Icon(Icons.sync_rounded, size: 16),
                          label: const Text('Tự lấy từ vnEdu'),
                        ),
                      ],
                    ),
                    TextField(
                      controller: accCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tài khoản ký số (CCCD / MST)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: serCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Serial chứng thư số (CTS)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            value: draft.role,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Vai trò ký',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 1, child: Text('GV bộ môn')),
                              DropdownMenuItem(value: 2, child: Text('GVCN / Tổ CM')),
                              DropdownMenuItem(value: 3, child: Text('Ban giám hiệu')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() => draft = draft.copyWith(role: v));
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<KySoSignPosition>(
                            value: draft.position,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Vị trí chữ ký',
                              border: OutlineInputBorder(),
                            ),
                            items: KySoSignPosition.values
                                .map((p) => DropdownMenuItem(value: p, child: Text(p.label)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() => draft = draft.copyWith(position: v));
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Lý do ký số',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () {
                          final next = draft.copyWith(
                            account: accCtrl.text.trim(),
                            serial: serCtrl.text.trim(),
                            reason: reasonCtrl.text.trim().isNotEmpty
                                ? reasonCtrl.text.trim()
                                : 'Ký duyệt hồ sơ giáo dục',
                          );
                          if ((next.provider == KySoProvider.smartCa ||
                                  next.provider == KySoProvider.mySign) &&
                              (next.account.isEmpty || next.serial.isEmpty)) {
                            _showSnack(
                              'Vui lòng nhập Tài khoản và Serial chứng thư số cho ${next.provider.label}.',
                              isError: true,
                            );
                            return;
                          }
                          Navigator.pop(ctx, next);
                        },
                        icon: const Icon(Icons.draw_rounded),
                        label: Text(
                          filesToSign.length == 1
                              ? 'Gửi lệnh ký số (${draft.provider.label})'
                              : 'Bắt đầu ký ${filesToSign.length} tệp (${draft.provider.label})',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    accCtrl.dispose();
    serCtrl.dispose();
    reasonCtrl.dispose();

    if (confirmed == null || !mounted) return;
    await HoSoGiaoDucService.saveKySoConfig(confirmed);
    setState(() => _kySoConfig = confirmed);
    await _executeBatchSign(filesToSign, confirmed);
  }

  Future<void> _executeBatchSign(
    List<HoSoFile> files,
    KySoConfig config,
  ) async {
    if (_signing) return;
    setState(() {
      _signing = true;
      _cancelSignRequested = false;
      _signDone = 0;
      _signTotal = files.length;
      _signProgressText = 'Đang khởi tạo ký số (${config.provider.label})...';
    });

    int successCount = 0;
    for (int i = 0; i < files.length; i++) {
      if (!mounted || _cancelSignRequested) break;
      final file = files[i];
      setState(() {
        _signProgressText =
            '(${i + 1}/${files.length}) Đang băm & gửi lệnh ký "${file.name}"...';
      });

      final signRes = await HoSoGiaoDucService.signSingleFile(
        widget.getWebController(),
        file: file,
        config: config,
        namHocOverride: _namHoc,
      );
      if (!mounted) break;

      if (signRes['ok'] != true) {
        final err = (signRes['error'] ?? signRes['message'] ?? 'Ký số thất bại.').toString();
        setState(() {
          _signSessionLogs.insert(0, {
            'fileName': file.name,
            'ok': false,
            'provider': config.provider.label,
            'message': err,
            'time': _formatNowTime(),
          });
          _signDone = i + 1;
        });
        continue;
      }

      // Nếu là ký từ xa (SmartCA / MySign), chờ xác nhận trên app ký số trên điện thoại
      bool verifiedSigned = signRes['waitingConfirm'] != true;
      if (signRes['waitingConfirm'] == true) {
        setState(() {
          _signProgressText =
              '(${i + 1}/${files.length}) Đã gửi lệnh tới ${config.provider.label}. Hãy mở app ký số để xác nhận!';
        });
        final deadline = DateTime.now().add(const Duration(seconds: 120));
        while (mounted && !_cancelSignRequested && DateTime.now().isBefore(deadline)) {
          _forcePollNow = false;
          _pollWakeup = Completer<void>();
          await Future.any([
            Future.delayed(const Duration(seconds: 4)),
            _pollWakeup!.future,
          ]);
          if (!mounted || _cancelSignRequested) break;
          final chk = await HoSoGiaoDucService.checkFileSignStatus(
            widget.getWebController(),
            fileId: file.id,
          );
          if (chk['signed'] == true) {
            verifiedSigned = true;
            break;
          }
          if (_forcePollNow && mounted) {
            setState(() {
              _signProgressText =
                  '(${i + 1}/${files.length}) Đã kiểm tra lại — vẫn đang chờ xác nhận trên ${config.provider.label}...';
            });
          }
        }
      }

      if (verifiedSigned) {
        successCount++;
      }
      if (mounted) {
        setState(() {
          _signDone = i + 1;
          _signSessionLogs.insert(0, {
            'fileName': file.name,
            'ok': verifiedSigned,
            'provider': config.provider.label,
            'message': verifiedSigned
                ? 'Đã ký số thành công'
                : 'Đã gửi lệnh ký — chờ xác nhận trên ${config.provider.label}',
            'time': _formatNowTime(),
          });
          // Cập nhật trạng thái file trong danh sách hiện tại
          _currentFiles = _currentFiles.map((f) {
            if (f.id != file.id) return f;
            return f.copyWith(
              isSigned: verifiedSigned ? true : f.isSigned,
              waitConfirm: !verifiedSigned,
            );
          }).toList();
        });
      }
    }

    if (!mounted) return;
    setState(() {
      _signing = false;
      _signProgressText = '';
      _selectedFileIds.clear();
      _multiSelectMode = false;
    });
    _showSnack(
      successCount == files.length
          ? 'Đã ký số thành công $successCount/${files.length} tệp!'
          : 'Hoàn tất phiên ký: $successCount/${files.length} tệp đã xác nhận ký.',
    );
    if (_activeFolderId.isNotEmpty) {
      _loadFilesForFolder(_activeFolderId, _activeFolderName, force: true);
    }
  }

  Future<void> _openConfigOnlySheet() async {
    var draft = _kySoConfig;
    final accCtrl = TextEditingController(text: draft.account);
    final serCtrl = TextEditingController(text: draft.serial);
    final reasonCtrl = TextEditingController(text: draft.reason);

    final saved = await showModalBottomSheet<KySoConfig>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.tune_rounded, color: Color(0xFF0284C7)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Cấu hình Ký số Hồ sơ giáo dục',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: KySoProvider.values.map((prov) {
                    return ChoiceChip(
                      label: Text(prov.label),
                      selected: draft.provider == prov,
                      onSelected: (_) =>
                          setModalState(() => draft = draft.copyWith(provider: prov)),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: accCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tài khoản ký số (CCCD / MST)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: serCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Serial chứng thư số (CTS)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Lý do ký mặc định',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await _loadKySoConfigAndAutoFetch(showFeedback: true);
                          accCtrl.text = _kySoConfig.account;
                          serCtrl.text = _kySoConfig.serial;
                          setModalState(() {});
                        },
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: const Text('Tự lấy CTS'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(
                            ctx,
                            draft.copyWith(
                              account: accCtrl.text.trim(),
                              serial: serCtrl.text.trim(),
                              reason: reasonCtrl.text.trim(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.save_rounded, size: 18),
                        label: const Text('Lưu cấu hình'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    accCtrl.dispose();
    serCtrl.dispose();
    reasonCtrl.dispose();

    if (saved != null && mounted) {
      await HoSoGiaoDucService.saveKySoConfig(saved);
      setState(() => _kySoConfig = saved);
      _showSnack('Đã lưu cấu hình ký số (${saved.provider.label}).');
    }
  }

  // ---------------- File Detail Bottom Sheet (0 web jump) ----------------

  Future<void> _openFileDetailSheet(HoSoFile file) async {
    final noteCtrl = TextEditingController(text: file.note);
    List<dynamic> history = [];
    bool loadingHist = true;
    bool savingNote = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (loadingHist) {
              loadingHist = false;
              HoSoGiaoDucService.fetchFileHistory(
                widget.getWebController(),
                fileId: file.id,
              ).then((res) {
                if (ctx.mounted) {
                  setModalState(() {
                    history = (res['history'] is List) ? res['history'] as List : [];
                  });
                }
              });
            }
            final isFav = _isFileFav(file.id);

            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildFileExtBadge(file.ext),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                file.name,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  _buildSignStatusChip(file),
                                  if (file.sizeLabel.isNotEmpty)
                                    Text(file.sizeLabel, style: const TextStyle(fontSize: 12)),
                                  Text('v${file.version}', style: const TextStyle(fontSize: 12)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: isFav ? 'Bỏ yêu thích' : 'Đánh dấu yêu thích',
                          icon: Icon(
                            isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                            color: isFav ? Colors.amber : null,
                          ),
                          onPressed: () async {
                            await _toggleFileFavorite(file);
                            if (ctx.mounted) setModalState(() {});
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (file.folderName.isNotEmpty || file.creator.isNotEmpty || file.createdAt.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (file.folderName.isNotEmpty)
                              Text('Thư mục: ${file.folderName}', style: const TextStyle(fontSize: 12)),
                            if (file.creator.isNotEmpty)
                              Text('Người tạo: ${file.creator}', style: const TextStyle(fontSize: 12)),
                            if (file.createdAt.isNotEmpty)
                              Text('Ngày tạo: ${file.createdAt}', style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openSignSheet([file]);
                            },
                            icon: const Icon(Icons.verified_rounded, size: 18),
                            label: Text(file.isSigned ? 'Ký bổ sung' : 'Ký số ngay'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _downloadAndShareFile(file);
                            },
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: const Text('Tải về & Mở'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Ghi chú hồ sơ',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: noteCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Nhập ghi chú cho tệp...',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: savingNote
                              ? null
                              : () async {
                                  setModalState(() => savingNote = true);
                                  final r = await HoSoGiaoDucService.saveFileNote(
                                    widget.getWebController(),
                                    fileId: file.id,
                                    note: noteCtrl.text.trim(),
                                  );
                                  if (ctx.mounted) {
                                    setModalState(() => savingNote = false);
                                  }
                                  _showSnack(
                                    (r['message'] ?? (r['ok'] == true ? 'Đã lưu ghi chú.' : 'Lỗi lưu ghi chú.')).toString(),
                                    isError: r['ok'] != true,
                                  );
                                },
                          child: savingNote
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Lưu'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Lịch sử ký số & phiên bản (${history.length})',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    if (history.isEmpty)
                      Text(
                        'Chưa có lịch sử ký hoặc phiên bản bổ sung.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      ...history.take(8).map((h) {
                        final m = h is Map ? Map<String, dynamic>.from(h) : <String, dynamic>{};
                        final who = (m['nguoi_ky'] ?? m['ten_nguoi_ky'] ?? m['full_name'] ?? m['user_name'] ?? 'Hệ thống').toString();
                        final when = (m['ngay_ky'] ?? m['created_at'] ?? m['time'] ?? '').toString();
                        final action = (m['noi_dung'] ?? m['action'] ?? m['mo_ta'] ?? 'Ký số / cập nhật').toString();
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.history_rounded, size: 18),
                          title: Text(who, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          subtitle: Text('$action${when.isNotEmpty ? ' • $when' : ''}', style: const TextStyle(fontSize: 11)),
                        );
                      }),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    noteCtrl.dispose();
  }

  // ---------------- UI Helpers ----------------

  String _formatNowTime() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  Widget _buildFileExtBadge(String ext) {
    final e = ext.toUpperCase();
    Color bg = const Color(0xFFDC2626);
    if (e.contains('DOC')) bg = const Color(0xFF2563EB);
    if (e.contains('XLS')) bg = const Color(0xFF16A34A);
    if (e.contains('PPT')) bg = const Color(0xFFEA580C);
    if (e.contains('ZIP') || e.contains('RAR')) bg = const Color(0xFF7C3AED);
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg.withOpacity(0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: bg.withOpacity(0.4)),
      ),
      child: Text(
        e.length > 4 ? e.substring(0, 4) : e,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: bg),
      ),
    );
  }

  Widget _buildSignStatusChip(HoSoFile file) {
    if (file.waitConfirm) {
      return _statusPill('Chờ xác nhận', const Color(0xFFD97706));
    }
    if (file.isSigned) {
      return _statusPill(
        file.signCount > 1 ? 'Đã ký (${file.signCount})' : 'Đã ký số',
        const Color(0xFF059669),
      );
    }
    return _statusPill('Chưa ký', const Color(0xFF64748B));
  }

  Widget _statusPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  // ---------------- Build ----------------

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasCert = _kySoConfig.account.isNotEmpty && _kySoConfig.serial.isNotEmpty;

    return Scaffold(
      body: Column(
        children: [
          // Header gọn gàng + trạng thái Ký số
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(bottom: BorderSide(color: cs.outlineVariant.withOpacity(0.4))),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.folder_special_rounded, color: Color(0xFF0284C7)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: () async {
                              final curY = int.tryParse(_namHoc) ?? (DateTime.now().month < 8 ? DateTime.now().year - 1 : DateTime.now().year);
                              final choices = [curY, curY - 1, curY - 2, curY + 1].toSet().toList()..sort((a, b) => b.compareTo(a));
                              final picked = await showMenu<String>(
                                context: context,
                                position: const RelativeRect.fromLTRB(40, 100, 160, 0),
                                items: choices
                                    .map((y) => PopupMenuItem<String>(
                                          value: y.toString(),
                                          child: Text('Năm học $y - ${y + 1}'),
                                        ))
                                    .toList(),
                              );
                              if (picked != null && picked != _namHoc && mounted) {
                                await AppSharedDataStore.instance.setNamHoc(picked);
                                if (!mounted) return;
                                setState(() {
                                  _namHoc = picked;
                                  _breadcrumb = [];
                                  _activeFolderId = '';
                                  _activeFolderName = '';
                                  _currentFiles = [];
                                  _rootFolders = [];
                                });
                                _loadYearSnapshotAndRefresh();
                              }
                            },
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    'Hồ sơ giáo dục • ${HoSoGiaoDucService.formatSchoolYearLabel(_namHoc)}',
                                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const Icon(Icons.arrow_drop_down_rounded, size: 18),
                              ],
                            ),
                          ),
                          if (_quotaLabel.isNotEmpty)
                            Text(
                              'Dung lượng: $_quotaLabel',
                              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    InkWell(
                      onTap: _openConfigOnlySheet,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: (hasCert ? const Color(0xFF059669) : const Color(0xFFD97706))
                              .withOpacity(0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              hasCert ? Icons.verified_user_rounded : Icons.key_rounded,
                              size: 14,
                              color: hasCert ? const Color(0xFF059669) : const Color(0xFFD97706),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _kySoConfig.provider.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: hasCert ? const Color(0xFF059669) : const Color(0xFFD97706),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Làm mới dữ liệu',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      onPressed: () {
                        _loadFolderTree(force: true);
                        if (_activeFolderId.isNotEmpty) {
                          _loadFilesForFolder(_activeFolderId, _activeFolderName, force: true);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TabBar(
                  controller: _tabController,
                  isScrollable: false,
                  labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  tabs: [
                    const Tab(text: 'Thư mục'),
                    Tab(text: 'Yêu thích (${_favFolders.length + _favFiles.length})'),
                    Tab(text: _signing ? 'Đang ký...' : 'Ký số & Rác'),
                  ],
                ),
              ],
            ),
          ),

          // Banner tiến trình ký số nổi khi đang ký
          if (_signing)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: const Color(0xFF059669).withOpacity(0.12),
              child: Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '[$_signDone/$_signTotal] $_signProgressText',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: _triggerImmediatePoll,
                    child: const Text('Kiểm tra'),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _cancelSignRequested = true);
                      _triggerImmediatePoll();
                    },
                    child: const Text('Hủy', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            ),

          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildExplorerTab(cs),
                _buildFavoritesTab(cs),
                _buildSignAndTrashTab(cs),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _selectedFileIds.isNotEmpty
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: cs.surface,
                  border: Border(top: BorderSide(color: cs.outlineVariant)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Đã chọn ${_selectedFileIds.length} tệp',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _selectedFileIds.clear();
                        _multiSelectMode = false;
                      }),
                      child: const Text('Bỏ chọn'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _signing
                          ? null
                          : () {
                              final targets = _currentFiles
                                  .where((f) => _selectedFileIds.contains(f.id))
                                  .toList();
                              _openSignSheet(targets);
                            },
                      icon: const Icon(Icons.verified_rounded, size: 18),
                      label: const Text('Ký số loạt'),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  // ---------------- Tab 1: Explorer ----------------

  Widget _buildExplorerTab(ColorScheme cs) {
    final subfolders = _visibleSubfolders;
    final files = _visibleFiles;

    return Column(
      children: [
        // Search + Mode switch
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Tìm nhanh thư mục hoặc tệp...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(_hopTaiLieuMode ? 'Hộp TL' : 'Cây HS'),
                selected: _hopTaiLieuMode,
                onSelected: (v) {
                  setState(() {
                    _hopTaiLieuMode = v;
                    _breadcrumb = [];
                    _activeFolderId = '';
                    _activeFolderName = '';
                    _currentFiles = [];
                  });
                  _loadFolderTree(force: true);
                },
              ),
            ],
          ),
        ),

        // Breadcrumb ngang
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              ActionChip(
                avatar: const Icon(Icons.home_rounded, size: 16),
                label: const Text('Gốc', style: TextStyle(fontSize: 12)),
                onPressed: () => _navigateBreadcrumb(-1),
              ),
              for (int i = 0; i < _breadcrumb.length; i++) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2),
                  child: Icon(Icons.chevron_right_rounded, size: 18),
                ),
                ActionChip(
                  label: Text(
                    _breadcrumb[i].name,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == _breadcrumb.length - 1 ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  onPressed: () => _navigateBreadcrumb(i),
                ),
              ],
            ],
          ),
        ),

        // Filter & multi-select bar khi đang ở trong 1 thư mục có file
        if (_activeFolderId.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Row(
              children: [
                _filterPill('Tất cả', 0),
                const SizedBox(width: 6),
                _filterPill('Chưa ký', 1),
                const SizedBox(width: 6),
                _filterPill('Đã ký', 2),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _multiSelectMode = !_multiSelectMode;
                      if (!_multiSelectMode) {
                        _selectedFileIds.clear();
                      } else {
                        for (final f in files.where((e) => !e.isSigned)) {
                          _selectedFileIds.add(f.id);
                        }
                      }
                    });
                  },
                  icon: Icon(
                    _multiSelectMode ? Icons.check_box_rounded : Icons.checklist_rounded,
                    size: 16,
                  ),
                  label: Text(_multiSelectMode ? 'Xong' : 'Ký loạt', style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),

        const Divider(height: 1),

        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await _loadFolderTree(force: true);
              if (_activeFolderId.isNotEmpty) {
                await _loadFilesForFolder(_activeFolderId, _activeFolderName, force: true);
              }
            },
            child: _loadingTree && _rootFolders.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _treeError != null && _rootFolders.isEmpty
                    ? SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 48, 12, 88),
                          child: _buildEmptyError(_treeError!, onRetry: () => _loadFolderTree(force: true)),
                        ),
                      )
                    : ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                        children: [
                          if (_treeError != null) ...[
                            Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: cs.errorContainer.withOpacity(0.55),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: cs.error.withOpacity(0.4)),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.error_outline_rounded, size: 18, color: cs.error),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _treeError!,
                                      style: TextStyle(fontSize: 12, color: cs.onErrorContainer),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => _loadFolderTree(force: true),
                                    child: const Text('Thử lại'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (subfolders.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                'Thư mục (${subfolders.length})',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            ...subfolders.map((folder) => _buildFolderTile(folder, cs)),
                            const SizedBox(height: 10),
                          ],

                          if (_activeFolderId.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Text(
                                    'Tệp hồ sơ (${files.length})',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  if (_loadingFiles) ...[
                                    const SizedBox(width: 8),
                                    const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (_filesError != null)
                              _buildEmptyError(
                                _filesError!,
                                onRetry: () => _loadFilesForFolder(
                                  _activeFolderId,
                                  _activeFolderName,
                                  force: true,
                                ),
                              )
                            else if (!_loadingFiles && files.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 24),
                                child: Center(
                                  child: Text(
                                    'Không có tệp nào trong thư mục này.',
                                    style: TextStyle(color: cs.onSurfaceVariant),
                                  ),
                                ),
                              )
                            else
                              ...files.map((file) => _buildFileTile(file, cs)),
                          ] else if (subfolders.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Center(
                                child: Text(
                                  'Không tìm thấy thư mục phù hợp.',
                                  style: TextStyle(color: cs.onSurfaceVariant),
                                ),
                              ),
                            ),
                        ],
                      ),
          ),
        ),
      ],
    );
  }

  Widget _filterPill(String label, int val) {
    final active = _fileStatusFilter == val;
    return InkWell(
      onTap: () => setState(() => _fileStatusFilter = val),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF0284C7).withOpacity(0.16)
              : Colors.grey.withOpacity(0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? const Color(0xFF0284C7) : null,
          ),
        ),
      ),
    );
  }

  Widget _buildFolderTile(HoSoFolder folder, ColorScheme cs) {
    final isFav = _isFolderFav(folder.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
      ),
      child: ListTile(
        dense: true,
        onTap: () => _openFolder(folder),
        leading: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              folder.children.isNotEmpty ? Icons.folder_rounded : Icons.folder_open_rounded,
              color: const Color(0xFFF59E0B),
              size: 30,
            ),
            if (folder.locked)
              const Positioned(
                right: -3,
                bottom: -2,
                child: Icon(Icons.lock_rounded, size: 13, color: Colors.redAccent),
              ),
          ],
        ),
        title: Text(
          folder.name,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: (folder.children.isNotEmpty || folder.fileCount > 0)
            ? Text(
                [
                  if (folder.children.isNotEmpty) '${folder.children.length} thư mục con',
                  if (folder.fileCount > 0) '${folder.fileCount} tệp',
                ].join(' • '),
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              )
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: isFav ? 'Bỏ yêu thích' : 'Đánh dấu yêu thích',
              icon: Icon(
                isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                color: isFav ? Colors.amber : cs.onSurfaceVariant,
                size: 21,
              ),
              onPressed: () => _toggleFolderFavorite(folder),
            ),
            const Icon(Icons.chevron_right_rounded, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildFileTile(HoSoFile file, ColorScheme cs) {
    final isFav = _isFileFav(file.id);
    final selected = _selectedFileIds.contains(file.id);
    final downloading = _downloadingIds.contains(file.id);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected
              ? const Color(0xFF0284C7)
              : cs.outlineVariant.withOpacity(0.5),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          if (_multiSelectMode) {
            setState(() {
              if (selected) {
                _selectedFileIds.remove(file.id);
              } else {
                _selectedFileIds.add(file.id);
              }
            });
          } else {
            _openFileDetailSheet(file);
          }
        },
        onLongPress: () {
          setState(() {
            _multiSelectMode = true;
            _selectedFileIds.add(file.id);
          });
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          child: Row(
            children: [
              if (_multiSelectMode)
                Checkbox(
                  value: selected,
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedFileIds.add(file.id);
                      } else {
                        _selectedFileIds.remove(file.id);
                      }
                    });
                  },
                )
              else
                _buildFileExtBadge(file.ext),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.name,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildSignStatusChip(file),
                        if (file.sizeLabel.isNotEmpty)
                          Text(
                            file.sizeLabel,
                            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                          ),
                        if (file.createdAt.isNotEmpty)
                          Text(
                            file.createdAt,
                            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isFav ? 'Bỏ yêu thích' : 'Yêu thích',
                icon: Icon(
                  isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: isFav ? Colors.amber : cs.onSurfaceVariant,
                  size: 20,
                ),
                onPressed: () => _toggleFileFavorite(file),
              ),
              if (downloading)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                IconButton(
                  tooltip: 'Ký số nhanh',
                  icon: const Icon(Icons.draw_rounded, color: Color(0xFF059669), size: 20),
                  onPressed: _signing ? null : () => _openSignSheet([file]),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- Tab 2: Favorites ----------------

  Widget _buildFavoritesTab(ColorScheme cs) {
    if (_favFolders.isEmpty && _favFiles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_outline_rounded, size: 48, color: cs.onSurfaceVariant),
              const SizedBox(height: 10),
              const Text(
                'Chưa có thư mục hay tệp yêu thích',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Chạm biểu tượng ngôi sao (★) bên cạnh thư mục hoặc tệp bất kỳ để ghim mở nhanh 1 chạm.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      children: [
        if (_favFolders.isNotEmpty) ...[
          Text(
            'Thư mục yêu thích (${_favFolders.length})',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          ..._favFolders.map((ff) {
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
              ),
              child: ListTile(
                dense: true,
                onTap: () => _openFolderById(ff.id, ff.name),
                leading: const Icon(Icons.folder_rounded, color: Color(0xFFF59E0B), size: 28),
                title: Text(ff.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: ff.pathLabel.isNotEmpty
                    ? Text(ff.pathLabel, style: const TextStyle(fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis)
                    : null,
                trailing: IconButton(
                  tooltip: 'Bỏ ghim',
                  icon: const Icon(Icons.star_rounded, color: Colors.amber),
                  onPressed: () => _toggleFolderFavorite(
                    HoSoFolder(id: ff.id, name: ff.name, pathLabel: ff.pathLabel),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
        ],
        if (_favFiles.isNotEmpty) ...[
          Text(
            'Tệp yêu thích (${_favFiles.length})',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          ..._favFiles.map((ff) {
            final fileObj = HoSoFile(
              id: ff.id,
              name: ff.name,
              ext: ff.ext,
              isSigned: ff.isSigned,
              version: ff.version,
              folderId: ff.folderId,
              folderName: ff.folderName,
            );
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
              ),
              child: ListTile(
                dense: true,
                onTap: () => _openFileDetailSheet(fileObj),
                leading: _buildFileExtBadge(ff.ext),
                title: Text(ff.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text(
                  [
                    if (ff.folderName.isNotEmpty) ff.folderName,
                    ff.isSigned ? 'Đã ký số' : 'Chưa ký',
                  ].join(' • '),
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Ký số',
                      icon: const Icon(Icons.draw_rounded, color: Color(0xFF059669), size: 20),
                      onPressed: _signing ? null : () => _openSignSheet([fileObj]),
                    ),
                    IconButton(
                      tooltip: 'Bỏ ghim',
                      icon: const Icon(Icons.star_rounded, color: Colors.amber, size: 20),
                      onPressed: () => _toggleFileFavorite(fileObj),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  // ---------------- Tab 3: Signing Log & Recycle Bin ----------------

  Widget _buildSignAndTrashTab(ColorScheme cs) {
    return RefreshIndicator(
      onRefresh: () => _loadTrashFiles(force: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Nhật ký ký số phiên hiện tại',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                onPressed: _openConfigOnlySheet,
                icon: const Icon(Icons.settings_rounded, size: 16),
                label: const Text('Cấu hình CTS'),
              ),
            ],
          ),
          if (_signSessionLogs.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withOpacity(0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Chưa có lệnh ký số nào trong phiên này. Chọn tệp ở tab Thư mục hoặc Yêu thích để ký ngay bằng ${_kySoConfig.provider.label}.',
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
            )
          else
            ..._signSessionLogs.map((log) {
              final ok = log['ok'] == true;
              return Card(
                margin: const EdgeInsets.only(bottom: 6),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
                ),
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    ok ? Icons.check_circle_rounded : Icons.schedule_rounded,
                    color: ok ? const Color(0xFF059669) : const Color(0xFFD97706),
                  ),
                  title: Text(
                    (log['fileName'] ?? '').toString(),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${log['provider']} • ${log['message']} (${log['time']})',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              );
            }),

          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Thùng rác hồ sơ (${_trashFiles.length})',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                onPressed: () => _loadTrashFiles(force: true),
              ),
            ],
          ),
          if (_loadingTrash)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_trashFiles.isEmpty)
            Text(
              'Thùng rác đang trống.',
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            )
          else
            ..._trashFiles.map((tf) {
              return Card(
                margin: const EdgeInsets.only(bottom: 6),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
                ),
                child: ListTile(
                  dense: true,
                  leading: _buildFileExtBadge(tf.ext),
                  title: Text(tf.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: tf.createdAt.isNotEmpty
                      ? Text(tf.createdAt, style: const TextStyle(fontSize: 11))
                      : null,
                  trailing: FilledButton.tonal(
                    onPressed: () async {
                      final r = await HoSoGiaoDucService.restoreDeletedFile(
                        widget.getWebController(),
                        fileId: tf.id,
                      );
                      _showSnack(
                        (r['message'] ?? '').toString(),
                        isError: r['ok'] != true,
                      );
                      if (r['ok'] == true) {
                        _loadTrashFiles(force: true);
                      }
                    },
                    child: const Text('Khôi phục', style: TextStyle(fontSize: 12)),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildEmptyError(String message, {required VoidCallback onRetry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 42, color: Colors.orange),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Thử tải lại'),
            ),
          ],
        ),
      ),
    );
  }
}
