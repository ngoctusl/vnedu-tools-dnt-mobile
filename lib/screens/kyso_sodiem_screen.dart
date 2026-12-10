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

  int _role = 1; // 1 = GVBM, 2 = GVCN
  int _trangThaiKy = 1; // 1 = Chưa ký, 2 = Đã ký
  int _hocKy = 0; // 0 = Cả năm, 1 = HK1, 2 = HK2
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

  String _itemLopId(Map<String, dynamic> m) =>
      _pick(m, ['lop_hoc_id', 'lop_id', 'class_id']);

  bool _isGvcnReady(String id) {
    if (_role != 2) return true;
    final st = _monPhuCache[id];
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
      if (!mounted || _role != 2 || _trangThaiKy != 1) return;
      final id = _itemId(m);
      if (id.isEmpty) continue;
      final lopId = _itemLopId(m);
      setState(() => _monPhuLoadingIds.add(id));
      final res = await widget.onBridgeCall('MOBILE_SDTH_CHECK_MON_PHU', {
        'id': id,
        'lopHocId': lopId.isNotEmpty ? lopId : '0',
      });
      if (!mounted) return;
      setState(() {
        _monPhuLoadingIds.remove(id);
        if (res['ok'] == true) {
          _monPhuCache[id] = res;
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
    final res = await widget.onBridgeCall('MOBILE_SDTH_LIST', {
      'role': _role,
      'trangThaiKy': _trangThaiKy,
      'hocKy': _hocKy,
      'giaoVienId': _giaoVienId,
      'objectType': '33',
      'capHoc': '2',
      'limit': '50',
    });
    if (!mounted) return;
    if (res['ok'] == true) {
      final rawItems = res['items'];
      final list = rawItems is List
          ? rawItems
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _items = list;
        _loading = false;
        if ((res['giaoVienId'] ?? '').toString().trim().isNotEmpty) {
          _giaoVienId = res['giaoVienId'].toString().trim();
        }
        if ((res['namHoc'] ?? '').toString().trim().isNotEmpty) {
          _namHoc = res['namHoc'].toString().trim();
        }
      });
      if (_role == 2 && _trangThaiKy == 1 && list.isNotEmpty) {
        unawaited(_checkAllGvcnMonPhu(list));
      }
    } else {
      setState(() {
        _loading = false;
        _items = [];
        _error = (res['error'] ??
                'Không tải được danh sách Sổ điểm / SĐB điện tử. Hãy đăng nhập vnEdu trước.')
            .toString();
      });
    }
  }

  void _showMonPhuDetailSheet(Map<String, dynamic> item, String id) {
    final st = _monPhuCache[id];
    final items = st?['items'] is List ? (st!['items'] as List) : const [];
    final lop = _pick(item, ['ten_lop', 'lop', 'class_name']);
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
              'Kiểm tra GV môn phụ ký • ${lop.isNotEmpty ? "Lớp $lop" : "#$id"}',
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
                    final mon = _pick(r, ['ten_mon', 'ten_mon_hoc', 'mon', 'subject']);
                    final gv = _pick(r, ['ten_gv', 'giao_vien', 'ho_ten', 'nguoi_ky']);
                    final ttk = r['trang_thai_ky'] ?? r['trang_thai'] ?? r['status'] ?? r['da_ky'];
                    final ngayKy = _pick(r, ['ngay_ky', 'thoi_gian_ky', 'signed_at']);
                    final ttkStr = (ttk ?? '').toString().toLowerCase();
                    final signed = r['__dnt_signed'] == true ||
                        ttk == 2 ||
                        ttk == '2' ||
                        ttk == true ||
                        r['da_ky'] == 1 ||
                        r['da_ky'] == '1' ||
                        r['da_ky'] == true ||
                        r['is_signed'] == true ||
                        ttkStr.contains('đã ký') ||
                        ttkStr.contains('da ky') ||
                        (ngayKy.isNotEmpty && ttk != 1 && ttk != '1');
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

    final validIds = _selectedIds.where((id) => _isGvcnReady(id)).toList();
    if (validIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('File GVCN cần đủ giáo viên môn phụ ký trước mới được ký.'),
        ),
      );
      return;
    }

    final listIds = validIds.map((e) => int.tryParse(e) ?? e).toList();
    setState(() {
      _signing = true;
      _cancelRequested = false;
      _signError = null;
      _lastServerHint = '';
      _signDone = 0;
      _signTotal = listIds.length;
      _signProgressText = 'Đang lấy danh sách tệp ký số từ vnEdu...';
    });

    try {
      final filesRes = await widget.onBridgeCall('MOBILE_SDTH_GET_FILES', {
        'listId': listIds,
        'role': _role,
        'objectType': '33',
      });
      if (!mounted) return;
      if (filesRes['ok'] != true) {
        setState(() {
          _signing = false;
          _signProgressText = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              (filesRes['error'] ?? 'Không lấy được tệp ký số SmartCA.').toString(),
            ),
          ),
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
        for (final id in validIds) {
          final match = _items.firstWhere(
            (it) => _itemId(it) == id,
            orElse: () => {'id': id},
          );
          files.add({
            'id': id,
            'version': _pick(match, ['version', 'ver']).isNotEmpty
                ? _pick(match, ['version', 'ver'])
                : '1',
            'itype': _pick(match, ['itype', 'type']).isNotEmpty
                ? _pick(match, ['itype', 'type'])
                : 'pdf',
            'nam_hoc': int.tryParse(_namHoc) ?? DateTime.now().year,
          });
        }
      }

      if (mounted) {
        setState(() => _signTotal = files.length);
      }

      final signedIds = <dynamic>[];
      for (int idx = 0; idx < files.length; idx++) {
        if (_cancelRequested || !mounted) break;
        final f = files[idx];
        final fid = _pick(f, ['id', 'file_id']);
        if (fid.isEmpty) continue;
        final ver = _pick(f, ['version', 'ver']);
        final itype = _pick(f, ['itype', 'type']);
        final namHocVal = int.tryParse(_pick(f, ['nam_hoc', 'year'])) ??
            int.tryParse(_namHoc) ??
            DateTime.now().year;

        setState(() {
          _signProgressText =
              '(${idx + 1}/${files.length}) Đang gửi yêu cầu ký số tới VNPT SmartCA...';
        });

        final hashRes = await widget.onBridgeCall('MOBILE_SDTH_HASH_FILE', {
          'role': _role,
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
          final err = (hashRes['error'] ?? 'Lỗi gửi lệnh ký SmartCA (ID $fid)').toString();
          setState(() => _signError = err);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err)),
          );
          break;
        }

        final rawHint = (hashRes['rawText'] ?? '').toString().trim();
        setState(() {
          _lastServerHint = rawHint;
          _signProgressText =
              '(${idx + 1}/${files.length}) Đang mở VNPT SmartCA để xác nhận ký...';
        });
        final openedSmartCa =
            await BackgroundPermissionService.instance.openSmartCaApp();
        if (!openedSmartCa && idx == 0 && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  'Không tìm thấy app VNPT SmartCA trên máy — hãy mở thủ công để duyệt ký.'),
            ),
          );
        }

        bool fileSigned = false;
        for (int poll = 0; poll < 36; poll++) {
          if (_cancelRequested || !mounted) break;
          await Future.delayed(const Duration(milliseconds: 2500));
          if (_cancelRequested || !mounted) break;
          final chk = await widget.onBridgeCall('MOBILE_SDTH_CHECK_FILE', {
            'id': fid,
          });
          if (_isCheckSigned(chk)) {
            fileSigned = true;
            break;
          }
        }

        if (fileSigned) {
          signedIds.add(int.tryParse(fid) ?? fid);
          if (mounted) {
            setState(() => _signDone = signedIds.length);
          }
        }
      }

      if (signedIds.isNotEmpty && mounted) {
        setState(() {
          _signProgressText =
              'Đang cập nhật trạng thái ${signedIds.length} sổ đã ký lên vnEdu...';
        });
        await widget.onBridgeCall('MOBILE_SDTH_UPDATE_STATUS', {
          'listId': signedIds,
          'check': '1',
          'role': _role,
          'smartcaaccount': acc,
        });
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
        .map(_itemId)
        .where((id) => id.isNotEmpty && _isGvcnReady(id))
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
                    child: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 1, label: Text('GV Bộ môn')),
                        ButtonSegment(value: 2, label: Text('GV Chủ nhiệm')),
                      ],
                      selected: {_role},
                      onSelectionChanged: _signing
                          ? null
                          : (s) {
                              setState(() => _role = s.first);
                              _loadList();
                            },
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Cấu hình SmartCA',
                    onPressed: () => setState(
                        () => _showSmartCaConfig = !_showSmartCaConfig),
                    icon: Icon(
                      _showSmartCaConfig
                          ? Icons.key_off_rounded
                          : Icons.vpn_key_rounded,
                    ),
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
                    const SizedBox(width: 10),
                    ChoiceChip(
                      selected: _hocKy == 0,
                      label: const Text('Cả năm'),
                      onSelected: _signing
                          ? null
                          : (_) {
                              setState(() => _hocKy = 0);
                              _loadList();
                            },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      selected: _hocKy == 1,
                      label: const Text('HK1'),
                      onSelected: _signing
                          ? null
                          : (_) {
                              setState(() => _hocKy = 1);
                              _loadList();
                            },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      selected: _hocKy == 2,
                      label: const Text('HK2'),
                      onSelected: _signing
                          ? null
                          : (_) {
                              setState(() => _hocKy = 2);
                              _loadList();
                            },
                    ),
                  ],
                ),
              ),
              if (_role == 2 && _trangThaiKy == 1) ...[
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
                        decoration: const InputDecoration(
                          labelText: 'Tài khoản SmartCA (CCCD)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _seriCtrl,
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
                            final lop = _pick(m, ['ten_lop', 'lop', 'class_name']);
                            final mon = _pick(m, ['ten_mon', 'mon', 'ten_mon_hoc', 'subject']);
                            final title = _pick(m, ['ten_file', 'tieu_de', 'ten', 'name']);
                            final ver = _pick(m, ['version', 'ver']);
                            final selected = _selectedIds.contains(id);
                            final checkingMonPhu = _monPhuLoadingIds.contains(id);
                            final monPhuInfo = _monPhuCache[id];
                            final gvcnReady = _isGvcnReady(id);
                            final canSelect = !_signing &&
                                _trangThaiKy == 1 &&
                                id.isNotEmpty &&
                                gvcnReady;

                            String monPhuText = '';
                            Color monPhuColor = cs.onSurfaceVariant;
                            if (_role == 2 && _trangThaiKy == 1) {
                              if (checkingMonPhu) {
                                monPhuText = 'Đang kiểm tra GV môn phụ...';
                              } else if (monPhuInfo != null) {
                                final total = (monPhuInfo['total'] as num?)?.toInt() ?? 0;
                                final signedCnt = (monPhuInfo['signedCount'] as num?)?.toInt() ?? 0;
                                final missing = monPhuInfo['unsignedSubjects'] is List
                                    ? (monPhuInfo['unsignedSubjects'] as List).join(', ')
                                    : '';
                                if (gvcnReady) {
                                  monPhuText = '✅ Đủ GV môn phụ đã ký ($signedCnt/$total)';
                                  monPhuColor = const Color(0xFF059669);
                                } else {
                                  monPhuText = total == 0
                                      ? '⏳ Chưa có dữ liệu môn phụ'
                                      : '⏳ Thiếu GV môn phụ ($signedCnt/$total)${missing.isNotEmpty ? ": $missing" : ""}';
                                  monPhuColor = const Color(0xFFEA580C);
                                }
                              }
                            }

                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: (_role == 2 && _trangThaiKy == 1 && monPhuInfo != null)
                                    ? () => _showMonPhuDetailSheet(m, id)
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
                                  title: Text(
                                    [
                                      if (lop.isNotEmpty) 'Lớp $lop',
                                      if (mon.isNotEmpty) mon,
                                      if (lop.isEmpty && mon.isEmpty)
                                        (title.isNotEmpty ? title : 'Hồ sơ #$id'),
                                    ].join(' • '),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (title.isNotEmpty && (lop.isNotEmpty || mon.isNotEmpty))
                                        Text(title, style: const TextStyle(fontSize: 12)),
                                      Text(
                                        'ID: $id${ver.isNotEmpty ? " • v$ver" : ""}',
                                        style: const TextStyle(fontSize: 12),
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
