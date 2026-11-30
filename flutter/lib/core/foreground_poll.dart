import 'dart:async';

import 'package:flutter/widgets.dart';

/// A periodic refresh that only runs while the app is on screen.
///
/// Used for the one thing a push cannot carry: the driver's live position on
/// the map while an order is out for delivery. It pauses the moment the app
/// goes to the background (nobody is looking, so no request is made) and
/// resumes with an immediate tick when the app comes back.
class ForegroundPoll with WidgetsBindingObserver {
  ForegroundPoll(this.interval, this.onTick);

  final Duration interval;
  final VoidCallback onTick;

  Timer? _timer;
  bool _running = false;

  bool get isRunning => _running;

  void start() {
    if (_running) return;
    _running = true;
    WidgetsBinding.instance.addObserver(this);
    _arm();
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => onTick());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_running) return;
    if (state == AppLifecycleState.resumed) {
      onTick();
      _arm();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }
}
