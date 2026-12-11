import 'dart:async';
import 'package:flutter/widgets.dart';

/// Diffuseur d'horloge temps réel synchronisé sur chaque changement de minute
/// et lors du retour au premier plan de l'application.
class AppClockNotifier extends ValueNotifier<DateTime> with WidgetsBindingObserver {
  static final AppClockNotifier instance = AppClockNotifier._();

  Timer? _timer;
  final bool _autoSchedule;

  AppClockNotifier._()
      : _autoSchedule = true,
        super(DateTime.now()) {
    WidgetsBinding.instance.addObserver(this);
    _scheduleNextMinuteTick();
  }

  /// Instance isolée pour les tests unitaires/widgets sans timer ni observer global.
  @visibleForTesting
  AppClockNotifier.testable(DateTime initial)
      : _autoSchedule = false,
        super(initial);

  /// Force une valeur horaire déterministe dans les tests.
  @visibleForTesting
  void setNowForTest(DateTime now) {
    value = now;
  }

  void _scheduleNextMinuteTick() {
    if (!_autoSchedule) return;
    _timer?.cancel();
    final now = DateTime.now();
    final rawMs = ((60 - now.second) * 1000) - now.millisecond + 250;
    final delayMs = rawMs < 1000 ? 1000 : rawMs;
    _timer = Timer(Duration(milliseconds: delayMs), () {
      value = DateTime.now();
      _scheduleNextMinuteTick();
    });
  }

  /// Force une réévaluation immédiate de l'heure courante et replanifie la minute suivante.
  void refreshNow() {
    value = DateTime.now();
    _scheduleNextMinuteTick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refreshNow();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_autoSchedule) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
