import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/home_shell_screen.dart';
import 'widgets/utility_layouts_v3.dart';
import 'services/account_vault_service.dart';
import 'services/auto_activity_log_service.dart';
import 'services/hidden_reminders_service.dart';
import 'services/app_shared_data_store.dart';

final InAppLocalhostServer localExtensionServer = InAppLocalhostServer(
  port: 8765,
  documentRoot: 'assets/extension',
);

final ValueNotifier<ThemeMode> appThemeModeNotifier =
    ValueNotifier<ThemeMode>(ThemeMode.system);

final ValueNotifier<double> appFontScaleNotifier =
    ValueNotifier<double>(1.0);

final ValueNotifier<String> appVipThemeNotifier =
    ValueNotifier<String>('free');

final ValueNotifier<double> appDisplayBrightnessNotifier =
    ValueNotifier<double>(1.0);

const String kUtilityLayoutPrefKey = 'dnt_utility_layout_v3';

final ValueNotifier<String> appUtilityLayoutNotifier =
    ValueNotifier<String>('layout_1');

Future<void> setAppUtilityLayout(String layoutId) async {
  appUtilityLayoutNotifier.value = layoutId;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kUtilityLayoutPrefKey, layoutId);
  } catch (_) {}
}

class AppVipThemeSpec {
  final String id;
  final String badge;
  final String label;
  final String subtitle;
  final List<Color> gradientColors;
  final Color lightPrimary;
  final Color lightSecondary;
  final Color lightScaffold;
  final Color lightCardBorder;
  final Color darkPrimary;
  final Color darkSecondary;
  final Color darkScaffold;
  final Color darkSurface;
  final Color darkCardBorder;
  final Color lightOnPrimary;
  final Color darkOnPrimary;
  final Color badgeBgStart;
  final Color badgeBgEnd;
  final Color badgeFg;
  final IconData icon;
  final bool isCrown;

  const AppVipThemeSpec({
    required this.id,
    required this.badge,
    required this.label,
    required this.subtitle,
    required this.gradientColors,
    required this.lightPrimary,
    required this.lightSecondary,
    required this.lightScaffold,
    required this.lightCardBorder,
    required this.darkPrimary,
    required this.darkSecondary,
    required this.darkScaffold,
    required this.darkSurface,
    required this.darkCardBorder,
    this.lightOnPrimary = Colors.white,
    required this.darkOnPrimary,
    required this.badgeBgStart,
    required this.badgeBgEnd,
    required this.badgeFg,
    required this.icon,
    this.isCrown = false,
  });
}

const List<AppVipThemeSpec> kAppVipThemes = [
  AppVipThemeSpec(
    id: 'free',
    badge: 'FREE',
    label: 'Cơ bản (Mặc định)',
    subtitle: 'Xanh VnEdu chuẩn mực, thanh thoát',
    gradientColors: [Color(0xFF10B981), Color(0xFF0068B7)],
    lightPrimary: Color(0xFF0068B7),
    lightSecondary: Color(0xFF10B981),
    lightScaffold: Color(0xFFF4F8FC),
    lightCardBorder: Color(0xFFDCE6F2),
    darkPrimary: Color(0xFF38BDF8),
    darkSecondary: Color(0xFF10B981),
    darkScaffold: Color(0xFF0F172A),
    darkSurface: Color(0xFF1E293B),
    darkCardBorder: Color(0xFF334155),
    darkOnPrimary: Color(0xFF041C2C),
    badgeBgStart: Color(0xFF10B981),
    badgeBgEnd: Color(0xFF0D9488),
    badgeFg: Color(0xFFFFFFFF),
    icon: Icons.check_circle_rounded,
  ),
  AppVipThemeSpec(
    id: 'gvbm',
    badge: 'GVBM',
    label: 'Giáo viên bộ môn',
    subtitle: 'Xanh Ngọc Lam – Chàm điện rực nét',
    gradientColors: [Color(0xFF06B6D4), Color(0xFF0284C7), Color(0xFF4F46E5)],
    lightPrimary: Color(0xFF0284C7),
    lightSecondary: Color(0xFF4F46E5),
    lightScaffold: Color(0xFFEFF6FF),
    lightCardBorder: Color(0xFFBAE6FD),
    darkPrimary: Color(0xFF22D3EE),
    darkSecondary: Color(0xFF818CF8),
    darkScaffold: Color(0xFF091326),
    darkSurface: Color(0xFF11203B),
    darkCardBorder: Color(0xFF1E40AF),
    darkOnPrimary: Color(0xFF041424),
    badgeBgStart: Color(0xFF06B6D4),
    badgeBgEnd: Color(0xFF4F46E5),
    badgeFg: Color(0xFFFFFFFF),
    icon: Icons.auto_stories_rounded,
  ),
  AppVipThemeSpec(
    id: 'gvcn',
    badge: 'GVCN',
    label: 'Giáo viên chủ nhiệm',
    subtitle: 'Cam Đồng – Hổ Phách khỏe khoắn, nổi bật',
    gradientColors: [Color(0xFFEA580C), Color(0xFFC2410C), Color(0xFFD97706)],
    lightPrimary: Color(0xFFC2410C),
    lightSecondary: Color(0xFFD97706),
    lightScaffold: Color(0xFFFFF8F3),
    lightCardBorder: Color(0xFFFDBA74),
    darkPrimary: Color(0xFFFB923C),
    darkSecondary: Color(0xFFFBBF24),
    darkScaffold: Color(0xFF1A0E08),
    darkSurface: Color(0xFF2B170D),
    darkCardBorder: Color(0xFF9A3412),
    darkOnPrimary: Color(0xFF230E03),
    badgeBgStart: Color(0xFFEA580C),
    badgeBgEnd: Color(0xFFD97706),
    badgeFg: Color(0xFFFFFFFF),
    icon: Icons.school_rounded,
  ),
  AppVipThemeSpec(
    id: 'bgh',
    badge: 'BGH',
    label: 'Ban giám hiệu',
    subtitle: 'Vàng sáng Hoàng kim – Vương miện cao cấp',
    gradientColors: [Color(0xFFFEF08A), Color(0xFFFACC15), Color(0xFFF59E0B)],
    lightPrimary: Color(0xFFF5B700),
    lightSecondary: Color(0xFFD97706),
    lightScaffold: Color(0xFFFCFBF4),
    lightCardBorder: Color(0xFFF3D266),
    lightOnPrimary: Color(0xFF291502),
    darkPrimary: Color(0xFFFACC15),
    darkSecondary: Color(0xFFF59E0B),
    darkScaffold: Color(0xFF120F09),
    darkSurface: Color(0xFF1F1A10),
    darkCardBorder: Color(0xFF92400E),
    darkOnPrimary: Color(0xFF1C1917),
    badgeBgStart: Color(0xFFFEF08A),
    badgeBgEnd: Color(0xFFF59E0B),
    badgeFg: Color(0xFF291502),
    icon: Icons.workspace_premium_rounded,
    isCrown: true,
  ),
  AppVipThemeSpec(
    id: 'admin',
    badge: 'ADMIN',
    label: 'Admin Độc quyền',
    subtitle: 'Đỏ rực sáng ánh lửa – Toàn quyền quản trị',
    gradientColors: [Color(0xFFFF1744), Color(0xFFFF3D00), Color(0xFFFF6D00)],
    lightPrimary: Color(0xFFDC2626),
    lightSecondary: Color(0xFFEA580C),
    lightScaffold: Color(0xFFFCF6F7),
    lightCardBorder: Color(0xFFF3B8BE),
    darkPrimary: Color(0xFFFF3B5C),
    darkSecondary: Color(0xFFFF6B35),
    darkScaffold: Color(0xFF17070B),
    darkSurface: Color(0xFF270E14),
    darkCardBorder: Color(0xFF9F1239),
    darkOnPrimary: Color(0xFFFFFFFF),
    badgeBgStart: Color(0xFFFF1744),
    badgeBgEnd: Color(0xFFFF5722),
    badgeFg: Color(0xFFFFFFFF),
    icon: Icons.local_fire_department_rounded,
  ),
];

AppVipThemeSpec appVipThemeSpec(String tier) {
  for (final s in kAppVipThemes) {
    if (s.id == tier) return s;
  }
  return kAppVipThemes.first;
}

Color _tuneVipColor(Color c, double b, {bool isDark = false}) {
  final safe = b.clamp(0.55, 1.0);
  if (safe >= 0.995) return c;
  final hsl = HSLColor.fromColor(c);
  // Soften saturation and pull extreme glare slightly calmer — without dimming text
  final satFactor = 0.48 + (safe - 0.55) / 0.45 * 0.52;
  final newSat = (hsl.saturation * satFactor).clamp(0.0, 1.0);
  final targetLight = isDark ? (hsl.lightness * (0.76 + (safe - 0.55) / 0.45 * 0.24)) : (hsl.lightness * (0.86 + (safe - 0.55) / 0.45 * 0.14));
  return hsl.withSaturation(newSat).withLightness(targetLight.clamp(0.12, 0.92)).toColor();
}

AppVipThemeSpec tuneVipThemeBrightness(AppVipThemeSpec s, double brightness) {
  final b = brightness.clamp(0.55, 1.0);
  if (b >= 0.995) return s;
  return AppVipThemeSpec(
    id: s.id,
    badge: s.badge,
    label: s.label,
    subtitle: s.subtitle,
    gradientColors: s.gradientColors.map((c) => _tuneVipColor(c, b)).toList(),
    lightPrimary: _tuneVipColor(s.lightPrimary, b),
    lightSecondary: _tuneVipColor(s.lightSecondary, b),
    lightScaffold: s.lightScaffold,
    lightCardBorder: _tuneVipColor(s.lightCardBorder, b),
    lightOnPrimary: s.lightOnPrimary,
    darkPrimary: _tuneVipColor(s.darkPrimary, b, isDark: true),
    darkSecondary: _tuneVipColor(s.darkSecondary, b, isDark: true),
    darkScaffold: s.darkScaffold,
    darkSurface: s.darkSurface,
    darkCardBorder: _tuneVipColor(s.darkCardBorder, b, isDark: true),
    darkOnPrimary: s.darkOnPrimary,
    badgeBgStart: _tuneVipColor(s.badgeBgStart, b),
    badgeBgEnd: _tuneVipColor(s.badgeBgEnd, b),
    badgeFg: s.badgeFg,
    icon: s.icon,
    isCrown: s.isCrown,
  );
}

ThemeMode parseAppThemeMode(String mode) {
  switch (mode) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    default:
      return ThemeMode.system;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Tự động ghi lại lỗi giao diện & lỗi hệ thống vào Nhật ký báo lỗi
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    AutoActivityLogService.logError(
      'Giao diện Flutter',
      details.exception,
      details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    AutoActivityLogService.logError('Hệ thống', error, stack);
    return false;
  };

  try {
    final settings = await AccountVaultService().loadSettings();
    appThemeModeNotifier.value = parseAppThemeMode(settings.themeMode);
    appFontScaleNotifier.value = settings.fontScale;
    appVipThemeNotifier.value = settings.vipThemeTier;
    appDisplayBrightnessNotifier.value = settings.displayBrightness;
    final prefs = await SharedPreferences.getInstance();
    final savedLayout = prefs.getString(kUtilityLayoutPrefKey);
    if (savedLayout != null && savedLayout.isNotEmpty) {
      appUtilityLayoutNotifier.value = savedLayout;
    }
    await HiddenRemindersService.instance.load();
    await AppSharedDataStore.instance.loadPrefs();
  } catch (_) {}

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
    ),
  );

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(kDebugMode);
  }

  try {
    await localExtensionServer.start();
  } catch (e, st) {
    debugPrint('Local extension server start error: $e');
    AutoActivityLogService.logError('Máy chủ nội bộ', e, st);
  }

  runApp(const VnEduToolsApp());
}

class VnEduToolsApp extends StatelessWidget {
  const VnEduToolsApp({super.key});

  static const Color vnEduBlue = Color(0xFF0068B7);
  static const Color vnEduBlueLight = Color(0xFF0EA5E9);
  static const Color vnEduOrange = Color(0xFFF37021);

  ThemeData _buildLightTheme(AppVipThemeSpec spec, UtilityLayoutSpec layout) {
    final primary = spec.lightPrimary;
    final secondary = spec.lightSecondary;
    final onPrimary = spec.lightOnPrimary;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      onPrimary: onPrimary,
      secondary: secondary,
      brightness: Brightness.light,
      surface: Colors.white,
      onSurface: const Color(0xFF0F172A),
      onSurfaceVariant: const Color(0xFF334155),
      outline: const Color(0xFF94A3B8),
    );

    return ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      visualDensity: layout.visualDensity,
      scaffoldBackgroundColor: spec.lightScaffold,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Color(0xFF0F172A),
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: layout.cardElevation,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius),
          side: BorderSide(color: spec.lightCardBorder, width: layout.cardBorderWidth),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: primary,
          foregroundColor: onPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(layout.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          side: BorderSide(color: primary.withValues(alpha: 0.45)),
          foregroundColor: primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(layout.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? primary
                : Colors.white;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? onPrimary
                : const Color(0xFF334155);
          }),
          side: WidgetStatePropertyAll(
            BorderSide(color: spec.lightCardBorder),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        hintStyle: const TextStyle(color: Color(0xFF64748B)),
        labelStyle: const TextStyle(color: Color(0xFF334155)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius.clamp(10, 18)),
          borderSide: BorderSide(color: spec.lightCardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius.clamp(10, 18)),
          borderSide: BorderSide(color: spec.lightCardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius.clamp(10, 18)),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: primary,
        secondarySelectedColor: primary,
        checkmarkColor: onPrimary,
        side: BorderSide(color: spec.lightCardBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        labelStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF334155),
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: onPrimary,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black12,
        indicatorColor: primary.withValues(alpha: 0.14),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? primary : const Color(0xFF475569),
            size: 23,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? primary : const Color(0xFF475569),
          );
        }),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primary,
        unselectedLabelColor: const Color(0xFF475569),
        indicatorColor: primary,
        dividerColor: spec.lightCardBorder,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }

  ThemeData _buildDarkTheme(AppVipThemeSpec spec, UtilityLayoutSpec layout) {
    final primary = spec.darkPrimary;
    final secondary = spec.darkSecondary;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      onPrimary: spec.darkOnPrimary,
      secondary: secondary,
      brightness: Brightness.dark,
      surface: spec.darkSurface,
      onSurface: const Color(0xFFF8FAFC),
      onSurfaceVariant: const Color(0xFFCBD5E1),
      outline: const Color(0xFF64748B),
    );

    return ThemeData(
      colorScheme: colorScheme,
      useMaterial3: true,
      visualDensity: layout.visualDensity,
      scaffoldBackgroundColor: spec.darkScaffold,
      appBarTheme: AppBarTheme(
        backgroundColor: spec.darkSurface,
        foregroundColor: const Color(0xFFF8FAFC),
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: layout.cardElevation,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        color: spec.darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius),
          side: BorderSide(color: spec.darkCardBorder, width: layout.cardBorderWidth),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor:
              spec.id == 'admin' ? const Color(0xFFE11D48) : primary,
          foregroundColor: spec.darkOnPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(layout.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          side: BorderSide(color: spec.darkCardBorder),
          foregroundColor: const Color(0xFFF8FAFC),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(layout.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? primary
                : spec.darkSurface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? spec.darkOnPrimary
                : const Color(0xFFE2E8F0);
          }),
          side: WidgetStatePropertyAll(
            BorderSide(color: spec.darkCardBorder),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: spec.darkScaffold,
        hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
        labelStyle: const TextStyle(color: Color(0xFFCBD5E1)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius.clamp(10, 18)),
          borderSide: BorderSide(color: spec.darkCardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius.clamp(10, 18)),
          borderSide: BorderSide(color: spec.darkCardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius.clamp(10, 18)),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: spec.darkSurface,
        selectedColor: primary,
        secondarySelectedColor: primary,
        checkmarkColor: spec.darkOnPrimary,
        side: BorderSide(color: spec.darkCardBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        labelStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFFE2E8F0),
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: spec.darkOnPrimary,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: spec.darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black45,
        indicatorColor: primary.withValues(alpha: 0.24),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? primary : const Color(0xFFCBD5E1),
            size: 23,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? primary : const Color(0xFFCBD5E1),
          );
        }),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primary,
        unselectedLabelColor: const Color(0xFFCBD5E1),
        indicatorColor: primary,
        dividerColor: spec.darkCardBorder,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor:
            spec.id == 'admin' ? const Color(0xFFE11D48) : primary,
        foregroundColor: spec.darkOnPrimary,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: spec.darkSurface,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: spec.darkSurface,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appThemeModeNotifier,
      builder: (context, mode, _) {
        return ValueListenableBuilder<String>(
          valueListenable: appVipThemeNotifier,
          builder: (context, vipTier, _) {
            final baseSpec = appVipThemeSpec(vipTier);
            return ValueListenableBuilder<double>(
              valueListenable: appDisplayBrightnessNotifier,
              builder: (context, brightness, _) {
                final spec = tuneVipThemeBrightness(baseSpec, brightness);
                return ValueListenableBuilder<double>(
                  valueListenable: appFontScaleNotifier,
                  builder: (context, fontScale, _) {
                    final safeScale = fontScale.clamp(0.85, 1.30);
                    return ValueListenableBuilder<String>(
                      valueListenable: appUtilityLayoutNotifier,
                      builder: (context, layoutId, _) {
                        final layoutSpec = utilityLayoutSpecById(layoutId);
                        return MaterialApp(
                          title: 'VnEdu Tools - DNT',
                          debugShowCheckedModeBanner: false,
                          themeMode: mode,
                          theme: _buildLightTheme(spec, layoutSpec),
                          darkTheme: _buildDarkTheme(spec, layoutSpec),
                      builder: (context, child) {
                        final mq = MediaQuery.of(context);
                        return MediaQuery(
                          data: mq.copyWith(
                            textScaler: TextScaler.linear(safeScale),
                          ),
                          child: child ?? const SizedBox.shrink(),
                        );
                      },
                          home: const HomeShellScreen(),
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}
