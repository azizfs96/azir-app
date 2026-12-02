import 'package:flutter/foundation.dart' show kReleaseMode;

/// Build-time configuration.
///
///   flutter build ios --dart-define=AZIR_API_BASE=https://api.azir.sa/api/v1
class Env {
  const Env._();

  static const _compiledBase = String.fromEnvironment(
    'AZIR_API_BASE',
    // Android emulators reach the host machine on 10.0.2.2, not localhost.
    defaultValue: 'http://127.0.0.1:8000/api/v1',
  );

  /// A RELEASE build that forgot `--dart-define` must never ship pointing at
  /// the developer's machine (the customer app did once), so the localhost
  /// default is only honoured in debug/profile builds.
  static const productionBase = 'https://api.azir.sa/api/v1';

  static const apiBase = kReleaseMode && _compiledBase == 'http://127.0.0.1:8000/api/v1' ? productionBase : _compiledBase;

  /// Sent as the map tiles' User-Agent, as OpenStreetMap's policy asks.
  static const packageName = 'sa.azir.driver';
}
