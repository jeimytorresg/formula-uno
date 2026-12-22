import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// Vuelta simulada: el cronómetro corre acelerado hasta el tiempo final
/// (aleatorio) en unos 8 segundos reales.
class LapSimulator extends ChangeNotifier {
  LapSimulator({
    Random? random,
    this.duration = const Duration(seconds: 8),
    this.minLapMs = 60000,
    this.maxLapMs = 95000,
    this.tick = const Duration(milliseconds: 50),
  }) : _random = random ?? Random();

  final Random _random;
  final Duration duration;
  final int minLapMs;
  final int maxLapMs;
  final Duration tick;

  bool _running = false;
  int _displayMs = 0;
  double _progress = 0;
  Timer? _timer;
  Completer<int?>? _completer;

  bool get running => _running;

  /// Tiempo que muestra el cronómetro (avanza acelerado).
  int get displayMs => _displayMs;

  /// 0.0 a 1.0
  double get progress => _progress;

  /// Corre una vuelta y devuelve su tiempo final en ms, o `null` si ya había
  /// una en curso o se canceló al cerrar la pantalla.
  Future<int?> start() {
    if (_running) return Future.value(null);

    // maxLapMs inclusive: nextInt(n) devuelve 0..n-1.
    final target = minLapMs + _random.nextInt(maxLapMs - minLapMs + 1);
    final completer = _completer = Completer<int?>();
    final stopwatch = Stopwatch()..start();
    _running = true;
    _displayMs = 0;
    _progress = 0;
    notifyListeners();

    _timer = Timer.periodic(tick, (timer) {
      final fraction = stopwatch.elapsedMicroseconds / duration.inMicroseconds;
      if (fraction >= 1) {
        timer.cancel();
        _timer = null;
        _running = false;
        _progress = 1;
        _displayMs = target;
        notifyListeners();
        completer.complete(target);
      } else {
        _progress = fraction;
        _displayMs = (target * fraction).round();
        notifyListeners();
      }
    });
    return completer.future;
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_completer != null && !_completer!.isCompleted) {
      _completer!.complete(null);
    }
    super.dispose();
  }
}
