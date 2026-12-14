import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

class EventTabView<T> extends StatefulWidget {
  final List<T> items;
  final DateTime Function(T item) getDate;
  
  // Функция для получения метки элемента (для сортировки по алфавиту в режиме "по дням")
  final String Function(T item) getItemLabel; 
  
  final Widget Function(BuildContext context, T item) itemBuilder;
  final String emptyMessage;
  final bool showAll;
  final ValueChanged<bool> onShowAllChanged;
  
  // Если true, в режиме "По дням" сортируем по дате (новые сверху), игнорируя getItemLabel.
  final bool sortByDateInDailyView;

  /// Принудительная дата для навигации.
  /// Если задан, виджет переключится на эту дату сразу после создания или обновления.
  /// Родитель должен сбросить это значение в null после применения, чтобы избежать повторных срабатываний.
  final DateTime? forcedDate;

  /// Колбэк «поделиться записями за выбранный день». Если задан,
  /// в шапке навигации (в режиме одного дня) появляется кнопка.
  final void Function(DateTime day)? onShareDay;

  const EventTabView({
    super.key,
    required this.items,
    required this.getDate,
    required this.getItemLabel,
    required this.itemBuilder,
    this.emptyMessage = 'Записей пока нет',
    required this.showAll,
    required this.onShowAllChanged,
    this.sortByDateInDailyView = false,
    this.forcedDate,
    this.onShareDay,
  });

  @override
  State<EventTabView<T>> createState() => _EventTabViewState<T>();
}

class _EventTabViewState<T> extends State<EventTabView<T>> {
  DateTime? _selectedDate;
  int _pageIndex = 0;

  // Кэш сортировки и дат: пересчитываем только при изменении данных,
  // иначе каждый скролл и rebuild сортируют весь список заново.
  late List<T> _sorted;
  late List<DateTime> _dates;
  
  static const int _pageSize = 50; 
  bool _isLoadingMore = false;

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  void initState() {
    super.initState();
    _recompute();
    // Инициализация даты выбора
    if (widget.forcedDate != null) {
      _selectedDate = widget.forcedDate;
    } else {
      _autoSelectLatestDate();
    }
  }

  @override
  void didUpdateWidget(EventTabView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.items, widget.items) ||
        oldWidget.showAll != widget.showAll ||
        oldWidget.sortByDateInDailyView != widget.sortByDateInDailyView) {
      _recompute();
    }

    // 1. Обработка принудительной смены даты
    // Сравниваем новую forcedDate со старой. Если они различаются (и новая не null), применяем переход.
    if (widget.forcedDate != null && widget.forcedDate != oldWidget.forcedDate) {
       setState(() {
         _selectedDate = widget.forcedDate;
         _pageIndex = 0; // Сброс пагинации при смене даты
       });
    }
    
    // 2. Обработка смены режима Show All
    if (oldWidget.showAll != widget.showAll) {
      _pageIndex = 0;
      setState(() {});
    }
    
    // 3. Если список изменился (добавились записи), а мы не находимся на конкретной дате (null),
    // то автоматически выбираем самую свежую.
    // Но если _selectedDate уже установлена пользователем или forcedDate, не трогаем её,
    // кроме случая, когда выбранной даты больше нет в списке.
    if (_selectedDate == null) {
       _autoSelectLatestDate();
    } else {
       // Проверяем, существует ли еще выбранная дата в новом списке
       final dates = _availableDates;
       if (!dates.any((d) => _sameDay(d, _selectedDate!))) {
          // Даты нет, переключаемся на самую свежую доступную
          _autoSelectLatestDate();
       }
    }
  }

  void _autoSelectLatestDate() {
    if (widget.items.isNotEmpty) {
      final dates = _availableDates;
      if (dates.isNotEmpty) {
        _selectedDate = dates.first; // Самая свежая дата
      }
    }
  }

  void _recompute() {
    final list = List<T>.from(widget.items);
    if (widget.showAll || widget.sortByDateInDailyView) {
      // По дате (новые сверху)
      list.sort((a, b) => widget.getDate(b).compareTo(widget.getDate(a)));
    } else {
      // По алфавиту метки
      list.sort((a, b) {
        final labelA = widget.getItemLabel(a).toLowerCase();
        final labelB = widget.getItemLabel(b).toLowerCase();
        return labelA.compareTo(labelB);
      });
    }
    _sorted = list;

    final set = <DateTime>{};
    for (final item in widget.items) {
      final d = widget.getDate(item);
      set.add(DateTime(d.year, d.month, d.day));
    }
    _dates = set.toList()..sort((a, b) => b.compareTo(a));
  }

  List<T> get _sortedItems => _sorted;

  List<DateTime> get _availableDates => _dates;

  void _goOlder() {
    setState(() {
      if (widget.showAll) {
        _pageIndex++;
      } else {
        final dates = _availableDates;
        final idx = dates.indexWhere((d) => _sameDay(d, _selectedDate!));
        if (idx >= 0 && idx < dates.length - 1) {
          _selectedDate = dates[idx + 1];
        }
      }
    });
  }

  void _goNewer() {
    setState(() {
      if (widget.showAll) {
        if (_pageIndex > 0) _pageIndex--;
      } else {
        final dates = _availableDates;
        final idx = dates.indexWhere((d) => _sameDay(d, _selectedDate!));
        if (idx > 0) {
          _selectedDate = dates[idx - 1];
        }
      }
    });
  }

  bool get _canGoOlder {
    if (widget.showAll) {
      return (_pageIndex + 1) * _pageSize < _sortedItems.length;
    } else {
      if (_selectedDate == null) return false;
      final dates = _availableDates;
      final idx = dates.indexWhere((d) => _sameDay(d, _selectedDate!));
      return idx >= 0 && idx < dates.length - 1;
    }
  }

  bool get _canGoNewer {
    if (widget.showAll) {
      return _pageIndex > 0;
    } else {
      if (_selectedDate == null) return false;
      final dates = _availableDates;
      final idx = dates.indexWhere((d) => _sameDay(d, _selectedDate!));
      return idx > 0;
    }
  }

  String get _headerTitle {
    if (widget.showAll) {
      final total = _sortedItems.length;
      if (total == 0) return 'Нет записей';
      
      final start = _pageIndex * _pageSize + 1;
      final end = (start + _pageSize - 1).clamp(0, total);
      
      if (start == end) {
        return '$start / $total';
      }
      return '$start-$end / $total';
    } else {
      if (_selectedDate == null) return '';
      return DateFormat('dd.MM.yyyy').format(_selectedDate!);
    }
  }

  Future<void> _pickDate(BuildContext context) async {
    final dates = _availableDates;
    if (dates.isEmpty) return;

    final currentHour = _selectedDate?.hour ?? 12;
    final currentMinute = _selectedDate?.minute ?? 0;

    final firstDate = dates.last;
    final lastDate = dates.first;

    final picked = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        content: SizedBox(
          width: 320,
          height: 340,
          child: CalendarDatePicker(
            initialDate: _selectedDate ?? lastDate,
            firstDate: firstDate,
            lastDate: lastDate,
            selectableDayPredicate: (day) => dates.any((d) => _sameDay(d, day)),
            onDateChanged: (date) => Navigator.of(ctx).pop(date),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
        ],
      ),
    );

    if (picked != null) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          currentHour,
          currentMinute,
        );
      });
    }
  }

  Widget _buildDaySeparator(DateTime day, Color color) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Center(
          child: Text(
            DateFormat('dd.MM.yyyy').format(day),
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 17,
            ),
          ),
        ),
      );

  bool _onScrollNotification(ScrollNotification notification) {
    if (!widget.showAll || _isLoadingMore) return false;

    if (notification.metrics.pixels >= notification.metrics.maxScrollExtent) {
      if ((_pageIndex + 1) * _pageSize < _sortedItems.length) {
        setState(() {
          _isLoadingMore = true;
          _pageIndex++;
        });
        
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) {
            setState(() {
              _isLoadingMore = false;
            });
          }
        });
        
        return true;
      }
    }
    
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final headerTextColor = cs.onSurfaceVariant;

    if (widget.items.isEmpty) {
      return Center(
        child: Text(
          widget.emptyMessage,
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }

    final sorted = _sortedItems;
    final dates = _availableDates;

    // Безопасность: если вдруг _selectedDate стала null или недопустима (хотя логику выше должны покрыть)
    if (_selectedDate == null || !dates.any((d) => _sameDay(d, _selectedDate!))) {
      _selectedDate = dates.isNotEmpty ? dates.first : null;
    }

    List<T> visible;
    if (widget.showAll) {
      final start = _pageIndex * _pageSize;
      if (start >= sorted.length && _pageIndex > 0) {
        _pageIndex = 0;
        return build(context); 
      }
      final end = (start + _pageSize).clamp(0, sorted.length);
      visible = sorted.sublist(start, end);
    } else {
      visible = sorted
          .where((item) => _sameDay(widget.getDate(item), _selectedDate!))
          .toList();
    }

    Widget listContent;
    if (widget.showAll) {
      final children = <Widget>[];
      DateTime? lastDay;
      
      for (final item in visible) {
        final d = widget.getDate(item);
        final day = DateTime(d.year, d.month, d.day);
        
        if (lastDay == null || !_sameDay(day, lastDay)) {
          children.add(_buildDaySeparator(day, headerTextColor));
          lastDay = day;
        } 
        
        children.add(widget.itemBuilder(context, item));
      }
      
      if (_isLoadingMore) {
        children.add(const Padding(
          padding: EdgeInsets.all(8.0),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ));
      }

      listContent = NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 90),
          children: children,
        ),
      );
    } else {
      listContent = ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 90),
        itemCount: visible.length,
        itemBuilder: (ctx, i) => widget.itemBuilder(ctx, visible[i]),
      );
    }

    Widget centerPart;
    Widget leftArrow;
    Widget rightArrow;

    if (widget.showAll) {
      leftArrow = const SizedBox.shrink();
      rightArrow = const SizedBox.shrink();
      
      centerPart = Expanded(
        child: Text(
          _headerTitle,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            color: cs.onSurfaceVariant,
          ),
        ),
      );
    } else {
      leftArrow = IconButton(
        icon: Icon(
          Icons.chevron_left, 
          color: _canGoOlder ? cs.onSurfaceVariant : cs.outline.withValues(alpha: 0.3),
        ),
        onPressed: _canGoOlder ? _goOlder : null,
        tooltip: 'Назад',
      );
      
      rightArrow = IconButton(
        icon: Icon(
          Icons.chevron_right, 
          color: _canGoNewer ? cs.onSurfaceVariant : cs.outline.withValues(alpha: 0.3),
        ),
        onPressed: _canGoNewer ? _goNewer : null,
        tooltip: 'Вперёд',
      );

      centerPart = Expanded(
        child: InkWell(
          onTap: dates.isEmpty ? null : () => _pickDate(context),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _headerTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 17,
                      color: cs.primary,
                      decoration: TextDecoration.underline,
                      decorationColor: cs.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.calendar_today,
                  size: 14,
                  color: cs.primary,
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget navigationHeader = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          leftArrow,
          centerPart,
          rightArrow,

          // «Поделиться» — только в режиме одного дня и только если
          // вкладка передала колбэк (например, вкладка тестов).
          if (!widget.showAll && widget.onShareDay != null)
            IconButton(
              icon: Icon(Icons.share, size: 18, color: cs.primary),
              tooltip: 'Поделиться записями за день',
              visualDensity: VisualDensity.compact,
              constraints:
                  const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
              onPressed: _selectedDate == null
                  ? null
                  : () => widget.onShareDay!(_selectedDate!),
            ),

          const SizedBox(width: 4),
          SizedBox(
            width: widget.onShareDay == null ? 135 : 128,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Показать всё',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ),
                Switch(
                  value: widget.showAll,
                  onChanged: widget.onShowAllChanged,
                  activeThumbColor: cs.primary,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Column(
      children: [
        navigationHeader,
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    'Нет записей',
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                )
              : listContent,
        ),
      ],
    );
  }
}