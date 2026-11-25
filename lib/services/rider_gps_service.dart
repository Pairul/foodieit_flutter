import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../models/entities.dart';

/// Why the real-GPS stream is not running (shown to the rider).
enum GpsIssue {
  /// Permission denied once — retry allowed.
  permissionDenied,

  /// Denied forever — only Settings can help.
  permissionDeniedForever,

  /// Location services / GPS switched off.
  serviceDisabled,

  /// Stream itself errored (Play Services, sensor).
  unavailable,
}

extension GpsIssueText on GpsIssue {
  String get message => switch (this) {
        GpsIssue.permissionDenied =>
          'Location permission is needed to share your position with the customer.',
        GpsIssue.permissionDeniedForever =>
          'Location permission is blocked for Foodieit. Enable it in Settings, then retry.',
        GpsIssue.serviceDisabled =>
          'Your phone\'s location (GPS) is off. Turn it on, then retry.',
        GpsIssue.unavailable =>
          'Could not read your GPS. Move to an open area and retry.',
      };
  bool get canRetry => this != GpsIssue.permissionDeniedForever;
}

/// True while this order is still live for the rider (broadcasting allowed).
///
/// Pure helper so the rule is unit-tested: keep sending while picked up, stop
/// on delivered/cancelled, and never while merely assigned.
bool shouldReportLocationFor(OrderStatus status) =>
    status == OrderStatus.pickedUp;

/// Thin wrapper over Geolocator: permission + settings checks, then a single
/// [Position]-stream that updates every ~10 m or ~5 s.
///
/// Kept separate from the widget so `flutter test` never touches the plugin.
/// Locations are de-duplicated by ~1 m so a stationary rider does not append
/// identical route points; the freshness timestamp is still refreshed when the
/// rider stands still for [_heartbeat], so the customer's STALE badge is only
/// ever caused by a real loss of signal.
class RiderGpsService {
  static const LocationSettings settings = LocationSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 10, // metres
  );

  /// Maximum age of a fix we accept at start.
  static const Duration maxFixAge = Duration(seconds: 20);

  /// Even without moving, re-report this often to prove we are still alive.
  static const Duration _heartbeat = Duration(seconds: 45);

  StreamSubscription<Position>? _sub;
  GeoPoint? _lastReported;
  DateTime? _lastReportedAt;

  bool get isRunning => _sub != null;

  /// Start streaming. [onIssue] is called once with the failure reason when the
  /// stream cannot start or errors; the stream is stopped in that case.
  Future<void> start({
    required void Function(GeoPoint point) onLocation,
    required void Function(GpsIssue issue, Object? error) onIssue,
  }) async {
    if (_sub != null) return;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        onIssue(GpsIssue.serviceDisabled, null);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        onIssue(GpsIssue.permissionDenied, null);
        return;
      }
      if (permission == LocationPermission.deniedForever) {
        onIssue(GpsIssue.permissionDeniedForever, null);
        return;
      }

      // Emit the current fix straight away so the customer sees the rider
      // immediately instead of after the first 10 m of movement.
      try {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null &&
            DateTime.now().difference(last.timestamp) <= maxFixAge) {
          _emit(last, onLocation);
        }
      } catch (_) {
        // Not fatal — the stream will deliver a fix shortly.
      }

      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (position) => _emit(position, onLocation),
        onError: (Object error) {
          _sub?.cancel();
          _sub = null;
          onIssue(GpsIssue.unavailable, error);
        },
        cancelOnError: true,
      );
    } catch (error) {
      _sub?.cancel();
      _sub = null;
      onIssue(GpsIssue.unavailable, error);
    }
  }

  void _emit(Position p, void Function(GeoPoint point) onLocation) {
    final point = GeoPoint(p.latitude, p.longitude);
    final now = DateTime.now();
    final last = _lastReported;
    final lastAt = _lastReportedAt;
    // ~0.00001° ≈ 1.1 m in KL; avoids a trig call for a trivial comparison.
    final still = last != null &&
        lastAt != null &&
        now.difference(lastAt) < _heartbeat &&
        (last.lat - point.lat).abs() < 0.00001 &&
        (last.lng - point.lng).abs() < 0.00001;
    if (still) return;
    _lastReported = point;
    _lastReportedAt = now;
    onLocation(point);
  }

  /// Stop streaming and forget de-duplication state (next order starts fresh).
  void stop() {
    _sub?.cancel();
    _sub = null;
    _lastReported = null;
    _lastReportedAt = null;
  }
}
