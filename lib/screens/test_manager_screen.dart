// lib/screens/test_manager_screen.dart
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../database/app_database.dart';
import '../services/test_visibility_service.dart';

class TestManagerScreen extends StatefulWidget {
  final AppDatabase db;
  const TestManagerScreen({super.key, required this.db});

  @override
  State<TestManagerScreen> createState() => _TestManagerScreenState();
}

class _TestManagerScreenState extends State<TestManagerScreen> {
  List<TestType>? _allTypes;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadTypes();
  }

  Future<void> _loadTypes() async {
    final types = await widget.db.watchTestTypes().first;
    if (mounted) {
      setState(() {
        _allTypes = types;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibility = context.watch<TestVisibilityService>();
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Менеджер тестов'),
        actions: [
          TextButton(
            onPressed: () async {
              await visibility.resetToDefaults();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Настройки сброшены')),
                );
              }
            },
            child: Text(
              'Сброс',
              style: TextStyle(color: colorScheme.primary),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _allTypes!.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, index) {
                final type = _allTypes![index];
                final isVisible = visibility.isVisible(type.id);
                return SwitchListTile(
                  title: Text(type.name),
                  subtitle: type.isDefault
                      ? Text('Стандартный тест',
                          style: TextStyle(
                              fontSize: 12, color: colorScheme.outline))
                      : null,
                  value: isVisible,
                  activeThumbColor: colorScheme.primary,
                  onChanged: (val) {
                    visibility.setVisible(type.id, val);
                  },
                );
              },
            ),
    );
  }
}