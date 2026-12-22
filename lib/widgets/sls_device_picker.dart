// lib/widgets/sls_device_picker.dart
import 'package:material_ui/material_ui.dart';
import '../services/sls_service.dart';

/// Выбор устройства SLS-шлюза из списка (возвращает адрес через pop).
/// Показывает имя/модель и адрес; при ошибке — сообщение.
class SlsDevicePickerSheet extends StatefulWidget {
  final String baseUrl;
  final String token;

  const SlsDevicePickerSheet({
    super.key,
    required this.baseUrl,
    required this.token,
  });

  @override
  State<SlsDevicePickerSheet> createState() => _SlsDevicePickerSheetState();
}

class _SlsDevicePickerSheetState extends State<SlsDevicePickerSheet> {
  late Future<List<SlsDevice>> _future;

  @override
  void initState() {
    super.initState();
    _future = SlsService.fetchDevices(widget.baseUrl, widget.token);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'Устройства SLS-шлюза',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ),
            Flexible(
              child: FutureBuilder<List<SlsDevice>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snap.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Не удалось получить список устройств. '
                        'Проверьте адрес шлюза и токен.',
                        style: TextStyle(color: cs.error),
                      ),
                    );
                  }
                  final devices = snap.data ?? [];
                  if (devices.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Список пуст — устройства не сопряжены со шлюзом.',
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: devices.length,
                    itemBuilder: (context, i) {
                      final d = devices[i];
                      return ListTile(
                        dense: true,
                        title: Text(d.name, maxLines: 1),
                        subtitle: Text(
                          [
                            if (d.model.isNotEmpty) d.model,
                            d.address,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                        onTap: () => Navigator.pop(context, d.address),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Открывает пикер; возвращает выбранный адрес или null.
Future<String?> pickSlsDevice(
  BuildContext context, {
  required String baseUrl,
  required String token,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => SlsDevicePickerSheet(baseUrl: baseUrl, token: token),
  );
}
