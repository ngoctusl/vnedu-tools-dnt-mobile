import 'dart:convert';

class VnEduAccount {
  final String id;
  final String label;
  final String username;
  final String password;
  final bool isDefault;

  const VnEduAccount({
    required this.id,
    required this.label,
    required this.username,
    required this.password,
    this.isDefault = false,
  });

  VnEduAccount copyWith({
    String? id,
    String? label,
    String? username,
    String? password,
    bool? isDefault,
  }) {
    return VnEduAccount(
      id: id ?? this.id,
      label: label ?? this.label,
      username: username ?? this.username,
      password: password ?? this.password,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'username': username,
        'password': password,
        'isDefault': isDefault,
      };

  factory VnEduAccount.fromJson(Map<String, dynamic> json) => VnEduAccount(
        id: (json['id'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        username: (json['username'] ?? '').toString(),
        password: (json['password'] ?? '').toString(),
        isDefault: json['isDefault'] == true,
      );

  static String encodeList(List<VnEduAccount> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<VnEduAccount> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((m) => VnEduAccount.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }
}

class AppAuthSettings {
  static const String defaultSsoUrl =
      'https://user.vnedu.vn/sso/?app_id=1&use_cache=1&continue=http://vnedu.vn/security/ssoVnedu';

  final String ssoUrl;
  final String customTeacherUrl;
  final bool autoLogin;
  final bool autoOpenTeacher;
  final bool desktopMode;
  final String themeMode; // 'system', 'light', 'dark'
  final String vipThemeTier; // 'free', 'gvbm', 'gvcn', 'bgh', 'admin'
  final double fontScale; // 0.85 .. 1.30 (mặc định 1.0)
  final double displayBrightness; // 0.55 .. 1.00 (mặc định 1.0)
  final bool autoSyncAllOnWifi;

  const AppAuthSettings({
    this.ssoUrl = defaultSsoUrl,
    this.customTeacherUrl = '',
    this.autoLogin = true,
    this.autoOpenTeacher = true,
    this.desktopMode = true,
    this.themeMode = 'system',
    this.vipThemeTier = 'free',
    this.fontScale = 1.0,
    this.displayBrightness = 1.0,
    this.autoSyncAllOnWifi = true,
  });

  AppAuthSettings copyWith({
    String? ssoUrl,
    String? customTeacherUrl,
    bool? autoLogin,
    bool? autoOpenTeacher,
    bool? desktopMode,
    String? themeMode,
    String? vipThemeTier,
    double? fontScale,
    double? displayBrightness,
    bool? autoSyncAllOnWifi,
  }) {
    return AppAuthSettings(
      ssoUrl: ssoUrl ?? this.ssoUrl,
      customTeacherUrl: customTeacherUrl ?? this.customTeacherUrl,
      autoLogin: autoLogin ?? this.autoLogin,
      autoOpenTeacher: autoOpenTeacher ?? this.autoOpenTeacher,
      desktopMode: desktopMode ?? this.desktopMode,
      themeMode: themeMode ?? this.themeMode,
      vipThemeTier: vipThemeTier ?? this.vipThemeTier,
      fontScale: (fontScale ?? this.fontScale).clamp(0.85, 1.30),
      displayBrightness:
          (displayBrightness ?? this.displayBrightness).clamp(0.55, 1.0),
      autoSyncAllOnWifi: autoSyncAllOnWifi ?? this.autoSyncAllOnWifi,
    );
  }

  Map<String, dynamic> toJson() => {
        'ssoUrl': ssoUrl,
        'customTeacherUrl': customTeacherUrl,
        'autoLogin': autoLogin,
        'autoOpenTeacher': autoOpenTeacher,
        'desktopMode': desktopMode,
        'themeMode': themeMode,
        'vipThemeTier': vipThemeTier,
        'fontScale': fontScale,
        'displayBrightness': displayBrightness,
        'autoSyncAllOnWifi': autoSyncAllOnWifi,
      };

  factory AppAuthSettings.fromJson(Map<String, dynamic> json) {
    final rawTheme = (json['themeMode'] ?? 'system').toString().trim();
    final safeTheme =
        (rawTheme == 'light' || rawTheme == 'dark' || rawTheme == 'system')
            ? rawTheme
            : 'system';
    final rawVip = (json['vipThemeTier'] ?? 'free').toString().trim();
    const validVip = {'free', 'gvbm', 'gvcn', 'bgh', 'admin'};
    final safeVip = validVip.contains(rawVip) ? rawVip : 'free';
    return AppAuthSettings(
      ssoUrl: (json['ssoUrl']?.toString().trim().isNotEmpty == true)
          ? json['ssoUrl'].toString().trim()
          : defaultSsoUrl,
      customTeacherUrl: (json['customTeacherUrl'] ?? '').toString().trim(),
      autoLogin: json['autoLogin'] != false,
      autoOpenTeacher: json['autoOpenTeacher'] != false,
      desktopMode: json['desktopMode'] != false,
      themeMode: safeTheme,
      vipThemeTier: safeVip,
      fontScale: ((json['fontScale'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.85, 1.30),
      displayBrightness: ((json['displayBrightness'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.55, 1.0),
      autoSyncAllOnWifi: json['autoSyncAllOnWifi'] != false,
    );
  }
}
