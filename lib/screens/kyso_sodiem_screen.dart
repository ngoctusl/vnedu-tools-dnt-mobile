import 'dart:async';
import 'package:flutter/material.dart';
import '../services/background_permission_service.dart';

class KySoSoDiemScreen extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;

  const KySoSoDiemScreen({
    super.key,
    required this.onBridgeCall,
    required this.onOpenVnEduWeb,
  });

  @override
  State<KySoSoDiemScreen> createState() => _KySoSoDiemScreenState();
}

class _KySoSoDiemScreenState extends State<KySoSoDiemScreen> {
  final TextEditingController _accountCtrl = TextEditingController();
  final TextEditingController _seriCtrl = TextEditingController();

  final Set<int> _selectedRoles = <int>{1, 2, 3}; // 1 = GVBM, 2 = GVCN, 3 = BGH
  int _trangThaiKy = 1; // 1 = Chưa ký, 2 = Đã ký
  static const int _hocKy = 0; // Mặc định luôn là Cả năm
  String _giaoVienId = '';
  String _namHoc = '';

  bool _loading = false;
  bool _signing = false;
  bool _cancelRequested = false;
  bool _showSmartCaConfig = false;
  String? _error;
  String? _signError;
  String _lastServerHint = '';
  String _signProgressText = '';
  int _signDone = 0;
  int _signTotal = 0;

  List<Map<String, dynamic>> _items = [];
  final Set<String> _selectedIds = <String>{};
  final Map<String, Map<String, dynamic>> _monPhuCache = {};
  final Set<String> _monPhuLoadingIds = {};

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  @override
  void dispose() {
    _accountCtrl.dispose();
    _seriCtrl.dispose();
    super.dispose();
  }

  String _pick(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null && v.toString().trim().isNotEmpty && v.toString() != 'null') {
        return v.toString().trim();
      }
    }
    return '';
  }

  String _itemId(Map<String, dynamic> m) =>
      _pick(m, ['id', 'file_id', 'ky_so_id', 'so_diem_id']);

  int _itemRole(Map<String, dynamic> m) =>
      (m['__dnt_role'] as num?)?.toInt() ?? 1;

  String _itemKey(Map<String, dynamic> m) => '${_itemRole(m)}_${_itemId(m)}';

  String _roleShortLabel(int role) {
    switch (role) {
      case 2:
        return 'GVCN';
      case 3:
        return 'BGH';
      default:
        return 'GVBM';
    }
  }

  Color _roleColor(int role) {
    switch (role) {
      case 2:
        return const Color(0xFFEA580C);
      case 3:
        return const Color(0xFF7C3AED);
      default:
        return const Color(0xFF0284C7);
    }
  }

  String _itemLopId(Map<String, dynamic> m) =>
      _pick(m, ['lop_hoc_id', 'lop_id', 'class_id']);

  bool _isItemReady(Map<String, dynamic> m) {
    if (_itemRole(m) != 2) return true;
    final st = _monPhuCache[_itemKey(m)];
    return st != null && st['readyForGvcn'] == true;
  }

  Future<void> _fetchSmartCaInfo({bool showFeedback = false}) async {
    final infoRes = await widget.onBridgeCall('MOBILE_SDTH_GET_SMARTCA_INFO', {});
    if (!mounted) return;
    if (infoRes['ok'] == true) {
      final acc = (infoRes['smartcaaccount'] ?? '').toString().trim();
      final ser = (infoRes['smartcaseri'] ?? '').toString().trim();
      if (acc.isNotEmpty && _accountCtrl.text.trim().isEmpty) {
        _accountCtrl.text = acc;
      }
      if (ser.isNotEmpty && _seriCtrl.text.trim().isEmpty) {
        _seriCtrl.text = ser;
      }
      final gv = (infoRes['giaoVienId'] ?? '').toString().trim();
      final nh = (infoRes['namHoc'] ?? '').toString().trim();
      if (gv.isNotEmpty) _giaoVienId = gv;
      if (nh.isNotEmpty) _namHoc = nh;
      setState(() {
        if (_accountCtrl.text.trim().isEmpty || _seriCtrl.text.trim().isEmpty) {
          _showSmartCaConfig = true;
        } else if (!showFeedback) {
          _showSmartCaConfig = false;
        }
      });
      if (showFeedback) {
        final okBoth = _accountCtrl.text.trim().isNotEmpty && _seriCtrl.text.trim().isNotEmpty;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              okBoth
                  ? 'Đã tự lấy tài khoản SmartCA: ${_accountCtrl.text.trim()}'
                  : 'vnEdu chưa trả về đủ tài khoản/Serial CTS SmartCA. Thầy vui lòng kiểm tra hoặc nhập tay.',
            ),
          ),
        );
      }
    } else if (showFeedback) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (infoRes['error'] ?? 'Chưa kết nối được phiên đăng nhập vnEdu.').toString(),
          ),
        ),
      );
    }
  }

  Future<void> _initAndLoad() async {
    await _fetchSmartCaInfo();
    await _loadList();
  }

  Future<void> _checkAllGvcnMonPhu(List<Map<String, dynamic>> list) async {
    for (final m in list) {
      if (!mounted || _trangThaiKy != 1) return;
      if (_itemRole(m) != 2) continue;
      final id = _itemId(m);
      final key = _itemKey(m);
      if (id.isEmpty) continue;
      final lopId = _itemLopId(m);
      setState(() => _monPhuLoadingIds.add(key));
      final res = await widget.onBridgeCall('MOBILE_SDTH_CHECK_MON_PHU', {
        'id': id,
        'lopHocId': lopId.isNotEmpty ? lopId : '0',
      });
      if (!mounted) return;
      setState(() {
        _monPhuLoadingIds.remove(key);
        if (res['ok'] == true) {
          _monPhuCache[key] = res;
        }
      });
    }
  }

  Future<void> _loadList() async {
    if (_loading) return;
    if (_accountCtrl.text.trim().isEmpty || _seriCtrl.text.trim().isEmpty) {
      await _fetchSmartCaInfo();
      if (!mounted) return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _selectedIds.clear();
      _monPhuCache.clear();
      _monPhuLoadingIds.clear();
    });

    final roles = _selectedRoles.toList()..sort();
    final responses = await Future.wait(
      roles.map(
        (role) => widget.onBridgeCall('MOBILE_SDTH_LIST', {
          'role': role,
          'trangThaiKy': _trangThaiKy,
          'hocKy': _hocKy,
          'giaoVienId': _giaoVienId,
          'objectType': '33',
          'capHoc': '2',
          'limit': '50',
        }),
      ),
    );
    if (!mounted) return;

    final combined = <Map<String, dynamic>>[];
    bool anyOk = false;
    String? firstError;
    String foundAcc = '';
    String foundSeri = '';
    String foundGv = '';
    String foundNh = '';

    for (int i = 0; i < roles.length; i++) {
      final role = roles[i];
      final res = responses[i];
      if (res['ok'] == true) {
        anyOk = true;
        final rawItems = res['items'];
        if (rawItems is List) {
          for (final e in rawItems.whereType<Map>()) {
            final row = Map<String, dynamic>.from(e);
            row['__dnt_role'] = role;
            combined.add(row);
          }
        }
        final a = (res['smartcaaccount'] ?? '').toString().trim();
        final s = (res['smartcaseri'] ?? '').toString().trim();
        final g = (res['giaoVienId'] ?? '').toString().trim();
        final n = (res['namHoc'] ?? '').toString().trim();
        if (foundAcc.isEmpty && a.isNotEmpty) foundAcc = a;
        if (foundSeri.isEmpty && s.isNotEmpty) foundSeri = s;
        if (foundGv.isEmpty && g.isNotEmpty) foundGv = g;
        if (foundNh.isEmpty && n.isNotEmpty) foundNh = n;
      } else {
        firstError ??= (res['error'] ?? '').toString();
      }
    }

    if (anyOk) {
      if (foundAcc.isNotEmpty && _accountCtrl.text.trim().isEmpty) {
        _accountCtrl.text = foundAcc;
      }
      if (foundSeri.isNotEmpty && _seriCtrl.text.trim().isEmpty) {
        _seriCtrl.text = foundSeri;
      }
      setState(() {
        _items = combined;
        _loading = false;
        if (_accountCtrl.text.trim().isNotEmpty && _seriCtrl.text.trim().isNotEmpty) {
          _showSmartCaConfig = false;
        }
        if (foundGv.isNotEmpty) _giaoVienId = foundGv;
        if (foundNh.isNotEmpty) _namHoc = foundNh;
      });
      if (_trangThaiKy == 1 && combined.any((e) => _itemRole(e) == 2)) {
        unawaited(_checkAllGvcnMonPhu(combined));
      }
    } else {
      setState(() {
        _loading = false;
        _items = [];
        _error = (firstError != null && firstError.isNotEmpty)
            ? firstError
            : 'Không tải được danh sách SĐB điện tử. Hãy đăng nhập vnEdu trước.';
      });
    }
  }

  void _showMonPhuDetailSheet(Map<String, dynamic> item, String key) {
    final st = _monPhuCache[key];
    final id = _itemId(item);
    final items = st?['items'] is List ? (st!['items'] as List) : const [];
    final docTitle = _pick(item, ['full_name', 'ten_file', 'ten_lop', 'lop']);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Kiểm tra GV môn phụ ký • ${docTitle.isNotEmpty ? docTitle : "#$id"}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Chưa có dữ liệu môn phụ cho lớp này.'),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (_, idx) {
                    final r = items[idx] is Map
                        ? Map<String, dynamic>.from(items[idx] as Map)
                        : <String, dynamic>{};
                    final mon = _pick(r, ['ten_mon_hoc', 'ten_mon', 'mon', 'subject']);
                    final gv = _pick(r, ['full_name', 'ten_gv', 'giao_vien', 'ho_ten', 'nguoi_ky']);
                    final rawStatus = r['status'];
                    final ttk = r['trang_thai_ky'] ?? r['trang_thai'] ?? rawStatus ?? r['da_ky'];
                    final ngayKy = _pick(r, ['ngay_ky', 'thoi_gian_ky', 'signed_at', 'updated_date']);
                    final ttkStr = (ttk ?? '').toString().toLowerCase();
                    final signed = r['__dnt_signed'] == true ||
                        rawStatus == 1 ||
                        rawStatus == '1' ||
                        rawStatus == true ||
                        ttk == 2 ||
                        ttk == '2' ||
                        ttk == true ||
                        r['da_ky'] == 1 ||
                        r['da_ky'] == '1' ||
                        r['da_ky'] == true ||
                        r['is_signed'] == true ||
                        ttkStr.contains('đã ký') ||
                        ttkStr.contains('da ky');
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        signed ? Icons.check_circle_rounded : Icons.schedule_rounded,
                        color: signed ? const Color(0xFF10B981) : const Color(0xFFF37021),
                      ),
                      title: Text(
                        mon.isNotEmpty ? mon : 'Môn #${idx + 1}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          if (gv.isNotEmpty) gv,
                          signed
                              ? 'Đã ký${ngayKy.isNotEmpty ? " ($ngayKy)" : ""}'
                              : 'Chưa ký',
                        ].join(' • '),
                      ),
                    );
                  },
                ),
              ),
            if (items.isNotEmpty && (st?['signedCount'] == 0 || st?['signedCount'] == null)) ...[
              const SizedBox(height: 8),
              Text(
                'Dữ liệu mẫu dòng 1: ${items.first}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: Colors.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _isCheckSigned(Map<String, dynamic> checkRes) {
    final data = checkRes['data'];
    if (data is Map) {
      final st = data['status'];
      final code = data['code'];
      final signed = data['signed'] ?? data['is_signed'];
      if (data['success'] == true &&
          (st == 1 || st == '1' || st == 'signed' || signed == true)) {
        return true;
      }
      if (code == 1 || code == '1') return true;
      final inner = data['data'];
      if (inner is Map) {
        final ist = inner['status'] ?? inner['trang_thai'];
        if (ist == 1 || ist == '1' || ist == 2 || ist == '2' || ist == 'signed') {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _startBatchSign() async {
    final acc = _accountCtrl.text.trim();
    final seri = _seriCtrl.text.trim();
    if (acc.isEmpty || seri.isEmpty) {
      setState(() => _showSmartCaConfig = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Vui lòng nhập Tài khoản SmartCA (CCCD) và Serial CTS.'),
        ),
      );
      return;
    }

    final selectedItems = _items
        .where((m) => _selectedIds.contains(_itemKey(m)) && _isItemReady(m))
        .toList();
    if (selectedItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa có hồ sơ nào đủ điều kiện ký số được chọn.'),
        ),
      );
      return;
    }

    final byRole = <int, List<Map<String, dynamic>>>{};
    for (final m in selectedItems) {
      final r = _itemRole(m);
      byRole.putIfAbsent(r, () => <Map<String, dynamic>>[]).add(m);
    }

    setState(() {
      _signing = true;
      _cancelRequested = false;
      _signError = null;
      _lastServerHint = '';
      _signDone = 0;
      _signTotal = selectedItems.length;
      _signProgressText = 'Đang lấy danh sách tệp ký số từ vnEdu...';
    });

    try {
      final hashedItems = <Map<String, dynamic>>[];
      final submittedByRole = <int, List<String>>{};
      int totalPlanned = 0;

      for (final entry in byRole.entries) {
        if (_cancelRequested || !mounted) break;
        final role = entry.key;
        final roleItems = entry.value;
        final roleIds = roleItems
            .map(_itemId)
            .where((id) => id.isNotEmpty)
            .map((e) => int.tryParse(e) ?? e)
            .toList();
        if (roleIds.isEmpty) continue;

        setState(() {
          _signProgressText =
              'Đang lấy danh sách tệp (${_roleShortLabel(role)})...';
        });

        final filesRes = await widget.onBridgeCall('MOBILE_SDTH_GET_FILES', {
          'listId': roleIds,
          'role': role,
          'objectType': '33',
        });
        if (!mounted || _cancelRequested) break;
        if (filesRes['ok'] != true) {
          final err = (filesRes['error'] ??
                  'Không lấy được tệp ký số (${_roleShortLabel(role)}).')
              .toString();
          setState(() {
            _signing = false;
            _signProgressText = '';
            _signError = err;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err)),
          );
          return;
        }

        final rawFiles = filesRes['files'];
        final files = <Map<String, dynamic>>[];
        if (rawFiles is List && rawFiles.isNotEmpty) {
          for (final f in rawFiles) {
            if (f is Map) files.add(Map<String, dynamic>.from(f));
          }
        } else {
          for (final m in roleItems) {
            final id = _itemId(m);
            files.add({
              'id': id,
              'version': _pick(m, ['version', 'ver']).isNotEmpty
                  ? _pick(m, ['version', 'ver'])
                  : '1',
              'itype': _pick(m, ['itype', 'file_type', 'type']).isNotEmpty
                  ? _pick(m, ['itype', 'file_type', 'type'])
                  : 'pdf',
              'nam_hoc': int.tryParse(_namHoc) ?? DateTime.now().year,
            });
          }
        }

        totalPlanned += files.length;
        if (mounted) {
          setState(() => _signTotal = totalPlanned);
        }

        for (int idx = 0; idx < files.length; idx++) {
          if (_cancelRequested || !mounted) break;
          final f = files[idx];
          final fid = _pick(f, ['id', 'file_id']);
          if (fid.isEmpty) continue;
          final ver = _pick(f, ['version', 'ver']);
          final itype = _pick(f, ['itype', 'file_type', 'type']);
          final namHocVal = int.tryParse(_pick(f, ['nam_hoc', 'year'])) ??
              int.tryParse(_namHoc) ??
              DateTime.now().year;

          setState(() {
            _signProgressText =
                '(${_roleShortLabel(role)} ${idx + 1}/${files.length}) Đang chuẩn bị dữ liệu ký...';
          });

          final hashRes = await widget.onBridgeCall('MOBILE_SDTH_HASH_FILE', {
            'role': role,
            'smartcaaccount': acc,
            'smartcaseri': seri,
            'dataKy': [
              {
                'id': fid,
                'version': ver.isNotEmpty ? ver : '1',
                'itype': itype.isNotEmpty ? itype : 'pdf',
                'nam_hoc': namHocVal,
              }
            ],
          });
          if (!mounted || _cancelRequested) break;

          if (hashRes['ok'] != true) {
            final err = (hashRes['error'] ??
                    'Lỗi tạo hash ký số (${_roleShortLabel(role)} • ID $fid)')
                .toString();
            setState(() => _signError = err);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(err)),
            );
            break;
          }
          final hashPayload = hashRes['data'];
          if (hashPayload is Map && hashPayload['data'] is List) {
            for (final item in (hashPayload['data'] as List)) {
              if (item is Map) {
                hashedItems.add(Map<String, dynamic>.from(item));
              }
            }
          }
          submittedByRole.putIfAbsent(role, () => <String>[]).add(fid);
        }
        if (_signError != null) break;
      }

      final signedIds = <dynamic>[];
      final files = hashedItems;
      if (hashedItems.isNotEmpty && _signError == null && !_cancelRequested && mounted) {
        setState(() {
          _signTotal = hashedItems.length;
          _signProgressText =
              'Đang gửi ${hashedItems.length} tệp sang VNPT SmartCA để duyệt ký...';
        });

        bool signFinished = false;
        bool smartCaOpened = false;
        final signFuture = widget.onBridgeCall('MOBILE_SDTH_SIGN_HASH', {
          'data': hashedItems,
          'smartcaaccount': acc,
          'smartcaseri': seri,
        }).whenComplete(() => signFinished = true);

        await Future.delayed(const Duration(milliseconds: 1800));
        if (mounted && !_cancelRequested && !signFinished) {
          smartCaOpened = true;
          setState(() {
            _signProgressText =
                'Đang mở VNPT SmartCA — thầy xác nhận ký ${hashedItems.length} tệp rồi quay lại nhé...';
          });
          final openedSmartCa =
              await BackgroundPermissionService.instance.openSmartCaApp();
          if (!openedSmartCa && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'Không tìm thấy app VNPT SmartCA trên máy — hãy mở thủ công để duyệt ký.'),
              ),
            );
          }
        }

        final signRes = await signFuture;
        if (!mounted || _cancelRequested) {
          // người dùng đã hủy
        } else if (signRes['ok'] != true) {
          final err = (signRes['error'] ?? 'Lỗi gửi ký số SmartCA.').toString();
          setState(() => _signError = err);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err)),
          );
        } else {
          if (!smartCaOpened) {
            await BackgroundPermissionService.instance.openSmartCaApp();
          }
          final rawHint = (signRes['rawText'] ?? '').toString().trim();
          setState(() {
            _lastServerHint = rawHint;
            _signProgressText =
                'SmartCA đã tiếp nhận — đang kiểm tra & cập nhật trạng thái...';
          });
          for (final entry in submittedByRole.entries) {
            final role = entry.key;
            final roleSigned = <dynamic>[];
            for (final fid in entry.value) {
              if (_cancelRequested || !mounted) break;
              await widget.onBridgeCall('MOBILE_SDTH_CHECK_FILE', {'id': fid});
              final parsed = int.tryParse(fid) ?? fid;
              roleSigned.add(parsed);
              signedIds.add(parsed);
              if (mounted) {
                setState(() => _signDone = signedIds.length);
              }
            }
            if (roleSigned.isNotEmpty && mounted) {
              await widget.onBridgeCall('MOBILE_SDTH_UPDATE_STATUS', {
                'listId': roleSigned,
                'check': '1',
                'role': role,
                'smartcaaccount': acc,
              });
            }
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _signing = false;
        _signProgressText = '';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            signedIds.isNotEmpty
                ? 'Đã ký số thành công ${signedIds.length}/${files.length} sổ!'
                : 'Chưa có sổ nào được xác nhận ký trên SmartCA.',
          ),
        ),
      );
      await _loadList();
    } catch (e) {
      if (mounted) {
        setState(() {
          _signing = false;
          _signProgressText = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi ký số SmartCA: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectableIds = _items
        .where((m) => _itemId(m).isNotEmpty && _isItemReady(m))
        .map(_itemKey)
        .toList();
    final allSelected = selectableIds.isNotEmpty &&
        selectableIds.every((id) => _selectedIds.contains(id));

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          color: cs.surface,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final r in [
                            (1, 'GV Bộ môn'),
                            (2, 'GV Chủ nhiệm'),
                            (3, 'Ban giám hiệu'),
                          ]) ...[
                            FilterChip(
                              selected: _selectedRoles.contains(r.$1),
                              label: Text(r.$2, style: const TextStyle(fontSize: 12.5)),
                              visualDensity: VisualDensity.compact,
                              onSelected: _signing
                                  ? null
                                  : (sel) {
                                      setState(() {
                                        if (sel) {
                                          _selectedRoles.add(r.$1);
                                        } else if (_selectedRoles.length > 1) {
                                          _selectedRoles.remove(r.$1);
                                        }
                                      });
                                      _loadList();
                                    },
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Builder(
                    builder: (_) {
                      final hasCreds = _accountCtrl.text.trim().isNotEmpty &&
                          _seriCtrl.text.trim().isNotEmpty;
                      return IconButton.filledTonal(
                        tooltip: hasCreds
                            ? 'Đã có tài khoản SmartCA'
                            : 'Chưa có tài khoản SmartCA',
                        style: IconButton.styleFrom(
                          backgroundColor: hasCreds
                              ? const Color(0xFF10B981).withValues(alpha: 0.18)
                              : Colors.grey.withValues(alpha: 0.18),
                          foregroundColor: hasCreds
                              ? const Color(0xFF10B981)
                              : Colors.grey,
                        ),
                        onPressed: () => setState(
                            () => _showSmartCaConfig = !_showSmartCaConfig),
                        icon: Icon(
                          _showSmartCaConfig
                              ? Icons.key_off_rounded
                              : Icons.vpn_key_rounded,
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: 'Tải lại danh sách',
                    onPressed: (_loading || _signing) ? null : _loadList,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      selected: _trangThaiKy == 1,
                      label: const Text('Chưa ký'),
                      onSelected: _signing
                          ? null
                          : (_) {
                              setState(() => _trangThaiKy = 1);
                              _loadList();
                            },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      selected: _trangThaiKy == 2,
                      label: const Text('Đã ký'),
                      onSelected: _signing
                          ? null
                          : (_) {
                              setState(() => _trangThaiKy = 2);
                              _loadList();
                            },
                    ),

                  ],
                ),
              ),
              if (_selectedRoles.contains(2) && _trangThaiKy == 1) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Quy tắc GVCN: Hệ thống tự kiểm tra các môn phụ, chỉ cho phép ký khi đủ 100% GV môn phụ đã ký.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? const Color(0xFFFDBA74)
                          : const Color(0xFFC2410C),
                    ),
                  ),
                ),
              ],
              if (_showSmartCaConfig) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    children: [
                      TextField(
                        controller: _accountCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Tài khoản SmartCA (CCCD)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _seriCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Serial CTS (SmartCA)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _signing ? null : () => _fetchSmartCaInfo(showFeedback: true),
                          icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                          label: const Text('Tự lấy từ vnEdu'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        if (_signError != null && _signError!.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.red.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: Colors.red, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _signError!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark ? const Color(0xFFFCA5A5) : Colors.red.shade800,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: () => setState(() => _signError = null),
                ),
              ],
            ),
          ),

        if (_signing)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF0C4A6E)
                  : const Color(0xFFE0F2FE),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _signProgressText,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          BackgroundPermissionService.instance.openSmartCaApp(),
                      child: const Text('Mở SmartCA'),
                    ),
                    TextButton(
                      onPressed: () =>
                          setState(() => _cancelRequested = true),
                      child: const Text('Dừng'),
                    ),
                  ],
                ),
                if (_lastServerHint.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Phản hồi vnEdu: $_lastServerHint',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark ? Colors.white70 : const Color(0xFF334155),
                    ),
                  ),
                ],
                if (_signTotal > 0) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: _signDone / _signTotal,
                    minHeight: 5,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ],
              ],
            ),
          ),

        if (!_loading && _items.isNotEmpty && _trangThaiKy == 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(
              children: [
                Checkbox(
                  value: allSelected,
                  onChanged: (_signing || selectableIds.isEmpty)
                      ? null
                      : (v) {
                          setState(() {
                            if (v == true) {
                              _selectedIds.addAll(selectableIds);
                            } else {
                              _selectedIds.clear();
                            }
                          });
                        },
                ),
                Text(
                  'Chọn tất cả đủ điều kiện (${_selectedIds.length}/${selectableIds.length})',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),

        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: cs.onSurfaceVariant),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: widget.onOpenVnEduWeb,
                              icon: const Icon(Icons.language_rounded),
                              label: const Text('Mở tab vnEdu'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _items.isEmpty
                      ? Center(
                          child: Text(
                            _trangThaiKy == 1
                                ? 'Không có hồ sơ nào chưa ký.'
                                : 'Không có hồ sơ nào đã ký.',
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                          itemCount: _items.length,
                          itemBuilder: (ctx, i) {
                            final m = _items[i];
                            final id = _itemId(m);
                            final role = _itemRole(m);
                            final key = _itemKey(m);
                            final lop = _pick(m, ['ten_lop', 'lop', 'class_name']);
                            final mon = _pick(m, ['ten_mon', 'mon', 'ten_mon_hoc', 'subject']);
                            final title = _pick(m, ['full_name', 'ten_file', 'tieu_de', 'ten', 'name']);
                            final tuanKy = _pick(m, ['hoc_ky', 'tuan']);
                            final soMonKy = _pick(m, ['so_mon_ky']);
                            final gvcnName = _pick(m, ['gvcn_name']);
                            final isWaitingConfirm = (m['wait_confirm']?.toString() ?? '') == '1';
                            final selected = _selectedIds.contains(key);
                            final checkingMonPhu = _monPhuLoadingIds.contains(key);
                            final monPhuInfo = _monPhuCache[key];
                            final gvcnReady = _isItemReady(m);
                            final canSelect = !_signing &&
                                _trangThaiKy == 1 &&
                                id.isNotEmpty &&
                                gvcnReady;

                            String monPhuText = '';
                            Color monPhuColor = cs.onSurfaceVariant;
                            if (role == 2 && _trangThaiKy == 1) {
                              if (checkingMonPhu) {
                                monPhuText = 'Đang kiểm tra GV môn phụ...';
                              } else if (monPhuInfo != null) {
                                final total = (monPhuInfo['total'] as num?)?.toInt() ?? 0;
                                final signedCnt = (monPhuInfo['signedCount'] as num?)?.toInt() ?? 0;
                                final missingTeachers = monPhuInfo['unsignedTeachers'] is List &&
                                        (monPhuInfo['unsignedTeachers'] as List).isNotEmpty
                                    ? (monPhuInfo['unsignedTeachers'] as List).join(', ')
                                    : (monPhuInfo['unsignedSubjects'] is List
                                        ? (monPhuInfo['unsignedSubjects'] as List).join(', ')
                                        : '');
                                if (gvcnReady) {
                                  monPhuText = '✅ Đủ GV bộ môn đã ký ($signedCnt/$total)';
                                  monPhuColor = const Color(0xFF059669);
                                } else {
                                  monPhuText = total == 0
                                      ? '⏳ Chưa có dữ liệu GV bộ môn'
                                      : '⏳ GV chưa ký ($signedCnt/$total)${missingTeachers.isNotEmpty ? ": $missingTeachers" : ""}';
                                  monPhuColor = const Color(0xFFEA580C);
                                }
                              }
                            }

                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: (role == 2 && _trangThaiKy == 1 && monPhuInfo != null)
                                    ? () => _showMonPhuDetailSheet(m, key)
                                    : null,
                                child: CheckboxListTile(
                                  value: selected,
                                  onChanged: canSelect
                                      ? (v) {
                                          setState(() {
                                            if (v == true) {
                                              _selectedIds.add(id);
                                            } else {
                                              _selectedIds.remove(id);
                                            }
                                          });
                                        }
                                      : null,
                                  title: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        margin: const EdgeInsets.only(right: 6),
                                        decoration: BoxDecoration(
                                          color: _roleColor(role).withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          _roleShortLabel(role),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: _roleColor(role),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          title.isNotEmpty
                                              ? title
                                              : [
                                                  if (lop.isNotEmpty) 'Lớp $lop',
                                                  if (mon.isNotEmpty) mon,
                                                  if (lop.isEmpty && mon.isEmpty) 'Hồ sơ #$id',
                                                ].join(' • '),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        [
                                          if (tuanKy.isNotEmpty && tuanKy != '0')
                                            'Tuần $tuanKy',
                                          if (soMonKy.isNotEmpty)
                                            'GV đã ký: $soMonKy',
                                          if (gvcnName.isNotEmpty)
                                            'GVCN: $gvcnName',
                                        ].join(' • '),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      if (isWaitingConfirm)
                                        const Padding(
                                          padding: EdgeInsets.only(top: 2),
                                          child: Text(
                                            '⏳ Đang chờ duyệt SmartCA (vnEdu khóa 6 phút)',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFFDC2626),
                                            ),
                                          ),
                                        ),
                                      if (monPhuText.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 3),
                                          child: Text(
                                            monPhuText,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: monPhuColor,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
        ),

        if (_trangThaiKy == 1 && _selectedIds.isNotEmpty && !_signing)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _startBatchSign,
                  icon: const Icon(Icons.verified_rounded),
                  label: Text(
                    'Ký số SmartCA (${_selectedIds.length} hồ sơ)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
