// lib/screens/home_screen.dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/app_database.dart';
import '../services/ui_refresh_signal.dart';
import '../services/ha_service.dart';
import '../services/sls_service.dart';
import '../services/sls_temperature_archive.dart';
import 'aquarium_detail_screen.dart';
import 'knowledge_base_screen.dart';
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
  /// Порядок плиток (id аквариумов), сохранённый пользователем
  /// перетаскиванием. null — порядок ещё не загружен/не задан.
  static const _kTileOrder = 'home_tile_order';

  Map<String, double?> _temperatures = {};
  Map<String, List<AquariumLight>> _lights = {};
  Map<String, Map<String, bool>> _lightStates = {};

  /// Последняя отправленная команда света (по id светильника):
  /// состояние, время и бэкенд. Пока кэш шлюза не обновился после
  /// команды, иконка показывает команду, а не устаревшее чтение.
  final Map<String, ({bool state, DateTime at, bool sls})> _lastCommand = {};

  /// Сколько после команды доверяем ей, а не чтению кэша шлюза.
  static const _commandGrace = Duration(seconds: 15);

  /// Периодический опрос состояний, пока главный экран открыт:
  /// чтобы иконки света реагировали на срабатывание расписания (cron).
  Timer? _pollTimer;
  AppLifecycleListener? _lifecycle;
  bool _refreshInFlight = false;

  /// Кэш последних температур и состояний света — для мгновенного
  /// показа при старте, пока сеть ещё не ответила.
  static const _kTempCache = 'smart_temp_cache';
  static const _kLightCache = 'smart_light_cache';
  String? _globalHaUrl;
  String? _globalHaToken;
  String? _globalSlsUrl;
  String? _globalSlsToken;
  bool _isRefreshing = false;
  late final Stream<List<AquariumTileData>> _tilesStream;
  List<String>? _tileOrder;
  List<AquariumTileData> _latestTiles = const [];

  @override
  void initState() {
    super.initState();
    _tilesStream = widget.db.watchTiles();
    UiRefreshSignal.instance.addListener(_onExternalRefresh);
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() => _tileOrder = prefs.getStringList(_kTileOrder));
    });
    // Мгновенно показываем последние значения из кэша, сеть обновит
    // их тихим фоновым опросом следом.
    _loadCachedStates();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshHaStates(silent: true);
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _refreshHaStates(silent: true);
    });
    _lifecycle = AppLifecycleListener(onResume: () {
      if (mounted) _refreshHaStates(silent: true);
    });
  }

  /// Накладывает сохранённый порядок на список из БД: сначала плитки
  /// в сохранённой последовательности, новые аквариумы — в конец.
  List<AquariumTileData> _orderedTiles(List<AquariumTileData> tiles) {
    final order = _tileOrder;
    if (order == null) return tiles;
    final byId = {for (final t in tiles) t.aquarium.id: t};
    final result = <AquariumTileData>[];
    for (final id in order) {
      final t = byId.remove(id);
      if (t != null) result.add(t);
    }
    result.addAll(byId.values);
    return result;
  }

  /// Переставляет плитку с позиции from на позицию to и запоминает
  /// новый порядок.
  Future<void> _moveTile(int from, int to) async {
    final tiles = _orderedTiles(_latestTiles);
    if (from == to ||
        from < 0 ||
        from >= tiles.length ||
        to < 0 ||
        to >= tiles.length) {
      return;
    }
    final moved = [...tiles];
    moved.insert(to, moved.removeAt(from));
    final ids = moved.map((t) => t.aquarium.id).toList();
    setState(() => _tileOrder = ids);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kTileOrder, ids);
  }

  /// Копия плитки, летяющая за пальцем при перетаскивании: размер
  /// совпадает с ячейкой сетки (2 колонки, отступы 12, промежуток 12).
  Widget _dragFeedback(BuildContext ctx, Widget child) {
    final tileW = (MediaQuery.of(ctx).size.width - 24 - 12) / 2;
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: tileW,
        height: tileW / 0.85,
        child: child,
      ),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _lifecycle?.dispose();
    UiRefreshSignal.instance.removeListener(_onExternalRefresh);
    super.dispose();
  }

  /// Мгновенный показ последних значений при старте: температуры и
  /// состояния света из локального кэша, список светильников из БД.
  /// Сеть обновит их тихим фоновым опросом следом.
  Future<void> _loadCachedStates() async {
    final prefs = await SharedPreferences.getInstance();
    final temps = <String, double?>{};
    final lightCache = <String, bool>{};
    try {
      final t = jsonDecode(prefs.getString(_kTempCache) ?? '{}');
      if (t is Map) {
        t.forEach((k, v) => temps[k.toString()] = (v as num?)?.toDouble());
      }
      final l = jsonDecode(prefs.getString(_kLightCache) ?? '{}');
      if (l is Map) {
        l.forEach((k, v) => lightCache[k.toString()] = v == true);
      }
    } catch (_) {
      // битый кэш игнорируем
    }

    final tiles = await widget.db.tilesOnce();
    final lightsMap = <String, List<AquariumLight>>{};
    final statesMap = <String, Map<String, bool>>{};
    for (final tile in tiles) {
      final a = tile.aquarium;
      if (a.smartBackend == 'off') continue;
      final ls = await widget.db.lightsOf(a.id);
      final bound = ls.where((l) {
        final b = a.smartBackend == 'sls' ? l.slsDev : l.haSwitchEntityId;
        return (b ?? '').trim().isNotEmpty;
      }).toList();
      if (bound.isNotEmpty) lightsMap[a.id] = bound;
      for (final l in bound) {
        final s = lightCache[l.id];
        if (s != null) statesMap.putIfAbsent(a.id, () => {})[l.id] = s;
      }
    }
    if (!mounted) return;
    setState(() {
      _temperatures = temps;
      _lights = lightsMap;
      _lightStates = statesMap;
    });
  }

  /// Сохраняет текущие температуры и состояния света в локальный кэш.
  void _writeStatesCache() {
    final flat = <String, bool>{};
    for (final m in _lightStates.values) {
      flat.addAll(m);
    }
    final tempsJson = jsonEncode(_temperatures);
    final lightsJson = jsonEncode(flat);
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(_kTempCache, tempsJson);
      prefs.setString(_kLightCache, lightsJson);
    });
  }

  void _onExternalRefresh() {
    if (!mounted) return;
    _refreshHaStates();
  }

  String? _resolve(String? local, String? global) =>
      HaService.effective(local, global);

  Future<void> _refreshHaStates({bool silent = false}) async {
    if (_refreshInFlight) return;
    _refreshInFlight = true;
    // Фоновый опрос (таймер/возврат в приложение) идёт без видимого
    // индикатора — иначе экран «моргает» обновлением каждые 30 с.
    if (!silent) setState(() => _isRefreshing = true);

    try {
      _globalHaUrl = await widget.db.getMeta('haBaseUrl');
      _globalHaToken = await widget.db.getMeta('haToken');
      _globalSlsUrl = await widget.db.getMeta('slsBaseUrl');
      _globalSlsToken = await widget.db.getMeta('slsToken');

      final tilesSnapshot = await widget.db.tilesOnce();

      final temps = <String, double?>{};
      final lightsMap = <String, List<AquariumLight>>{};
      final statesMap = <String, Map<String, bool>>{};

      final pending = <Future<void>>[];

      for (final tile in tilesSnapshot) {
        final a = tile.aquarium;
        if (a.smartBackend == 'off') continue;
        final isSls = a.smartBackend == 'sls';

        final url = isSls
            ? _resolve(a.slsBaseUrl, _globalSlsUrl)
            : _resolve(a.haBaseUrl, _globalHaUrl);
        final token = isSls
            ? _resolve(a.slsToken, _globalSlsToken)
            : _resolve(a.haAccessToken, _globalHaToken);
        final hasConnection = url != null &&
            url.isNotEmpty &&
            token != null &&
            token.isNotEmpty;

        // Светильники — для всех аквариумов (привязка своего бэкенда).
        final lights = await widget.db.lightsOf(a.id);
        final boundLights = lights.where((l) {
          final binding = isSls ? l.slsDev : l.haSwitchEntityId;
          return (binding ?? '').trim().isNotEmpty;
        }).toList();
        if (boundLights.isNotEmpty) lightsMap[a.id] = boundLights;

        if (!hasConnection) continue;

        // HTTP-запросы выполняем параллельно: последовательный опрос
        // с таймаутом 10 с блокировал экран при недоступном сервере.
        final tempDev = (isSls ? a.slsTempDev : a.haTempEntityId)?.trim();
        if (tempDev != null && tempDev.isNotEmpty) {
          pending.add(
            (isSls
                    ? SlsService.fetchTemperature(
                        a,
                        fallbackUrl: _globalSlsUrl,
                        fallbackToken: _globalSlsToken,
                      )
                    : HaService.fetchTemperature(
                        a,
                        fallbackUrl: _globalHaUrl,
                        fallbackToken: _globalHaToken,
                      ))
                .then((t) async {
              if (t != null) {
                temps[a.id] = t;
                if (isSls) {
                  // Текущее показание — тоже в архив (плотнее сетка,
                  // пока приложение открыто).
                  await widget.db.mergeTemperatureReadings(
                    a.id,
                    [(time: DateTime.now(), value: t)],
                  );
                }
              }
            }),
          );
          if (isSls) {
            // Забираем кольцевой буфер логгера шлюза в архив приложения.
            pending.add(() async {
              try {
                await SlsTemperatureArchive.syncFromGateway(
                    widget.db, a, url, token);
              } catch (e) {
                debugPrint('SLS: архив температуры недоступен: $e');
              }
            }());
          }
        }

        for (final l in boundLights) {
          final binding = (isSls ? l.slsDev : l.haSwitchEntityId)!.trim();
          pending.add(
            (isSls
                    ? SlsService.fetchSwitchState(url, token, binding,
                        stateName: l.slsChannel)
                    : HaService.fetchSwitchState(url, token, binding))
                .then((s) {
              if (s != null) {
                statesMap.putIfAbsent(a.id, () => {})[l.id] = s;
              }
            }),
          );
        }
      }

      await Future.wait(pending);

      if (!mounted) return;

      // Иконки света: не затираем свежую команду устаревшим чтением
      // кэша шлюза и не сбрасываем иконку при пустом чтении.
      final now = DateTime.now();
      final newStates = <String, Map<String, bool>>{};
      for (final entry in lightsMap.entries) {
        final aqId = entry.key;
        for (final l in entry.value) {
          final read = statesMap[aqId]?[l.id];
          final cmd = _lastCommand[l.id];
          final bool? value;
          if (cmd != null &&
              cmd.sls &&
              now.difference(cmd.at) < _commandGrace) {
            // Кэш шлюза отстаёт после команды — показываем команду.
            value = cmd.state;
          } else {
            value = read ?? _lightStates[aqId]?[l.id] ?? cmd?.state;
          }
          if (value != null) {
            newStates.putIfAbsent(aqId, () => {})[l.id] = value;
          }
        }
      }

      setState(() {
        // Не затираем кэш температур при неудачном чтении датчика.
        _temperatures = {..._temperatures, ...temps};
        _lights = lightsMap;
        _lightStates = newStates;
        _isRefreshing = false;
      });
      _writeStatesCache();
    } catch (e) {
      debugPrint('Ошибка обновления состояний HA: $e');
      if (!mounted) return;
      setState(() => _isRefreshing = false);
    } finally {
      _refreshInFlight = false;
    }
  }

  Future<void> _toggleLight(Aquarium a, AquariumLight light) async {
    final isSls = a.smartBackend == 'sls';
    final entityId =
        (isSls ? light.slsDev : light.haSwitchEntityId)?.trim();
    if (entityId == null || entityId.isEmpty) return;

    final url = isSls
        ? _resolve(a.slsBaseUrl, _globalSlsUrl)
        : _resolve(a.haBaseUrl, _globalHaUrl);
    final token = isSls
        ? _resolve(a.slsToken, _globalSlsToken)
        : _resolve(a.haAccessToken, _globalHaToken);

    if (url == null || token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isSls
              ? 'Не настроен SLS-шлюз'
              : 'Не настроен сервер Home Assistant'),
        ),
      );
      return;
    }

    // Текущее состояние: прочитанное с сервера, иначе последняя
    // отправленная команда, иначе «выключено».
    final current = _lightStates[a.id]?[light.id] ??
        _lastCommand[light.id]?.state ??
        false;
    final target = !current;

    setState(() {
      _lightStates.putIfAbsent(a.id, () => {})[light.id] = target;
    });
    _lastCommand[light.id] =
        (state: target, at: DateTime.now(), sls: isSls);

    // Всегда явное ON/OFF (не TOGGLE): повтор команды идемпотентен,
    // поэтому каскад GET→POST→Lua не переключает свет дважды.
    final ok = isSls
        ? await SlsService.setSwitch(url, token, entityId, target,
            stateName: light.slsChannel)
        : await HaService.setSwitch(url, token, entityId, target);
    if (!ok && mounted) {
      setState(() {
        _lightStates[a.id]?[light.id] = current;
      });
      _lastCommand[light.id] =
          (state: current, at: DateTime.now(), sls: isSls);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось переключить «${light.lightType}»')),
      );
    }
    // Кэш сразу отражает команду — при следующем старте иконка верна.
    if (mounted) _writeStatesCache();
  }

  Future<void> _openTemperatureChart(Aquarium aquarium) async {
    if (aquarium.smartBackend == 'off') return;
    final entityId = (aquarium.smartBackend == 'sls'
            ? aquarium.slsTempDev
            : aquarium.haTempEntityId)
        ?.trim();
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
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () =>
                _pushAndRefresh(KnowledgeBaseScreen(db: widget.db)),
            tooltip: 'База знаний',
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

          _latestTiles = snapshot.data ?? [];
          final tiles = _orderedTiles(_latestTiles);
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
              final tileWidget = _AquariumTile(
                tile: tile,
                temperature: _temperatures[tile.aquarium.id],
                lights: _lights[tile.aquarium.id] ?? const [],
                lightStates: _lightStates[tile.aquarium.id] ?? const {},
                onToggleLight: (light) => _toggleLight(tile.aquarium, light),
                onTemperatureTap: () =>
                    _openTemperatureChart(tile.aquarium),
              );
              // Долгое нажатие — перетаскивание плитки на другую ячейку
              // (порядок сохраняется), короткое — открытие аквариума.
              return DragTarget<int>(
                onWillAcceptWithDetails: (d) => d.data != index,
                onAcceptWithDetails: (d) => _moveTile(d.data, index),
                builder: (ctx, _, __) => LongPressDraggable<int>(
                  data: index,
                  onDragStarted: () => HapticFeedback.mediumImpact(),
                  feedback: _dragFeedback(ctx, tileWidget),
                  childWhenDragging:
                      Opacity(opacity: 0.3, child: tileWidget),
                  child: GestureDetector(
                    onTap: () => _pushAndRefresh(
                      AquariumDetailScreen(
                          db: widget.db, aquarium: tile.aquarium),
                    ),
                    child: tileWidget,
                  ),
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