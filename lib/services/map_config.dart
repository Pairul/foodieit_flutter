import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Runtime switch for the Google Maps platform views.
///
/// Unit/widget tests run headless and have no platform view registry, so they
/// flip this off (it also starts off when `flutter test` is detected). The
/// tracking screen then renders its "map unavailable" fallback, so everything
/// around the map — ETA card, LIVE/STALE badge, stale warning, rider-nearby
/// banner — stays testable without an API key or a device.
///
/// Also flip it off to debug on a machine with no Google Maps API key.
///
/// The key itself lives ONLY in AndroidManifest.xml (see docs/GOOGLE_MAPS_SETUP.md)
/// — it is never referenced from Dart.
class MapConfig {
  MapConfig._();

  static const String _keyEnvName = 'GOOGLE_MAPS_KEY';

  static bool _enabled = !_isRunningUnderTest;

  /// Whether screens should build `GoogleMap` platform views.
  static bool get mapsEnabled => _enabled;

  static void setMapsEnabled(bool value) => _enabled = value;

  /// A Google Maps Android API key, read from the run environment:
  /// `flutter run --dart-define=GOOGLE_MAPS_KEY=AIza...`
  ///
  /// Only used to distinguish "no key configured" from "key rejected" so the
  /// fallback can show the right hint. The manifest remains the source of
  /// truth for the SDK itself.
  static String? get apiKey {
    const fromEnv = String.fromEnvironment(_keyEnvName);
    return fromEnv.isEmpty ? null : fromEnv;
  }

  static bool get _isRunningUnderTest {
    if (kIsWeb) return false;
    try {
      // flutter_test sets FLUTTER_TEST=true; it is absent on devices and in
      // release builds. Guarded for web, where dart:io Platform throws.
      return Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      return false;
    }
  }
}
