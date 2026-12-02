// lib/services/active_test_manager.dart
import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';

class ActiveTestState {
  final String testName;
  final DateTime endTime; // Целевое время окончания
  final int durationSeconds;
  ActiveTestState(this.testName, this.endTime, this.durationSeconds);
}

class ActiveTestManager extends ChangeNotifier {
  static final ActiveTestManager instance = ActiveTestManager._internal();
  factory ActiveTestManager() => instance;
  ActiveTestManager._internal();

  final Map<String, ActiveTestState> _activeTests = {};
  final Map<String, Timer> _tickers = {};

  ActiveTestState? getState(String testKey) => _activeTests[testKey];

  List<String> getActiveKeys() {
    return _activeTests.keys.toList();
  }

  bool hasActiveTest(String testKey) {
    final state = _activeTests[testKey];
    if (state == null) return false;
    return DateTime.now().isBefore(state.endTime);
  }

  bool isFinished(String testKey) {
    final state = _activeTests[testKey];
    if (state == null) return false;
    return DateTime.now().isAfter(state.endTime);
  }

  /// Секунды до конца реакции, не меньше нуля (для экрана таймера).
  int remainingSeconds(String testKey) {
    final state = _activeTests[testKey];
    if (state == null) return 0;
    final diff = state.endTime.difference(DateTime.now()).inSeconds;
    return max(0, diff);
  }

  /// Знаковые секунды: после окончания реакции уходят в минус,
  /// чтобы плитка в списке тестов показывала просрочку.
  int signedRemainingSeconds(String testKey) {
    final state = _activeTests[testKey];
    if (state == null) return 0;
    return state.endTime.difference(DateTime.now()).inSeconds;
  }

  void startTest(String testKey, String testName, int durationSeconds) {
    stopTest(testKey);
    final endTime = DateTime.now().add(Duration(seconds: durationSeconds));
    _activeTests[testKey] =
        ActiveTestState(testName, endTime, durationSeconds);
    notifyListeners();
    _startTicker(testKey);
  }

  void stopTest(String testKey) {
    _stopTicker(testKey);
    _activeTests.remove(testKey);
    notifyListeners();
  }

  void resetTest(String testKey) {
    final state = _activeTests[testKey];
    if (state != null) {
      startTest(testKey, state.testName, state.durationSeconds);
    }
  }

  void _startTicker(String testKey) {
    _stopTicker(testKey);
    _tickers[testKey] = Timer.periodic(const Duration(seconds: 1), (_) {
      final state = _activeTests[testKey];
      if (state == null) {
        _stopTicker(testKey);
        return;
      }
      // Не останавливаем тикер после endTime: просроченный таймер
      // продолжает тикать в минус, пока тест не завершат/остановят.
      notifyListeners();
    });
  }

  void _stopTicker(String testKey) {
    _tickers[testKey]?.cancel();
    _tickers.remove(testKey);
  }
}