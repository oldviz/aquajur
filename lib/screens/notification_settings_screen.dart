// lib/screens/notification_settings_screen.dart
import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../core/catalog.dart';
import '../core/notifications.dart';
import '../core/util.dart';
import '../database/app_database.dart';
import '../services/notification_scheduler.dart';
import '../services/notification_service.dart';
import '../services/reminder_engine.dart';

/// Человекочитаемая подпись правила.
String notificationRuleLabel(
  String category,
  String target,
  Map<String, String> testNames,
  Map<String, String> fertNames,
) {
  switch (category) {
    case NotificationCategory.maintenance:
      if (target == NotificationTarget.group) return 'Обслуживание (любое)';
      if (target == kWaterChangeType) return 'Подмена воды';
      return target;
    case NotificationCategory.tests:
      if (target == NotificationTarget.group) return 'Тесты (любой)';
      if (target == NotificationTarget.each) return 'Тесты (каждый отдельно)';
      return testNames[target] ?? target;
    case NotificationCategory.fertilizers:
      if (target == NotificationTarget.group) return 'Удобрения (любые)';
      return fertNames[target] ?? target;
    default:
      return target;
  }
}

/// Страница «Уведомления»: мастер-тумблер, время, глобальные умолчания
/// и список аквариумов с переопределениями.
class NotificationSettingsScreen extends StatefulWidget {
  final AppDatabase db;
  const NotificationSettingsScreen({super.key, required this.db});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  Map<String, String> _testNames = {};
  Map<String, String> _fertNames = {};

  @override
  void initState() {
    super.initState();
    _loadNames();
  }

  Future<void> _loadNames() async {
    final tests = await widget.db.select(widget.db.testTypes).get();
    final ferts = await widget.db.select(widget.db.fertilizerTypes).get();
    if (!mounted) return;
    setState(() {
      _testNames = {for (final t in tests) t.id: t.name};
      _fertNames = {for (final f in ferts) f.id: f.name};
    });
  }

  Future<void> _editRule(NotificationRule? existing) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _RuleEditorSheet(
        db: widget.db,
        existing: existing,
        aquariumId: null,
        testNames: _testNames,
        fertNames: _fertNames,
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _pickTime(NotificationService service) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: service.hour, minute: service.minute),
    );
    if (picked != null) {
      await service.setTime(picked.hour, picked.minute);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<NotificationService>();
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Уведомления')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 24 + MediaQuery.of(context).viewPadding.bottom),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Уведомления включены',
                style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Напоминания о подменах воды и тестах'),
            value: service.globalEnabled,
            onChanged: (v) async {
              await service.setGlobalEnabled(v);
              if (v && context.mounted) {
                await context
                    .read<NotificationScheduler>()
                    .requestPermissions();
              }
            },
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.schedule, color: cs.primary),
            title: const Text('Время напоминаний'),
            subtitle: Text(
              '${service.hour.toString().padLeft(2, '0')}:'
              '${service.minute.toString().padLeft(2, '0')}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickTime(service),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () =>
                    context.read<NotificationScheduler>().sendTestNotification(),
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Проверить уведомление'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    context.read<NotificationScheduler>().scheduleTestAlarm(),
                icon: const Icon(Icons.alarm, size: 18),
                label: const Text('Тест будильника (+1 мин)'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Интервал — в днях после последнего действия; напоминание '
            'приходит в указанное время суток. Для аквариума без тестов '
            'срок считается от даты его создания.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          _sectionHeader(cs, 'Ближайшие срабатывания'),
          const SizedBox(height: 8),
          // Диагностика обновляется после каждого завершённого
          // перепланирования: иначе счётчик читается в момент отмены
          // будильников и застаивается на нуле до перезахода на экран.
          ValueListenableBuilder<int>(
            valueListenable:
                context.read<NotificationScheduler>().scheduleRevision,
            builder: (context, _, __) => FutureBuilder<int>(
              future: context.read<NotificationScheduler>().pendingAlarmCount(),
              builder: (context, snap) {
                final n = snap.data;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    n == null
                        ? 'Будильников в системе: …'
                        : 'Будильников зарегистрировано в системе: $n',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: (n ?? 0) > 0 ? cs.primary : cs.error,
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Часовой пояс планировщика: '
              '${context.read<NotificationScheduler>().timezoneName}',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
          ValueListenableBuilder<int>(
            valueListenable:
                context.read<NotificationScheduler>().scheduleRevision,
            builder: (context, _, __) => FutureBuilder<List<ReminderDue>>(
              future: service.computeDueReminders(),
              builder: (context, snap) {
                if (!service.globalEnabled) {
                  return _hint(cs, 'Уведомления выключены — ничего не запланировано.');
                }
                final dues = snap.data ?? [];
                if (dues.isEmpty) {
                  return _hint(cs, 'Нет активных напоминаний.');
                }
                final now = DateTime.now();
                return Column(
                  children: [
                    for (final d in dues)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${d.aquariumName} · ${d.label}',
                                style: TextStyle(
                                    fontSize: 12, color: cs.onSurface),
                              ),
                            ),
                            Text(
                              _fmt(nextReminderOccurrence(
                                  d.dueDate, service.hour, service.minute, now)),
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: cs.primary),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          // Запасы: ближайшие срабатывания по срокам годности.
          ValueListenableBuilder<int>(
            valueListenable:
                context.read<NotificationScheduler>().scheduleRevision,
            builder: (context, _, __) => FutureBuilder<List<SupplyDue>>(
              future: service.computeSupplyReminders(),
              builder: (context, snap) {
                final dues = snap.data ?? [];
                if (!service.globalEnabled || dues.isEmpty) {
                  return const SizedBox.shrink();
                }
                final now = DateTime.now();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 8),
                    Text(
                      'Запасы',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final d in dues)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${d.name} · ${d.offsetDays == 0 ? 'истёк' : 'за ${d.offsetDays} дн'}',
                                style: TextStyle(
                                    fontSize: 12, color: cs.onSurface),
                              ),
                            ),
                            Text(
                              _fmt(nextReminderOccurrence(
                                  d.anchor, service.hour, service.minute, now)),
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: cs.primary),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          _sectionHeader(cs, 'По умолчанию (для всех аквариумов)'),
          const SizedBox(height: 8),
          StreamBuilder<List<NotificationRule>>(
            stream: widget.db.watchGlobalRules(),
            builder: (context, snap) {
              final rules = snap.data ?? [];
              if (rules.isEmpty) {
                return _hint(cs, 'Правил нет. Добавьте первое.');
              }
              return Column(
                children: [
                  for (final r in rules)
                    _RuleCard(
                      rule: r,
                      label: notificationRuleLabel(
                          r.category, r.target, _testNames, _fertNames),
                      overridden: false,
                      onToggle: (v) => widget.db.saveRule(
                        r.toCompanion(true).copyWith(
                              enabled: Value(v),
                              updatedAt: Value(DateTime.now()),
                            ),
                      ),
                      onEdit: () => _editRule(r),
                      onDelete: () => widget.db.softDeleteRule(r.id),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _editRule(null),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Добавить правило'),
            ),
          ),
          const SizedBox(height: 16),
          _sectionHeader(cs, 'По аквариумам'),
          const SizedBox(height: 8),
          StreamBuilder<List<Aquarium>>(
            stream: (widget.db.select(widget.db.aquariums)
                  ..where((t) => t.deleted.equals(false)))
                .watch(),
            builder: (context, snap) {
              final aquariums = snap.data ?? [];
              if (aquariums.isEmpty) {
                return _hint(cs, 'Аквариумов пока нет.');
              }
              return Column(
                children: [
                  for (final aq in aquariums)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(aq.name,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${aq.volume} л'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: service.aquariumEnabled(aq.id),
                              onChanged: (v) =>
                                  service.setAquariumEnabled(aq.id, v),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AquariumNotificationScreen(
                              db: widget.db,
                              aquarium: aq,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(ColorScheme cs, String title) => Row(
        children: [
          Expanded(
            child: Text(title,
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: cs.primary)),
          ),
        ],
      );

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _hint(ColorScheme cs, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(text,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      );
}

/// Переопределения напоминаний для конкретного аквариума.
class AquariumNotificationScreen extends StatefulWidget {
  final AppDatabase db;
  final Aquarium aquarium;
  const AquariumNotificationScreen({
    super.key,
    required this.db,
    required this.aquarium,
  });

  @override
  State<AquariumNotificationScreen> createState() =>
      _AquariumNotificationScreenState();
}

class _AquariumNotificationScreenState
    extends State<AquariumNotificationScreen> {
  Map<String, String> _testNames = {};
  Map<String, String> _fertNames = {};

  @override
  void initState() {
    super.initState();
    _loadNames();
  }

  Future<void> _loadNames() async {
    final tests = await widget.db.select(widget.db.testTypes).get();
    final ferts = await widget.db.select(widget.db.fertilizerTypes).get();
    if (!mounted) return;
    setState(() {
      _testNames = {for (final t in tests) t.id: t.name};
      _fertNames = {for (final f in ferts) f.id: f.name};
    });
  }

  Future<void> _editRule(NotificationRule? existing) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => _RuleEditorSheet(
        db: widget.db,
        existing: existing,
        aquariumId: widget.aquarium.id,
        testNames: _testNames,
        fertNames: _fertNames,
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<NotificationService>();
    final cs = Theme.of(context).colorScheme;
    final aid = widget.aquarium.id;

    return Scaffold(
      appBar: AppBar(title: Text(widget.aquarium.name)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 24 + MediaQuery.of(context).viewPadding.bottom),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Уведомления для аквариума',
                style: TextStyle(fontWeight: FontWeight.w600)),
            value: service.aquariumEnabled(aid),
            onChanged: (v) => service.setAquariumEnabled(aid, v),
          ),
          const SizedBox(height: 8),
          Text(
            'Правила наследуются из умолчаний. Измените интервал, '
            'выключите или добавьте своё — это повлияет только на '
            'этот аквариум.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          StreamBuilder<List<NotificationRule>>(
            stream: widget.db.watchEffectiveRules(aid, includeDisabled: true),
            builder: (context, snap) {
              final rules = snap.data ?? [];
              if (rules.isEmpty) {
                return _hint(cs, 'Правил нет.');
              }
              return Column(
                children: [
                  for (final r in rules)
                    _RuleCard(
                      rule: r,
                      label: notificationRuleLabel(
                          r.category, r.target, _testNames, _fertNames),
                      overridden: r.aquariumId != null,
                      onToggle: (v) => _saveOverride(r, enabled: v),
                      onEdit: () => _editRule(r),
                      onReset: r.aquariumId != null
                          ? () => widget.db.softDeleteRule(r.id)
                          : null,
                      onDelete: r.aquariumId != null
                          ? () => widget.db.softDeleteRule(r.id)
                          : null,
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _editRule(null),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Добавить правило'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveOverride(NotificationRule base, {required bool enabled}) {
    final isOverride = base.aquariumId != null;
    return widget.db.saveRule(NotificationRulesCompanion.insert(
      id: isOverride ? base.id : newId(),
      aquariumId: Value(widget.aquarium.id),
      category: base.category,
      target: base.target,
      intervalDays: base.intervalDays,
      thresholdPercent: Value(base.thresholdPercent),
      enabled: Value(enabled),
      updatedAt: DateTime.now(),
    ));
  }

  Widget _hint(ColorScheme cs, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(text,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
      );
}

/// Карточка правила с тумблером и меню действий.
class _RuleCard extends StatelessWidget {
  final NotificationRule rule;
  final String label;
  final bool overridden;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback? onReset;
  final VoidCallback? onDelete;

  const _RuleCard({
    required this.rule,
    required this.label,
    required this.overridden,
    required this.onToggle,
    required this.onEdit,
    this.onReset,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isWater = rule.category == NotificationCategory.maintenance &&
        rule.target == kWaterChangeType;
    final subtitle = StringBuffer('через ${rule.intervalDays} дн');
    if (isWater) subtitle.write(' · порог ${rule.thresholdPercent.round()}%');
    if (overridden) subtitle.write(' · изменено');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle.toString()),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(value: rule.enabled, onChanged: onToggle),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (v) {
                switch (v) {
                  case 'edit':
                    onEdit();
                    break;
                  case 'reset':
                    onReset?.call();
                    break;
                  case 'delete':
                    onDelete?.call();
                    break;
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Изменить')),
                if (onReset != null)
                  const PopupMenuItem(
                      value: 'reset', child: Text('Сбросить к умолчанию')),
                if (onDelete != null)
                  const PopupMenuItem(value: 'delete', child: Text('Удалить')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Редактор правила (добавление/изменение). Категория и цель
/// фиксируются при редактировании существующего правила.
class _RuleEditorSheet extends StatefulWidget {
  final AppDatabase db;
  final NotificationRule? existing;
  final String? aquariumId;
  final Map<String, String> testNames;
  final Map<String, String> fertNames;

  const _RuleEditorSheet({
    required this.db,
    required this.existing,
    required this.aquariumId,
    required this.testNames,
    required this.fertNames,
  });

  @override
  State<_RuleEditorSheet> createState() => _RuleEditorSheetState();
}

class _RuleEditorSheetState extends State<_RuleEditorSheet> {
  late String _category;
  late String _target;
  late TextEditingController _interval;
  late TextEditingController _threshold;
  late bool _enabled;

  bool get _locked => widget.existing != null;
  bool get _isWater =>
      _category == NotificationCategory.maintenance &&
      _target == kWaterChangeType;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _category = e?.category ?? NotificationCategory.maintenance;
    _target = e?.target ?? kWaterChangeType;
    _interval = TextEditingController(text: '${e?.intervalDays ?? 7}');
    _threshold =
        TextEditingController(text: '${e?.thresholdPercent.round() ?? 30}');
    _enabled = e?.enabled ?? true;
  }

  @override
  void dispose() {
    _interval.dispose();
    _threshold.dispose();
    super.dispose();
  }

  List<DropdownMenuItem<String>> _targetItems() {
    switch (_category) {
      case NotificationCategory.maintenance:
        return [
          const DropdownMenuItem(
              value: NotificationTarget.group, child: Text('Любое обслуживание')),
          for (final t in Catalog.maintenanceTypes)
            DropdownMenuItem(value: t, child: Text(t)),
        ];
      case NotificationCategory.tests:
        return [
          const DropdownMenuItem(
              value: NotificationTarget.group, child: Text('Любой тест')),
          const DropdownMenuItem(
              value: NotificationTarget.each, child: Text('Каждый тест отдельно')),
          for (final e in widget.testNames.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ];
      case NotificationCategory.fertilizers:
        return [
          const DropdownMenuItem(
              value: NotificationTarget.group, child: Text('Любое удобрение')),
          for (final e in widget.fertNames.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ];
      default:
        return [];
    }
  }

  Future<void> _save() async {
    final interval = int.tryParse(_interval.text.trim());
    if (interval == null || interval <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Интервал должен быть положительным числом')),
      );
      return;
    }
    final threshold = double.tryParse(_threshold.text.trim()) ?? 30;
    final e = widget.existing;
    final reuseId = e != null && e.aquariumId == widget.aquariumId;

    await widget.db.saveRule(NotificationRulesCompanion.insert(
      id: reuseId ? e.id : newId(),
      aquariumId: Value(widget.aquariumId),
      category: _category,
      target: _target,
      intervalDays: interval,
      thresholdPercent: Value(threshold),
      enabled: Value(_enabled),
      updatedAt: DateTime.now(),
    ));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        // Клавиатура + системная навигация, чтобы кнопка не уходила
        // под навигационные кнопки Android.
        bottom: mq.viewInsets.bottom + mq.viewPadding.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existing == null ? 'Новое правило' : 'Изменить правило',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w700, color: cs.onSurface),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                  labelText: 'Категория', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(
                    value: NotificationCategory.maintenance,
                    child: Text('Обслуживание')),
                DropdownMenuItem(
                    value: NotificationCategory.tests, child: Text('Тесты')),
                DropdownMenuItem(
                    value: NotificationCategory.fertilizers,
                    child: Text('Удобрения')),
              ],
              onChanged: _locked
                  ? null
                  : (v) {
                      if (v == null) return;
                      setState(() {
                        _category = v;
                        _target = v == NotificationCategory.maintenance
                            ? kWaterChangeType
                            : NotificationTarget.group;
                      });
                    },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _target,
              decoration: const InputDecoration(
                  labelText: 'Событие', border: OutlineInputBorder()),
              items: _targetItems(),
              onChanged: _locked
                  ? null
                  : (v) {
                      if (v != null) setState(() => _target = v);
                    },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _interval,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Напомнить через (дней)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_isWater) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _threshold,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Порог замены воды (%)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Включено'),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _save,
                child: const Text('Сохранить'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}