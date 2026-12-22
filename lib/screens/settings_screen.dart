// lib/screens/settings_screen.dart
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import '../core/app_theme.dart';
import '../core/build_info.dart';
import '../database/app_database.dart';
import '../services/screen_profile_service.dart';
import '../services/notification_service.dart';
import '../services/theme_service.dart';
import 'ha_global_settings_screen.dart';
import 'notification_settings_screen.dart';
import 'sync_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  final AppDatabase db;
  const SettingsScreen({super.key, required this.db});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _appVersion = '…';
  String _buildNumber = '…';

  String? _syncUrl;
  String? _lastSync;
  String? _haUrl;
  String? _slsUrl;

  // Резервные экземпляры сервисов. Нужны только если провайдер
  // не зарегистрирован выше по дереву — экран обязан открыться
  // и остаться рабочим в любом случае.
  late ThemeService _themeService;
  late ScreenProfileService _screenProfile;
  bool _standalone = false;

  @override
  void initState() {
    super.initState();

    final providedTheme = Provider.of<ThemeService?>(context, listen: false);
    if (providedTheme != null) {
      _themeService = providedTheme;
    } else {
      _standalone = true;
      _themeService = ThemeService();
      unawaited(_themeService.init());
    }

    final providedProfile =
        Provider.of<ScreenProfileService?>(context, listen: false);
    if (providedProfile != null) {
      _screenProfile = providedProfile;
    } else {
      _standalone = true;
      _screenProfile = ScreenProfileService();
      unawaited(_screenProfile.init());
    }

    _loadPackageInfo();
    _loadStatus();
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _appVersion = info.version;
        _buildNumber = info.buildNumber;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _appVersion = 'неизвестно';
        _buildNumber = '—';
      });
    }
  }

  Future<void> _loadStatus() async {
    try {
      final syncUrl = await widget.db.getMeta('syncBaseUrl');
      final lastSync = await widget.db.getMeta('lastSyncAt');
      final haUrl = await widget.db.getMeta('haBaseUrl');
      final slsUrl = await widget.db.getMeta('slsBaseUrl');
      if (!mounted) return;
      setState(() {
        _syncUrl = syncUrl;
        _lastSync = lastSync;
        _haUrl = haUrl;
        _slsUrl = slsUrl;
      });
    } catch (e) {
      debugPrint('Settings: не удалось прочитать статус настроек — $e');
    }
  }

  String _smartHomeSubtitle() {
    final parts = [
      if ((_haUrl ?? '').trim().isNotEmpty) 'HA: ${_haUrl!.trim()}',
      if ((_slsUrl ?? '').trim().isNotEmpty) 'SLS: ${_slsUrl!.trim()}',
    ];
    return parts.isEmpty ? 'Серверы не указаны' : parts.join(' · ');
  }

  String _fmtSyncTime(String? iso) {
    if (iso == null || iso.isEmpty) return 'ещё не выполнялась';
    final d = DateTime.tryParse(iso);
    if (d == null) return 'ещё не выполнялась';
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(d.day)}.${p(d.month)}.${d.year} '
        '${p(d.hour)}:${p(d.minute)}';
  }

  IconData _themeIcon(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return Icons.brightness_auto_outlined;
      case AppThemeMode.dark:
        return Icons.dark_mode_outlined;
      case AppThemeMode.light:
        return Icons.light_mode_outlined;
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (!mounted) return;
    _loadStatus();
  }

  @override
  Widget build(BuildContext context) {
    // watch нужен, чтобы экран перерисовывался при изменении настроек
    // из других мест приложения.
    context.watch<ThemeService?>();
    context.watch<ScreenProfileService?>();
    final notifService = context.watch<NotificationService?>();

    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: AnimatedBuilder(
        animation: Listenable.merge([_themeService, _screenProfile]),
        builder: (context, _) {
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.of(context).viewPadding.bottom,
            ),
            children: [
              if (_standalone) ...[
                _standaloneNotice(cs),
                const SizedBox(height: 16),
              ],

              _sectionHeader(cs, Icons.palette_outlined, 'Внешний вид'),
              const SizedBox(height: 10),
              DropdownButtonFormField<AppThemeMode>(
                initialValue: _themeService.mode,
                decoration: const InputDecoration(
                  labelText: 'Тема оформления',
                  border: OutlineInputBorder(),
                ),
                items: AppThemeMode.values.map((mode) {
                  return DropdownMenuItem<AppThemeMode>(
                    value: mode,
                    child: Row(
                      children: [
                        Icon(_themeIcon(mode), size: 18, color: cs.primary),
                        const SizedBox(width: 10),
                        Text(mode.label),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (v) {
                  if (v != null) _themeService.setMode(v);
                },
              ),
              const SizedBox(height: 16),
              Text(
                'Тип экрана',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              SegmentedButton<TestScreenType>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: TestScreenType.ips,
                    icon: Icon(Icons.grid_view_outlined, size: 18),
                    label: Text('IPS'),
                  ),
                  ButtonSegment(
                    value: TestScreenType.amoled,
                    icon: Icon(Icons.auto_awesome_outlined, size: 18),
                    label: Text('AMOLED'),
                  ),
                ],
                selected: {_screenProfile.type},
                onSelectionChanged: (s) => _screenProfile.setType(s.first),
              ),
              const SizedBox(height: 8),
              _hint(
                cs,
                Icons.info_outline,
                '${_screenProfile.type.description}. Влияет на оттенки цветовых '
                    'шкал тестов UHE при сравнении раствора. Если цвета тестов '
                    'не совпадают с реальными — попробуйте другой вариант.',
              ),

              const SizedBox(height: 24),
              _sectionHeader(cs, Icons.storage_outlined, 'Данные'),
              const SizedBox(height: 10),
              _navCard(
                cs,
                icon: Icons.sync,
                title: 'Синхронизация',
                subtitle: (_syncUrl ?? '').trim().isEmpty
                    ? 'Сервер не настроен • экспорт и импорт вручную'
                    : 'Последняя: ${_fmtSyncTime(_lastSync)}',
                active: (_syncUrl ?? '').trim().isNotEmpty,
                onTap: () => _open(SyncSettingsScreen(db: widget.db)),
              ),
              const SizedBox(height: 10),
              _navCard(
                cs,
                icon: Icons.notifications_outlined,
                title: 'Уведомления',
                subtitle: (notifService?.globalEnabled ?? false)
                    ? 'Напоминания о подменах и тестах включены'
                    : 'Напоминания выключены',
                active: notifService?.globalEnabled ?? false,
                onTap: () => _open(NotificationSettingsScreen(db: widget.db)),
              ),
              const SizedBox(height: 10),
              _navCard(
                cs,
                icon: Icons.home_work_outlined,
                title: 'Умный дом',
                subtitle: _smartHomeSubtitle(),
                active: (_haUrl ?? '').trim().isNotEmpty ||
                    (_slsUrl ?? '').trim().isNotEmpty,
                onTap: () => _open(HaGlobalSettingsScreen(db: widget.db)),
              ),

              const SizedBox(height: 24),
              _sectionHeader(cs, Icons.info_outline, 'О приложении'),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Column(
                  children: [
                    _infoRow(cs, 'Версия', _appVersion),
                    _infoRow(cs, 'Сборка', _buildNumber),
                    _infoRow(cs, 'Дата сборки', BuildInfo.buildDate),
                    _infoRow(
                      cs,
                      'Режим',
                      BuildInfo.isRelease ? 'Release' : 'Debug',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  'Журнал аквариума 🐠',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _standaloneNotice(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded,
              size: 18, color: Colors.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Часть настроек работает автономно: сервисы не подключены '
              'в main.dart. Значения сохранятся, но другие экраны '
              'подхватят их после перезапуска приложения.',
              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(ColorScheme cs, IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 19, color: cs.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
            color: cs.primary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            height: 1,
            color: cs.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }

  Widget _hint(ColorScheme cs, IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: cs.outline),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _navCard(
    ColorScheme cs, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Material(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: cs.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: active ? cs.primary : cs.outlineVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right, size: 20, color: cs.outline),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(ColorScheme cs, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}