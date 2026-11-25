import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:foodieit/models/entities.dart';
import 'package:foodieit/screens/tracking_map.dart';
import 'package:foodieit/services/map_config.dart';
import 'package:foodieit/services/rider_gps_service.dart';

void main() {
  group('NearbyLatch (rider-is-nearby fires once)', () {
    test('fires exactly once when crossing 300 m, then stays quiet', () {
      final latch = NearbyLatch();
      expect(latch.update(1.2), false); // far
      expect(latch.update(0.30), true); // crosses the 300 m line
      expect(latch.update(0.25), false); // every 3 s refresh
      expect(latch.update(0.10), false);
      expect(latch.update(0.00), false);
      expect(latch.fired, true);
    });

    test('does not re-arm inside the 500 m hysteresis band', () {
      final latch = NearbyLatch();
      expect(latch.update(0.2), true);
      expect(latch.update(0.45), false); // 300 m < d < 500 m: still latched
      expect(latch.update(0.2), false);
    });

    test('re-arms only after the rider moves back beyond 500 m', () {
      final latch = NearbyLatch();
      expect(latch.update(0.2), true);
      expect(latch.update(0.6), false); // re-arm silent
      expect(latch.update(0.2), true); // approaching again → one new banner
      expect(latch.update(0.2), false);
    });

    test('null distance (no fix / stale) never fires or re-arms', () {
      final latch = NearbyLatch();
      expect(latch.update(null), false);
      expect(latch.update(0.1), true);
      expect(latch.update(null), false);
      expect(latch.fired, true);
    });
  });

  group('riderDistanceKm', () {
    test('is null until both ends are known', () {
      const delivery = GeoPoint(3.17, 101.67);
      expect(riderDistanceKm(null, delivery), isNull);
      expect(riderDistanceKm(delivery, null), isNull);
      expect(riderDistanceKm(null, null), isNull);
    });

    test('uses GeoPoint.distanceKmTo', () {
      const a = GeoPoint(3.1700, 101.6700);
      const b = GeoPoint(3.1727, 101.6700); // ~300 m north
      expect(riderDistanceKm(a, b)!, closeTo(0.3, 0.02));
    });
  });

  group('resolveCameraMode', () {
    const rider = GeoPoint(3.18, 101.68);
    const points = [GeoPoint(3.21, 101.73), GeoPoint(3.17, 101.67)];

    test('first paint frames all points before a rider fix exists', () {
      expect(
        resolveCameraMode(following: true, hasFramedOnce: false, riderPoint: null, points: points),
        MapCameraMode.fit,
      );
    });

    test('follows the rider while auto-follow is on', () {
      expect(
        resolveCameraMode(following: true, hasFramedOnce: true, riderPoint: rider, points: points),
        MapCameraMode.follow,
      );
    });

    test('never steals the camera back after the customer pans away', () {
      expect(
        resolveCameraMode(following: false, hasFramedOnce: true, riderPoint: rider, points: points),
        MapCameraMode.none,
      );
    });

    test('still frames once when returning from background while panned away', () {
      expect(
        resolveCameraMode(following: false, hasFramedOnce: false, riderPoint: null, points: points),
        MapCameraMode.fit,
      );
    });

    test('nothing to show → no camera update', () {
      expect(
        resolveCameraMode(following: true, hasFramedOnce: false, riderPoint: null, points: const []),
        MapCameraMode.none,
      );
    });
  });

  group('GeoBounds', () {
    test('covers every point with padding', () {
      const points = [
        GeoPoint(3.21, 101.73),
        GeoPoint(3.17, 101.67),
        GeoPoint(3.19, 101.70),
      ];
      final b = GeoBounds.of(points)!;
      expect(b.south, lessThan(3.17));
      expect(b.north, greaterThan(3.21));
      expect(b.west, lessThan(101.67));
      expect(b.east, greaterThan(101.73));
      expect(b.center.lat, closeTo(3.19, 1e-9));
    });

    test('never collapses to zero span for a single point', () {
      final b = GeoBounds.of(const [GeoPoint(3.17, 101.67)])!;
      expect(b.north - b.south, greaterThan(kMinCameraSpanDeg));
      expect(b.east - b.west, greaterThan(kMinCameraSpanDeg));
      expect(b.center.lat, closeTo(3.17, 1e-6));
    });

    test('empty list → null', () {
      expect(GeoBounds.of(const []), isNull);
    });
  });

  group('rider GPS lifecycle rules', () {
    test('broadcast only while the order is picked up', () {
      expect(shouldReportLocationFor(OrderStatus.pickedUp), true);
      for (final s in [
        OrderStatus.draft,
        OrderStatus.placed,
        OrderStatus.updated,
        OrderStatus.assigned,
        OrderStatus.delivered,
        OrderStatus.cancelled,
      ]) {
        expect(shouldReportLocationFor(s), false, reason: '$s must not stream');
      }
    });

    test('stream tuning matches the spec (~5 s / ~10 m)', () {
      expect(RiderGpsService.settings.distanceFilter, 10);
    });

    test('every GPS issue has rider-facing copy', () {
      for (final issue in GpsIssue.values) {
        expect(issue.message, isNotEmpty);
      }
      expect(GpsIssue.permissionDeniedForever.canRetry, false);
      expect(GpsIssue.permissionDenied.canRetry, true);
      expect(GpsIssue.serviceDisabled.canRetry, true);
    });
  });

  group('MapConfig', () {
    test('maps are off under flutter test so widget tests stay headless', () {
      expect(Platform.environment['FLUTTER_TEST'], 'true');
      expect(MapConfig.mapsEnabled, false);
    });
  });
}
