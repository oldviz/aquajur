// lib/screens/home_screen.dart
import 'package:material_ui/material_ui.dart';
import '../database/app_database.dart';
import '../services/ui_refresh_signal.dart';
import '../services/ha_service.dart';
import 'aquarium_detail_screen.dart';
import 'settings_screen.dart';
import 'aquarium_form_screen.dart';
import 'ha_temperature_chart_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppDatabase db;
  const HomeScreen({super.key, required this.db});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, double?> _temperatures = {};
  Map<String, List<AquariumLight>> _lights = {};
  Map<String, Map<String, bool>> _lightStates = {};
  String? _globalHaUrl;
  String? _globalHaToken;
  bool _isRefreshing = false;
  late final Stream<List<AquariumTileData>> _tilesStream;

  @override
  void initState() {
    super.initState();
    _tilesStream = widget.db.watchTiles();
    UiRefreshSignal.instance.addListener(_onExternalRefresh);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshHaStates();
    });
  }

  @override
  void dispose() {
    UiRefreshSignal.instance.removeListener(_onExternalRefresh);
    super.dispose();
  }

  void _onExternalRefresh() {
    if (!mounted) return;
    _refreshHaStates();
  }

  String? _resolve(String? local, String? global) =>
      HaService.effective(local, global);

  Future<void> _refreshHaStates() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);

    try {
      _globalHaUrl = await widget.db.getMeta('haBaseUrl');
      _globalHaToken = await widget.db.getMeta('haToken');

      final tilesSnapshot = await widget.db.tilesOnce();

      final temps = <String, double?>{};
      final lightsMap = <String, List<AquariumLight>>{};
      final statesMap = <String, Map<String, bool>>{};

      final pending = <Future<void>>[];

      for (final tile in tilesSnapshot) {
        final a = tile.aquarium;
        final url = _resolve(a.haBaseUrl, _globalHaUrl);
        final token = _resolve(a.haAccessToken, _globalHaToken);
        final hasConnection = url != null &&
            url.isNotEmpty &&
            token != null &&
            token.isNotEmpty;

        // Светильники — для всех аквариумов
        final lights = await widget.db.lightsOf(a.id);
        final haLights = lights
            .where((l) => (l.haSwitchEntityId ?? '').trim().isNotEmpty)
            .toList();
        if (haLights.isNotEmpty) lightsMap[a.id] = haLights;

        if (!hasConnection) continue;

        // HTTP-запросы к HA выполняем параллельно: последовательный опрос
        // с таймаутом 10 с блокировал экран при недоступном сервере.
        final tempEntity = a.haTempEntityId?.trim();
        if (tempEntity != null && tempEntity.isNotEmpty) {
          pending.add(
            HaService.fetchTemperature(
              a,
              fallbackUrl: _globalHaUrl,
              fallbackToken: _globalHaToken,
            ).then((t) {
              if (t != null) temps[a.id] = t;
            }),
          );
        }

        for (final l in haLights) {
          pending.add(
            HaService.fetchSwitchState(
              url,
              token,
              l.haSwitchEntityId!.trim(),
            ).then((s) {
              if (s != null) {
                statesMap.putIfAbsent(a.id, () => {})[l.id] = s;
              }
            }),
          );
        }
      }

      await Future.wait(pending);

      if (!mounted) return;
      setState(() {
        _temperatures = temps;
        _lights = lightsMap;
        _lightStates = statesMap;
        _isRefreshing = false;
      });
    } catch (e) {
      debugPrint('Ошибка обновления состояний HA: $e');
      if (!mounted) return;
      setState(() => _isRefreshing = false);
    }
  }

  Future<void> _toggleLight(Aquarium a, AquariumLight light) async {
    final entityId = light.haSwitchEntityId?.trim();
    if (entityId == null || entityId.isEmpty) return;

    final url = _resolve(a.haBaseUrl, _globalHaUrl);
    final token = _resolve(a.haAccessToken, _globalHaToken);

    if (url == null || token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не настроен сервер Home Assistant')),
      );
      return;
    }

    final current = _lightStates[a.id]?[light.id] ?? false;
    final target = !current;

    setState(() {
      _lightStates.putIfAbsent(a.id, () => {})[light.id] = target;
    });

    final ok = await HaService.setSwitch(url, token, entityId, target);
    if (!ok && mounted) {
      setState(() {
        _lightStates[a.id]?[light.id] = current;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось переключить «${light.lightType}»')),
      );
    }
  }

  Future<void> _openTemperatureChart(Aquarium aquarium) async {
    final entityId = aquarium.haTempEntityId?.trim();
    if (entityId == null || entityId.isEmpty) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => HaTemperatureChartScreen(
          db: widget.db,
          aquarium: aquarium,
        ),
      ),
    );
  }

  Future<void> _pushAndRefresh(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    _refreshHaStates();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои аквариумы'),
        actions: [
          IconButton(
            icon: Icon(_isRefreshing ? Icons.autorenew : Icons.refresh),
            onPressed: _isRefreshing ? null : _refreshHaStates,
            tooltip: 'Обновить температуру и свет',
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => _pushAndRefresh(SettingsScreen(db: widget.db)),
          ),
        ],
      ),
      body: StreamBuilder<List<AquariumTileData>>(
        stream: _tilesStream,
        builder: (_, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final tiles = snapshot.data ?? [];
          if (tiles.isEmpty) {
            return const Center(child: Text('Пока нет ни одного аквариума'));
          }

          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 0.85,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: tiles.length,
            itemBuilder: (ctx, index) {
              final tile = tiles[index];
              return GestureDetector(
                onTap: () => _pushAndRefresh(
                  AquariumDetailScreen(db: widget.db, aquarium: tile.aquarium),
                ),
                child: _AquariumTile(
                  tile: tile,
                  temperature: _temperatures[tile.aquarium.id],
                  lights: _lights[tile.aquarium.id] ?? const [],
                  lightStates: _lightStates[tile.aquarium.id] ?? const {},
                  onToggleLight: (light) => _toggleLight(tile.aquarium, light),
                  onTemperatureTap: () =>
                      _openTemperatureChart(tile.aquarium),
                ),
              );
            },
          );
        },
      ),
      floatingActionButtonLocation:
          const _StaticFabLocation(bottomMargin: 60.0, rightMargin: 60.0),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _pushAndRefresh(AquariumFormScreen(db: widget.db)),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _AquariumTile extends StatelessWidget {
  final AquariumTileData tile;
  final double? temperature;
  final List<AquariumLight> lights;
  final Map<String, bool> lightStates;
  final ValueChanged<AquariumLight> onToggleLight;
  final VoidCallback onTemperatureTap;

  const _AquariumTile({
    required this.tile,
    this.temperature,
    this.lights = const [],
    this.lightStates = const {},
    required this.onToggleLight,
    required this.onTemperatureTap,
  });

  String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Widget _lightIcon(BuildContext context, AquariumLight l) {
    final cs = Theme.of(context).colorScheme;
    final isOn = lightStates[l.id] == true;

    final icon = Tooltip(
      message: isOn ? '${l.lightType}: включён' : '${l.lightType}: выключен',
      child: Icon(
        isOn ? Icons.lightbulb : Icons.lightbulb_outline,
        size: 36,
        color: isOn ? Colors.amber : cs.outline,
      ),
    );

    return GestureDetector(
      onTap: () => onToggleLight(l),
      behavior: HitTestBehavior.opaque,
      child: Padding(padding: const EdgeInsets.all(2), child: icon),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final a = tile.aquarium;
    final launch = a.launchDate;

    Widget temperatureWidget;
    if (temperature != null) {
      temperatureWidget = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTemperatureTap,
        child: Text(
          '${temperature!.toStringAsFixed(1)}°C',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: colorScheme.primary,
            height: 1.0,
          ),
        ),
      );
    } else if (a.haTempEntityId != null && a.haTempEntityId!.isNotEmpty) {
      temperatureWidget = Text(
        '--.- °C',
        style: TextStyle(fontSize: 12, color: colorScheme.outline),
      );
    } else {
      temperatureWidget = const SizedBox.shrink();
    }

    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colorScheme.surfaceContainerHighest,
                  colorScheme.surface,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${a.volume} л',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                        height: 1.0,
                      ),
                    ),
                    temperatureWidget,
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${_fmtNum(a.lengthCm)}×'
                  '${_fmtNum(a.widthCm)}×'
                  '${_fmtNum(a.heightCm)} см',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (lights.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      for (final l in lights)
                        Padding(
                          padding: const EdgeInsets.only(left: 2),
                          child: _lightIcon(context, l),
                        ),
                    ],
                  ),
                ],
                const Spacer(),
                // Сначала последняя активность, затем дата запуска.
                if (tile.lastActivity != null) ...[
                  Text(
                    'Активность: ${_formatShortDateTime(tile.lastActivity!)}',
                    style: TextStyle(
                      fontSize: 10,
                      color: colorScheme.outline,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Row(
                  children: [
                    Icon(
                      Icons.play_circle_outline,
                      size: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      launch != null
                          ? 'Запущен ${_formatShortDate(launch)}'
                          : 'Дата не указана',
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatShortDate(DateTime d) {
    final day = d.day.toString().padLeft(2, '0');
    final month = d.month.toString().padLeft(2, '0');
    final year = d.year.toString().substring(2);
    return '$day.$month.$year';
  }

  String _formatShortDateTime(DateTime d) {
    final day = d.day.toString().padLeft(2, '0');
    final month = d.month.toString().padLeft(2, '0');
    final hour = d.hour.toString().padLeft(2, '0');
    final minute = d.minute.toString().padLeft(2, '0');
    return '$day.$month $hour:$minute';
  }
}

class _StaticFabLocation extends FloatingActionButtonLocation {
  final double bottomMargin;
  final double rightMargin;

  const _StaticFabLocation({
    this.bottomMargin = 60.0,
    this.rightMargin = 60.0,
  });

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final fabSize = scaffoldGeometry.floatingActionButtonSize;
    final dx =
        scaffoldGeometry.scaffoldSize.width - fabSize.width - rightMargin;
    final dy =
        scaffoldGeometry.scaffoldSize.height - fabSize.height - bottomMargin;
    return Offset(dx, dy);
  }

  @override
  String toString() =>
      '_StaticFabLocation(bottomMargin: $bottomMargin, rightMargin: $rightMargin)';
}