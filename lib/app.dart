import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:provider/provider.dart';

import 'core/app_theme.dart';
import 'database/app_database.dart';
import 'screens/home_screen.dart';
import 'services/theme_service.dart';

class AquariumApp extends StatelessWidget {
  final AppDatabase db;
  final GlobalKey<NavigatorState>? navigatorKey;

  const AquariumApp({
    super.key,
    required this.db,
    this.navigatorKey,
  });

  @override
  Widget build(BuildContext context) {
    final themeService = context.watch<ThemeService>();

    final themeMode = _getThemeMode(themeService.mode);

    // Определяем, тёмная ли тема сейчас (с учётом системной).
    final platformBrightness =
        MediaQuery.maybePlatformBrightnessOf(context) ??
            WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final bool isDark = themeMode == ThemeMode.dark ||
        (themeMode == ThemeMode.system &&
            platformBrightness == Brightness.dark);

    // Цвет панели навигации = фон scaffolding текущей темы.
    final navBarColor =
        isDark ? AppColors.scaffoldDark : AppColors.scaffoldLight;

    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: navBarColor,
      systemNavigationBarDividerColor: navBarColor,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        title: 'Aquarium Journal',
        debugShowCheckedModeBanner: false,

        locale: const Locale('ru'),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('ru'),
          Locale('en'),
        ],

        theme: AppThemes.buildLightTheme(),
        darkTheme: AppThemes.buildDarkTheme(),
        themeMode: themeMode,

        home: HomeScreen(db: db),
      ),
    );
  }

  ThemeMode _getThemeMode(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return ThemeMode.system;
      case AppThemeMode.dark:
        return ThemeMode.dark;
      case AppThemeMode.light:
        return ThemeMode.light;
    }
  }
}