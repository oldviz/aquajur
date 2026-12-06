// lib/services/encyclopedia_service.dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'hydrobiont_filter_service.dart';

/// Фото записи: путь к ассету и необязательная подпись.
class EncyclopediaPhoto {
  final String asset;
  final String? caption;

  const EncyclopediaPhoto({required this.asset, this.caption});

  /// Допускается как объект {src, caption}, так и просто строка-путь.
  factory EncyclopediaPhoto.fromJson(dynamic json, String baseDir) {
    if (json is String) {
      return EncyclopediaPhoto(asset: _resolve(json, baseDir));
    }
    if (json is Map) {
      final src = (json['src'] ?? json['photo'] ?? '').toString();
      final caption = json['caption']?.toString();
      return EncyclopediaPhoto(
        asset: _resolve(src, baseDir),
        caption: (caption == null || caption.isEmpty) ? null : caption,
      );
    }
    return const EncyclopediaPhoto(asset: '');
  }

  static String _resolve(String src, String baseDir) {
    if (src.isEmpty) return '';
    if (src.startsWith('assets/')) return src;
    return '$baseDir$src';
  }
}

/// Подвид: заполненные поля перекрывают базовые, незаполненные
/// наследуются от вида (включая фото и латинское название).
class EncyclopediaVariant {
  final String name;
  final String? latin;
  final List<EncyclopediaPhoto>? photos;
  final Map<String, String> fields;

  const EncyclopediaVariant({
    required this.name,
    this.latin,
    this.photos,
    this.fields = const {},
  });
}

/// Вид-группа: базовые значения + подвиды.
class EncyclopediaSpecies {
  final String id;
  final String name;
  final String type;
  final String? latin;
  final List<EncyclopediaPhoto> photos;
  final Map<String, String> fields;
  final List<EncyclopediaVariant> variants;

  const EncyclopediaSpecies({
    required this.id,
    required this.name,
    required this.type,
    this.latin,
    this.photos = const [],
    this.fields = const {},
    this.variants = const [],
  });

  static const _reserved = {'name', 'type', 'latin', 'photos', 'variants'};

  /// Разбор плоского JSON: все строковые поля кроме служебных —
  /// параметры вида. Так формат легко расширяется новыми параметрами.
  factory EncyclopediaSpecies.fromJson(Map<String, dynamic> json, String id,
      {String baseDir = 'assets/encyclopedia/'}) {
    final fields = <String, String>{};
    json.forEach((key, value) {
      if (_reserved.contains(key)) return;
      if (value == null) return;
      if (value is String || value is num) fields[key] = value.toString();
    });

    final variants = <EncyclopediaVariant>[];
    final rawVariants = json['variants'];
    if (rawVariants is List) {
      for (final v in rawVariants) {
        if (v is! Map) continue;
        final vFields = <String, String>{};
        v.forEach((key, value) {
          if (_reserved.contains(key)) return;
          if (value == null) return;
          if (value is String || value is num) vFields[key] = value.toString();
        });
        final vPhotos = v['photos'];
        variants.add(EncyclopediaVariant(
          name: (v['name'] ?? '').toString(),
          latin: v['latin']?.toString(),
          photos: vPhotos is List
              ? vPhotos
                  .map((p) => EncyclopediaPhoto.fromJson(p, baseDir))
                  .where((p) => p.asset.isNotEmpty)
                  .toList()
              : null,
          fields: vFields,
        ));
      }
    }

    final rawPhotos = json['photos'];
    return EncyclopediaSpecies(
      id: id,
      name: (json['name'] ?? id).toString(),
      type: (json['type'] ?? '').toString(),
      latin: json['latin']?.toString(),
      photos: rawPhotos is List
          ? rawPhotos
              .map((p) => EncyclopediaPhoto.fromJson(p, baseDir))
              .where((p) => p.asset.isNotEmpty)
              .toList()
          : const [],
      fields: fields,
      variants: variants,
    );
  }

  /// Итоговые поля с учётом подвида: его значения перекрывают базовые.
  Map<String, String> fieldsFor(int variantIndex) {
    if (variantIndex < 0 || variantIndex >= variants.length) return fields;
    return {...fields, ...variants[variantIndex].fields};
  }

  List<EncyclopediaPhoto> photosFor(int variantIndex) {
    if (variantIndex >= 0 && variantIndex < variants.length) {
      final v = variants[variantIndex];
      if (v.photos != null) return v.photos!;
    }
    return photos;
  }

  String? latinFor(int variantIndex) {
    if (variantIndex >= 0 && variantIndex < variants.length) {
      final v = variants[variantIndex];
      if (v.latin != null) return v.latin;
    }
    return latin;
  }

  String nameFor(int variantIndex) {
    if (variantIndex >= 0 && variantIndex < variants.length) {
      return variants[variantIndex].name;
    }
    return name;
  }
}

/// Русские подписи известных параметров. Неизвестные ключи показываются
/// как есть — формат можно расширять без правок кода.
const encyclopediaFieldLabels = <String, String>{
  'temperature': 'Температура',
  'gh': 'GH',
  'kh': 'KH',
  'ph': 'pH',
  'light': 'Свет',
  'co2': 'CO2',
  'size': 'Размер',
};

/// Независимый фильтр типов для Справочника (то же поведение,
/// что у обитателей, но собственное сохранённое состояние).
class EncyclopediaFilterService extends HydrobiontFilterService {
  EncyclopediaFilterService()
      : super(prefsKey: 'encyclopedia_visible_types');
}

/// Загружает записи Справочника из JSON-файлов в assets/encyclopedia.
/// Список общий для всех аквариумов и формируется только из файлов.
class EncyclopediaService extends ChangeNotifier {
  static const assetDir = 'assets/encyclopedia/';

  List<EncyclopediaSpecies> _species = [];
  bool _loaded = false;

  List<EncyclopediaSpecies> get species => _species;
  bool get loaded => _loaded;

  Future<void> load() async {
    if (_loaded) return;
    final result = <EncyclopediaSpecies>[];
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final files = manifest
          .listAssets()
          .where((a) => a.startsWith(assetDir) && a.endsWith('.json'))
          .toList()
        ..sort();
      for (final path in files) {
        try {
          final raw = await rootBundle.loadString(path);
          final json = jsonDecode(raw);
          if (json is! Map<String, dynamic>) continue;
          final id = path.substring(assetDir.length, path.length - 5);
          result.add(EncyclopediaSpecies.fromJson(json, id));
        } catch (e) {
          debugPrint('Энциклопедия: ошибка чтения $path — $e');
        }
      }
    } catch (e) {
      debugPrint('Энциклопедия: ошибка загрузки манифеста — $e');
    }
    result.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _species = result;
    _loaded = true;
    notifyListeners();
  }

  @visibleForTesting
  void seed(List<EncyclopediaSpecies> items) {
    _species = [...items]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _loaded = true;
    notifyListeners();
  }
}