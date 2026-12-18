// lib/screens/barcode_scan_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Полноэкранный сканер штрихкодов. Возвращает распознанный код
/// через Navigator.pop; при отказе камеры предлагает ручной ввод.
class BarcodeScanScreen extends StatefulWidget {
  const BarcodeScanScreen({super.key});

  @override
  State<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends State<BarcodeScanScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done || capture.barcodes.isEmpty) return;
    final code = capture.barcodes.first.rawValue;
    if (code == null || code.isEmpty) return;
    _done = true;
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сканировать штрихкод')),
      body: MobileScanner(
        controller: _controller,
        onDetect: _onDetect,
        errorBuilder: (context, error) {
          final denied =
              error.errorCode == MobileScannerErrorCode.permissionDenied;
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                denied
                    ? 'Доступ к камере запрещён. Разрешите его в настройках '
                        'или введите штрихкод вручную.'
                    : 'Камера недоступна (${error.errorCode.name}). '
                        'Введите штрихкод вручную.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        },
      ),
    );
  }
}
