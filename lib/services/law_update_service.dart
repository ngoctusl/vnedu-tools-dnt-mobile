import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'auto_activity_log_service.dart';
import 'background_bridge_service.dart';

class AppliedLawConfig {
  final int baseSalary;
  final String salaryDecree;
  final String overtimeLaw;
  final int ratePct;
  final int maxCapPeriods;
  final String quotaLaw;
  final int quotaTh;
  final int quotaThcs;
  final int quotaThpt;
  final String seniorityLaw;
  final int updatedAtMs;

  const AppliedLawConfig({
    this.baseSalary = 2530000,
    this.salaryDecree = 'NĐ 161/2026/NĐ-CP',
    this.overtimeLaw = 'TT 21/2025/TT-BGDĐT',
    this.ratePct = 150,
    this.maxCapPeriods = 200,
    this.quotaLaw = 'TT 99/2026/TT-BGDĐT',
    this.quotaTh = 24,
    this.quotaThcs = 20,
    this.quotaThpt = 18,
    this.seniorityLaw = 'NĐ 77/2021/NĐ-CP',
    this.updatedAtMs = 0,
  });

  Map<String, dynamic> toMap() => {
        'baseSalary': baseSalary,
        'salaryDecree': salaryDecree,
        'overtimeLaw': overtimeLaw,
        'ratePct': ratePct,
        'maxCapPeriods': maxCapPeriods,
        'quotaLaw': quotaLaw,
        'quotaTh': quotaTh,
        'quotaThcs': quotaThcs,
        'quotaThpt': quotaThpt,
        'seniorityLaw': seniorityLaw,
        'updatedAtMs': updatedAtMs,
      };

  factory AppliedLawConfig.fromMap(Map<String, dynamic> m) {
    int toI(dynamic v, int def) =>
        (v is num) ? v.toInt() : (int.tryParse((v ?? '').toString()) ?? def);
    String toS(dynamic v, String def) {
      final s = (v ?? '').toString().trim();
      return s.isEmpty ? def : s;
    }

    return AppliedLawConfig(
      baseSalary: toI(m['baseSalary'], 2530000),
      salaryDecree: toS(m['salaryDecree'], 'NĐ 161/2026/NĐ-CP'),
      overtimeLaw: toS(m['overtimeLaw'], 'TT 21/2025/TT-BGDĐT'),
      ratePct: toI(m['ratePct'], 150),
      maxCapPeriods: toI(m['maxCapPeriods'], 200),
      quotaLaw: toS(m['quotaLaw'], 'TT 99/2026/TT-BGDĐT'),
      quotaTh: toI(m['quotaTh'], 24),
      quotaThcs: toI(m['quotaThcs'], 20),
      quotaThpt: toI(m['quotaThpt'], 18),
      seniorityLaw: toS(m['seniorityLaw'], 'NĐ 77/2021/NĐ-CP'),
      updatedAtMs: toI(m['updatedAtMs'], 0),
    );
  }
}

class PendingLawUpdate {
  final String fingerprint;
  final AppliedLawConfig proposed;
  final List<String> changeSummaries;
  final List<String> newsHeadlines;
  final String sourceLabel;
  final int detectedAtMs;

  const PendingLawUpdate({
    required this.fingerprint,
    required this.proposed,
    required this.changeSummaries,
    required this.newsHeadlines,
    required this.sourceLabel,
    required this.detectedAtMs,
  });

  Map<String, dynamic> toMap() => {
        'fingerprint': fingerprint,
        'proposed': proposed.toMap(),
        'changeSummaries': changeSummaries,
        'newsHeadlines': newsHeadlines,
        'sourceLabel': sourceLabel,
        'detectedAtMs': detectedAtMs,
      };

  factory PendingLawUpdate.fromMap(Map<String, dynamic> m) {
    final p = m['proposed'] is Map
        ? AppliedLawConfig.fromMap(Map<String, dynamic>.from(m['proposed'] as Map))
        : const AppliedLawConfig();
    final changes = (m['changeSummaries'] is List)
        ? (m['changeSummaries'] as List).map((e) => e.toString()).toList()
        : <String>[];
    final news = (m['newsHeadlines'] is List)
        ? (m['newsHeadlines'] as List).map((e) => e.toString()).toList()
        : <String>[];
    return PendingLawUpdate(
      fingerprint: (m['fingerprint'] ?? '').toString(),
      proposed: p,
      changeSummaries: changes,
      newsHeadlines: news,
      sourceLabel: (m['sourceLabel'] ?? '').toString(),
      detectedAtMs: (m['detectedAtMs'] is num) ? (m['detectedAtMs'] as num).toInt() : 0,
    );
  }
}

class LawCheckResult {
  final bool ok;
  final bool hasUpdate;
  final PendingLawUpdate? pending;
  final AppliedLawConfig applied;
  final String message;

  const LawCheckResult({
    required this.ok,
    required this.hasUpdate,
    required this.pending,
    required this.applied,
    required this.message,
  });
}

class LawUpdateService {
  static const String _kAppliedKey = 'applied_law_config_v1';
  static const String _kPendingKey = 'pending_law_update_v1';
  static const String _kLastCheckKey = 'last_law_check_ms_v1';
  static const String _kDismissedFpKey = 'dismissed_law_fp_v1';
  static const int _kAutoCheckIntervalMs = 72 * 60 * 60 * 1000; // 3 ngày kiểm tra 1 lần

  static const String _kRemoteRulesUrl =
      'https://raw.githubusercontent.com/ngoctusl/plugin-Vnedu-Tools/main/law_rules.json';

  static AppliedLawConfig _cachedApplied = const AppliedLawConfig();
  static AppliedLawConfig get currentApplied => _cachedApplied;

  static int quotaForLevel(String level) {
    switch (level) {
      case 'th':
        return _cachedApplied.quotaTh;
      case 'thpt':
        return _cachedApplied.quotaThpt;
      default:
        return _cachedApplied.quotaThcs;
    }
  }

  static Future<AppliedLawConfig> loadApplied() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kAppliedKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _cachedApplied = AppliedLawConfig.fromMap(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {}
    return _cachedApplied;
  }

  static Future<PendingLawUpdate?> loadPending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kPendingKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return PendingLawUpdate.fromMap(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<int> getLastCheckMs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_kLastCheckKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static String _fmtMoney(int v) {
    return v.toString().replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        );
  }

  /// Kiểm tra định kỳ (mỗi 3 ngày 1 lần) hoặc kiểm tra ngay khi người dùng bấm nút.
  static Future<LawCheckResult> checkForUpdates({bool force = false}) async {
    final applied = await loadApplied();
    final existingPending = await loadPending();
    final prefs = await SharedPreferences.getInstance();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lastCheckMs = prefs.getInt(_kLastCheckKey) ?? 0;

    if (!force && nowMs - lastCheckMs < _kAutoCheckIntervalMs) {
      return LawCheckResult(
        ok: true,
        hasUpdate: existingPending != null,
        pending: existingPending,
        applied: applied,
        message: existingPending != null
            ? 'Có quy định luật mới đang chờ áp dụng.'
            : 'Đã kiểm tra luật gần đây.',
      );
    }

    int nextBase = applied.baseSalary;
    String nextDecree = applied.salaryDecree;
    String nextOvertimeLaw = applied.overtimeLaw;
    int nextRatePct = applied.ratePct;
    int nextMaxCap = applied.maxCapPeriods;
    String nextQuotaLaw = applied.quotaLaw;
    int nextQTh = applied.quotaTh;
    int nextQThcs = applied.quotaThcs;
    int nextQThpt = applied.quotaThpt;
    String nextSeniorityLaw = applied.seniorityLaw;

    final sources = <String>[];
    final headlines = <String>[];

    // 1. Nguồn JSON cấu trúc (nếu có trên repo plugin-Vnedu-Tools)
    try {
      final resp = await http
          .get(Uri.parse(_kRemoteRulesUrl))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200 && resp.body.trim().startsWith('{')) {
        final data = jsonDecode(resp.body);
        if (data is Map) {
          final b = (data['baseSalary'] is num) ? (data['baseSalary'] as num).toInt() : 0;
          if (b >= 2530000 && b <= 20000000) nextBase = b;
          if ((data['salaryDecree'] ?? '').toString().trim().isNotEmpty) {
            nextDecree = data['salaryDecree'].toString().trim();
          }
          if ((data['overtimeLaw'] ?? '').toString().trim().isNotEmpty) {
            nextOvertimeLaw = data['overtimeLaw'].toString().trim();
          }
          if (data['ratePct'] is num && (data['ratePct'] as num) >= 100) {
            nextRatePct = (data['ratePct'] as num).toInt();
          }
          if (data['maxCapPeriods'] is num && (data['maxCapPeriods'] as num) >= 100) {
            nextMaxCap = (data['maxCapPeriods'] as num).toInt();
          }
          if ((data['quotaLaw'] ?? '').toString().trim().isNotEmpty) {
            nextQuotaLaw = data['quotaLaw'].toString().trim();
          }
          if (data['quotas'] is Map) {
            final q = data['quotas'] as Map;
            if (q['th'] is num) nextQTh = (q['th'] as num).toInt();
            if (q['thcs'] is num) nextQThcs = (q['thcs'] as num).toInt();
            if (q['thpt'] is num) nextQThpt = (q['thpt'] as num).toInt();
          }
          if ((data['seniorityLaw'] ?? '').toString().trim().isNotEmpty) {
            nextSeniorityLaw = data['seniorityLaw'].toString().trim();
          }
          sources.add('Kho chuẩn DNT');
        }
      }
    } catch (_) {}

    // 2. Wikipedia VI: kiểm tra mức Lương cơ sở & Nghị định mới nhất
    try {
      final wikiUrl = Uri.parse(
        'https://vi.wikipedia.org/w/api.php?action=query&prop=extracts&explaintext=1&titles=L%C6%B0%C6%A1ng_c%C6%A1_s%E1%BB%9F&format=json&origin=*',
      );
      final resp = await http.get(wikiUrl).timeout(const Duration(seconds: 7));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final pages = (data['query']?['pages'] as Map?) ?? {};
        final text =
            pages.values.map((p) => (p?['extract'] ?? '').toString()).join('\n');
        final reFull = RegExp(
          r'(\d[.,]\d{3}[.,]\d{3})\s*(?:đồng|vnđ|vnd)',
          caseSensitive: false,
        );
        for (final m in reFull.allMatches(text)) {
          final numVal =
              int.tryParse((m.group(1) ?? '').replaceAll(RegExp(r'[.,]'), '')) ?? 0;
          if (numVal > nextBase &&
              numVal <= 15000000 &&
              numVal % 10000 == 0) {
            nextBase = numVal;
          }
        }
        final reDecree = RegExp(
          r'(\d{1,3}/20(?:2[7-9]|3\d)/NĐ-CP)',
          caseSensitive: false,
        );
        final decMatches = reDecree.allMatches(text).toList();
        if (decMatches.isNotEmpty) {
          nextDecree = 'NĐ ${decMatches.last.group(1)}';
        }
        sources.add('Wikipedia VI');
      }
    } catch (_) {}

    // 3. Báo Chính phủ RSS: quét thông tư / nghị định mới về giáo viên, định mức, thừa giờ, lương cơ sở
    final rssFeeds = [
      'https://baochinhphu.vn/rss/chinh-sach-va-cuoc-song.rss',
      'https://xaydungchinhsach.chinhphu.vn/rss/home.rss',
    ];
    for (final feedUrl in rssFeeds) {
      try {
        final resp = await http
            .get(Uri.parse(feedUrl))
            .timeout(const Duration(seconds: 7));
        if (resp.statusCode != 200 || resp.body.isEmpty) continue;
        final body = resp.body;
        final itemMatches = RegExp(
          r'<item>[\s\S]*?<title>(?:<!\[CDATA\[)?([\s\S]*?)(?:\]\]>)?</title>[\s\S]*?</item>',
          caseSensitive: false,
        ).allMatches(body);

        for (final im in itemMatches) {
          final title = (im.group(1) ?? '')
              .replaceAll(RegExp(r'<[^>]+>'), '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final low = title.toLowerCase();
          final isEduSalaryTopic = (low.contains('giáo viên') ||
                  low.contains('nhà giáo') ||
                  low.contains('lương cơ sở')) &&
              (low.contains('định mức') ||
                  low.contains('thừa giờ') ||
                  low.contains('dạy thêm giờ') ||
                  low.contains('lương cơ sở') ||
                  low.contains('phụ cấp') ||
                  low.contains('chế độ làm việc'));
          if (!isEduSalaryTopic) continue;

          final mTt = RegExp(r'(\d{1,3}/20(?:2[7-9]|3\d)/TT-BGDĐT)', caseSensitive: false)
              .firstMatch(title);
          if (mTt != null) {
            final code = 'TT ${mTt.group(1)}';
            if (low.contains('dạy thêm giờ') || low.contains('thừa giờ')) {
              nextOvertimeLaw = code;
            } else if (low.contains('định mức') || low.contains('chế độ làm việc')) {
              nextQuotaLaw = code;
            }
          }
          final mNd = RegExp(r'(\d{1,3}/20(?:2[7-9]|3\d)/NĐ-CP)', caseSensitive: false)
              .firstMatch(title);
          if (mNd != null && low.contains('lương cơ sở')) {
            nextDecree = 'NĐ ${mNd.group(1)}';
          }
          if (mTt != null || mNd != null) {
            if (!headlines.contains(title) && headlines.length < 3) {
              headlines.add(title);
            }
          }
        }
        if (!sources.contains('Báo Chính phủ')) sources.add('Báo Chính phủ');
      } catch (_) {}
    }

    await prefs.setInt(_kLastCheckKey, nowMs);

    final changes = <String>[];
    if (nextBase != applied.baseSalary) {
      changes.add('Lương cơ sở: ${_fmtMoney(applied.baseSalary)} đ → ${_fmtMoney(nextBase)} đ');
    }
    if (nextDecree != applied.salaryDecree) {
      changes.add('Nghị định lương: ${applied.salaryDecree} → $nextDecree');
    }
    if (nextQuotaLaw != applied.quotaLaw ||
        nextQTh != applied.quotaTh ||
        nextQThcs != applied.quotaThcs ||
        nextQThpt != applied.quotaThpt) {
      changes.add(
        'Định mức tiết dạy ($nextQuotaLaw): TH ${nextQTh}t • THCS ${nextQThcs}t • THPT ${nextQThpt}t',
      );
    }
    if (nextOvertimeLaw != applied.overtimeLaw ||
        nextRatePct != applied.ratePct ||
        nextMaxCap != applied.maxCapPeriods) {
      changes.add(
        'Thừa giờ ($nextOvertimeLaw): $nextRatePct%, trần ${nextMaxCap}t/năm',
      );
    }
    if (nextSeniorityLaw != applied.seniorityLaw) {
      changes.add('Thâm niên nhà giáo: ${applied.seniorityLaw} → $nextSeniorityLaw');
    }

    if (changes.isEmpty && headlines.isEmpty) {
      return LawCheckResult(
        ok: true,
        hasUpdate: false,
        pending: null,
        applied: applied,
        message: sources.isNotEmpty
            ? 'Luật đã ở bản mới nhất (${applied.quotaLaw} • ${applied.salaryDecree} • ${applied.overtimeLaw}).'
            : 'Không thể kết nối nguồn kiểm tra luật lúc này.',
      );
    }

    final proposed = AppliedLawConfig(
      baseSalary: nextBase,
      salaryDecree: nextDecree,
      overtimeLaw: nextOvertimeLaw,
      ratePct: nextRatePct,
      maxCapPeriods: nextMaxCap,
      quotaLaw: nextQuotaLaw,
      quotaTh: nextQTh,
      quotaThcs: nextQThcs,
      quotaThpt: nextQThpt,
      seniorityLaw: nextSeniorityLaw,
      updatedAtMs: nowMs,
    );

    final fp =
        '$nextBase|$nextDecree|$nextQuotaLaw|$nextQTh|$nextQThcs|$nextQThpt|$nextOvertimeLaw|$nextRatePct|$nextMaxCap|${headlines.join(";")}';
    final dismissedFp = prefs.getString(_kDismissedFpKey) ?? '';
    if (!force && dismissedFp == fp) {
      return LawCheckResult(
        ok: true,
        hasUpdate: false,
        pending: null,
        applied: applied,
        message: 'Đã kiểm tra luật (không có thay đổi mới).',
      );
    }

    final pending = PendingLawUpdate(
      fingerprint: fp,
      proposed: proposed,
      changeSummaries: changes.isNotEmpty
          ? changes
          : ['Phát hiện văn bản pháp lý mới liên quan đến chế độ giáo viên.'],
      newsHeadlines: headlines,
      sourceLabel: sources.join(' • '),
      detectedAtMs: nowMs,
    );

    await prefs.setString(_kPendingKey, jsonEncode(pending.toMap()));
    await AutoActivityLogService.log(
      category: 'sync',
      title: 'Phát hiện cập nhật luật mới cho giáo viên',
      detail: pending.changeSummaries.join(' | '),
    );

    return LawCheckResult(
      ok: true,
      hasUpdate: true,
      pending: pending,
      applied: applied,
      message: 'Phát hiện quy định mới: ${pending.changeSummaries.first}',
    );
  }

  /// Áp dụng bản cập nhật luật mới vào toàn bộ các tiện ích:
  /// 1) Lương & Chế độ, 2) Thừa giờ toàn trường & SĐB, 3) Tạo TKB thông minh.
  static Future<AppliedLawConfig> applyPendingUpdate(
    PendingLawUpdate pending,
    BackgroundBridgeService bridge,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final next = pending.proposed;
    _cachedApplied = next;

    await prefs.setString(_kAppliedKey, jsonEncode(next.toMap()));
    await prefs.remove(_kPendingKey);
    await prefs.setString(_kDismissedFpKey, pending.fingerprint);

    // 1. Cập nhật cấu hình màn Lương & Chế độ
    await prefs.setDouble('salary_allowance_base_salary_v1', next.baseSalary.toDouble());
    final oldQuota = prefs.getInt('salary_allowance_weekly_quota_v1');
    if (oldQuota == null || oldQuota == 19 || oldQuota == 20) {
      await prefs.setInt('salary_allowance_weekly_quota_v1', next.quotaThcs);
    } else if (oldQuota == 23 || oldQuota == 24) {
      await prefs.setInt('salary_allowance_weekly_quota_v1', next.quotaTh);
    } else if (oldQuota == 17 || oldQuota == 18) {
      await prefs.setInt('salary_allowance_weekly_quota_v1', next.quotaThpt);
    }

    // 2. Đồng bộ vào storage của panel.js (Thừa giờ toàn trường & SĐB)
    try {
      final existing = await bridge.storage.getItems(['schoolOvertimeConfig']);
      final curCfg = (existing['schoolOvertimeConfig'] is Map)
          ? Map<String, dynamic>.from(existing['schoolOvertimeConfig'] as Map)
          : <String, dynamic>{};
      final curLawMeta = (curCfg['lawMeta'] is Map)
          ? Map<String, dynamic>.from(curCfg['lawMeta'] as Map)
          : <String, dynamic>{};

      curCfg['baseSalary'] = next.baseSalary;
      curCfg['ratePct'] = next.ratePct;
      final stType = (curCfg['staffing'] is Map)
          ? (curCfg['staffing']['schoolType'] ?? 'thcs').toString()
          : 'thcs';
      if (stType == 'th_2b' || stType == 'th_1b') {
        curCfg['defaultQuota'] = next.quotaTh;
      } else if (stType == 'thpt' || stType == 'thpt_dtnt') {
        curCfg['defaultQuota'] = next.quotaThpt;
      } else {
        curCfg['defaultQuota'] = next.quotaThcs;
      }

      curLawMeta['salaryDecree'] = next.salaryDecree;
      curLawMeta['overtimeLaw'] = next.overtimeLaw;
      curLawMeta['quotaLaw'] = next.quotaLaw;
      curLawMeta['maxCapPeriods'] = next.maxCapPeriods;
      curLawMeta['quotas'] = {
        'th': next.quotaTh,
        'thcs': next.quotaThcs,
        'thpt': next.quotaThpt,
      };
      curLawMeta['fetchedAt'] = next.updatedAtMs;
      curLawMeta['source'] = pending.sourceLabel;
      curCfg['lawMeta'] = curLawMeta;

      await bridge.storage.setItems({
        'schoolOvertimeConfig': curCfg,
        'overtimeLawOnlineCache': {
          'baseSalary': next.baseSalary,
          'salaryDecree': next.salaryDecree,
          'overtimeLaw': next.overtimeLaw,
          'ratePct': next.ratePct,
          'maxCapPeriods': next.maxCapPeriods,
          'quotaLaw': next.quotaLaw,
          'quotas': curLawMeta['quotas'],
          'fetchedAt': next.updatedAtMs,
          'source': pending.sourceLabel,
        },
        'baseSalaryOnlineCache': {
          'value': next.baseSalary,
          'decree': next.salaryDecree.replaceFirst('NĐ ', ''),
          'source': pending.sourceLabel,
          'fetchedAt': next.updatedAtMs,
        },
      });
    } catch (_) {}

    await AutoActivityLogService.log(
      category: 'sync',
      title: 'Đã áp dụng cập nhật luật mới cho toàn bộ tiện ích',
      detail:
          '${next.quotaLaw} (TH ${next.quotaTh}/THCS ${next.quotaThcs}/THPT ${next.quotaThpt}) • ${next.salaryDecree} (${_fmtMoney(next.baseSalary)} đ) • ${next.overtimeLaw}',
    );
    return next;
  }

  static Future<void> dismissPendingUpdate(PendingLawUpdate pending) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPendingKey);
    await prefs.setString(_kDismissedFpKey, pending.fingerprint);
  }
}
