// lib/screens/encyclopedia_species_screen.dart
import 'package:material_ui/material_ui.dart';
import '../services/encyclopedia_service.dart';
import '../widgets/hydrobiont_icons/hydrobiont_glyph.dart';
import 'tabs/hydrobionts_tab.dart' show hydrobiontTypeColor;

/// Статья о виде: фото с подписями (свайп, тап — полный экран,
/// щипок — зум), переключатель подвидов и параметры содержания.
/// Подвид наследует незаполненные поля от базового вида.
class EncyclopediaSpeciesScreen extends StatefulWidget {
  final EncyclopediaSpecies species;

  const EncyclopediaSpeciesScreen({super.key, required this.species});

  @override
  State<EncyclopediaSpeciesScreen> createState() =>
      _EncyclopediaSpeciesScreenState();
}

class _EncyclopediaSpeciesScreenState extends State<EncyclopediaSpeciesScreen> {
  /// -1 — базовый вид, 0..n — подвиды.
  int _variant = -1;
  int _photoPage = 0;
  final PageController _photoController = PageController();

  @override
  void dispose() {
    _photoController.dispose();
    super.dispose();
  }

  void _selectVariant(int index) {
    setState(() {
      _variant = index;
      _photoPage = 0;
    });
    if (_photoController.hasClients) {
      _photoController.jumpToPage(0);
    }
  }

  void _openFullscreen(List<EncyclopediaPhoto> photos, int index) {
    Navigator.push(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _PhotoViewer(photos: photos, initialIndex: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = widget.species;
    final color = hydrobiontTypeColor(s.type, cs);
    final name = s.nameFor(_variant);
    final latin = s.latinFor(_variant);
    final photos = s.photosFor(_variant);
    final fields = s.fieldsFor(_variant);
    final description = fields['description'];

    final paramEntries = fields.entries
        .where((e) => e.key != 'description' && e.value.isNotEmpty)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                ),
                child: Center(
                  child: HydrobiontGlyph(type: s.type, color: color, size: 26),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s.type,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                    if (latin != null && latin.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        latin,
                        style: TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (s.variants.isNotEmpty) ...[
            const SizedBox(height: 12),
            // Мало подвидов — быстрые чипы; много — компактный
            // выпадающий список, чтобы не занимать пол-экрана.
            if (s.variants.length <= 3)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(s.name),
                    selected: _variant == -1,
                    onSelected: (_) => _selectVariant(-1),
                  ),
                  for (var i = 0; i < s.variants.length; i++)
                    ChoiceChip(
                      label: Text(s.variants[i].name),
                      selected: _variant == i,
                      onSelected: (_) => _selectVariant(i),
                    ),
                ],
              )
            else
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: DropdownButton<int>(
                  value: _variant,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  borderRadius: BorderRadius.circular(8),
                  items: [
                    DropdownMenuItem(value: -1, child: Text(s.name)),
                    for (var i = 0; i < s.variants.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(s.variants[i].name),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) _selectVariant(v);
                  },
                ),
              ),
          ],
          const SizedBox(height: 16),
          // Единый каркас галереи: место под фото, подпись и точки
          // зарезервировано всегда, поэтому при переключении подвидов
          // (с фото/без, с подписью/без) вёрстка не прыгает.
          Column(
            children: [
              SizedBox(
                height: 240,
                child: photos.isEmpty
                    ? Container(
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest
                              .withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: cs.outlineVariant),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              HydrobiontGlyph(
                                  type: s.type, color: cs.outline, size: 56),
                              const SizedBox(height: 8),
                              Text(
                                'Фото пока нет',
                                style: TextStyle(
                                    fontSize: 12, color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      )
                    : PageView.builder(
                        controller: _photoController,
                        itemCount: photos.length,
                        onPageChanged: (i) => setState(() => _photoPage = i),
                        itemBuilder: (c, i) => GestureDetector(
                          onTap: () => _openFullscreen(photos, i),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.asset(
                              photos[i].asset,
                              fit: BoxFit.cover,
                              width: double.infinity,
                              errorBuilder: (_, __, ___) => Container(
                                color: cs.surfaceContainerHighest,
                                child: Center(
                                  child: Icon(Icons.broken_image_outlined,
                                      size: 40, color: cs.outline),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 20,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    photos.isEmpty
                        ? ''
                        : (photos[_photoPage.clamp(0, photos.length - 1)]
                                .caption ??
                            ''),
                    key: ValueKey(_photoPage),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 12,
                child: photos.length > 1
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < photos.length; i++)
                            Container(
                              width: 6,
                              height: 6,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i == _photoPage
                                    ? cs.primary
                                    : cs.outlineVariant,
                              ),
                            ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (paramEntries.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < paramEntries.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 96,
                          child: Text(
                            encyclopediaFieldLabels[paramEntries[i].key] ??
                                paramEntries[i].key,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            paramEntries[i].value,
                            style:
                                TextStyle(fontSize: 12.5, color: cs.onSurface),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              description,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: cs.onSurface,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Полноэкранный просмотр фото: свайп между кадрами, щипок — зум.
/// Пока кадр увеличен, перелистывание блокируется (сначала отпустить зум).
class _PhotoViewer extends StatefulWidget {
  final List<EncyclopediaPhoto> photos;
  final int initialIndex;

  const _PhotoViewer({required this.photos, required this.initialIndex});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _page =
      PageController(initialPage: widget.initialIndex);
  late final List<TransformationController> _transform = List.generate(
    widget.photos.length,
    (_) => TransformationController(),
  );
  late int _index = widget.initialIndex;
  bool _zoomed = false;

  @override
  void dispose() {
    _page.dispose();
    for (final t in _transform) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = widget.photos[_index].caption;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _page,
            physics: _zoomed
                ? const NeverScrollableScrollPhysics()
                : const PageScrollPhysics(),
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() {
              _index = i;
              _zoomed = false;
            }),
            itemBuilder: (c, i) => InteractiveViewer(
              transformationController: _transform[i],
              maxScale: 6,
              onInteractionEnd: (_) {
                final zoomed =
                    _transform[i].value.getMaxScaleOnAxis() > 1.01;
                if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
              },
              child: Center(
                child: Image.asset(
                  widget.photos[i].asset,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.broken_image_outlined,
                    size: 64,
                    color: Colors.white54,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 16,
            child: Text(
              '${_index + 1} / ${widget.photos.length}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 4,
            right: 8,
            child: IconButton(
              onPressed: () => Navigator.pop(context),
              tooltip: 'Закрыть',
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ),
          if (caption != null && caption.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.of(context).padding.bottom + 24,
              child: Text(
                caption,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
        ],
      ),
    );
  }
}