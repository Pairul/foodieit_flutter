import 'dart:async';
import 'dart:math' as math;

// Keep the Material import compatible with Flutter 3.22+; material_ui is not a dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../models/entities.dart';
import '../services/map_config.dart';
import '../theme/app_theme.dart';

// ═════════════════════════════════════════════════════════════════════════
// PURE CAMERA / BANNER POLICY (unit-tested without a device or API key)
// ═════════════════════════════════════════════════════════════════════════

/// Smallest camera span (degrees) so a single point does not zoom to max.
const double kMinCameraSpanDeg = 0.004;

/// Zoom used when following the rider.
const double kFollowZoom = 15.5;

/// Decide what the map camera should do when data or the follow toggle changes.
///
/// Pure function — no widgets, no controllers — so the rules are unit-testable:
///  * [following] == false → leave the camera alone ([MapCameraMode.none]),
///    unless nothing has framed the map yet (first paint / resume from
///    background) so the customer never stares at a blank ocean.
///  * [following] == true → animate to the rider when a fix exists, otherwise
///    frame every known point.
MapCameraMode resolveCameraMode({
  required bool following,
  required bool hasFramedOnce,
  required GeoPoint? riderPoint,
  required List<GeoPoint> points,
}) {
  if (!following && hasFramedOnce) return MapCameraMode.none;
  if (riderPoint != null) return MapCameraMode.follow;
  if (points.isEmpty) return MapCameraMode.none;
  return MapCameraMode.fit;
}

enum MapCameraMode { none, follow, fit }

/// Bounding box of a set of [GeoPoint]s (platform-independent).
class GeoBounds {
  final double south, west, north, east;

  const GeoBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  GeoPoint get center => GeoPoint((south + north) / 2, (west + east) / 2);

  /// Bounds covering [points], padded so markers are not cut off.
  /// Returns null for an empty list.
  static GeoBounds? of(List<GeoPoint> points, {double padding = 0.2}) {
    if (points.isEmpty) return null;
    var minLat = points.first.lat, maxLat = points.first.lat;
    var minLng = points.first.lng, maxLng = points.first.lng;
    for (final p in points) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
    }
    // Guarantee a usable span for degenerate (single-point) bounds.
    if (maxLat - minLat < kMinCameraSpanDeg) {
      final mid = (maxLat + minLat) / 2;
      minLat = mid - kMinCameraSpanDeg / 2;
      maxLat = mid + kMinCameraSpanDeg / 2;
    }
    if (maxLng - minLng < kMinCameraSpanDeg) {
      final mid = (maxLng + minLng) / 2;
      minLng = mid - kMinCameraSpanDeg / 2;
      maxLng = mid + kMinCameraSpanDeg / 2;
    }
    final latPad = (maxLat - minLat) * padding;
    final lngPad = (maxLng - minLng) * padding;
    return GeoBounds(
      south: minLat - latPad,
      west: minLng - lngPad,
      north: maxLat + latPad,
      east: maxLng + lngPad,
    );
  }
}

/// One-shot "rider is nearby" latch (unit-tested).
///
/// [update] returns true exactly once when the rider first comes within
/// [radiusKm]; it re-arms only after the rider moves beyond [resetKm], so the
/// 3-second refresh loop cannot repeat the banner.
class NearbyLatch {
  static const double radiusKm = 0.3;
  static const double resetKm = 0.5;

  bool _armed = true;

  /// True once the banner has fired and not been re-armed.
  bool get fired => !_armed;

  bool update(double? distanceKm) {
    if (distanceKm == null) return false;
    if (distanceKm <= radiusKm && _armed) {
      _armed = false;
      return true;
    }
    if (distanceKm > resetKm) _armed = true;
    return false;
  }
}

/// Rider → delivery distance in km, or null when either side is unknown.
double? riderDistanceKm(GeoPoint? riderPoint, GeoPoint? deliveryPoint) =>
    riderPoint == null || deliveryPoint == null
        ? null
        : riderPoint.distanceKmTo(deliveryPoint);

// ═════════════════════════════════════════════════════════════════════════
// GOOGLE MAP VIEW
// ═════════════════════════════════════════════════════════════════════════

/// Live rider map: restaurant, delivery point, rider marker, route trail.
///
/// Camera behaviour:
///  * first paint frames all points (and so does resuming from background,
///    because a platform view that was detached loses its camera);
///  * while auto-follow is on it animates to every new rider fix;
///  * when the customer drags the map, [onUserPanned] fires and the parent
///    turns auto-follow off until they tap the recenter button.
class RiderTrackingMap extends StatefulWidget {
  final GeoPoint restaurantPoint;
  final GeoPoint deliveryPoint;
  final GeoPoint? riderPoint;
  final List<GeoPoint> route;
  final bool isStale;

  /// Auto-follow the rider. False once the customer pans away.
  final bool following;

  /// Incremented by the recenter button; re-frames all points.
  final int recenterTick;

  final VoidCallback onUserPanned;

  const RiderTrackingMap({
    super.key,
    required this.restaurantPoint,
    required this.deliveryPoint,
    required this.riderPoint,
    required this.route,
    required this.isStale,
    required this.following,
    required this.recenterTick,
    required this.onUserPanned,
  });

  @override
  State<RiderTrackingMap> createState() => _RiderTrackingMapState();
}

class _RiderTrackingMapState extends State<RiderTrackingMap> {
  static const Duration _loadTimeoutLimit = Duration(seconds: 10);

  GoogleMapController? _controller;
  Timer? _loadTimeout;
  bool _mapReady = false;
  bool _loadFailed = false;
  bool _framedOnce = false;

  /// Last recenterTick this map has already acted on.
  int _handledRecenterTick = 0;

  /// True while we animate the camera ourselves, so the resulting
  /// `onCameraIdle` is not mistaken for a customer gesture.
  bool _programmaticMove = false;

  @override
  void initState() {
    super.initState();
    if (MapConfig.mapsEnabled) {
      // If the platform view never comes up (placeholder key, Play Services
      // missing) show the friendly fallback instead of a grey void.
      _loadTimeout = Timer(_loadTimeoutLimit, () {
        if (mounted && !_mapReady) setState(() => _loadFailed = true);
      });
    }
  }

  @override
  void didUpdateWidget(covariant RiderTrackingMap old) {
    super.didUpdateWidget(old);
    if (!_mapReady) return;
    final changed = old.riderPoint != widget.riderPoint ||
        old.route.length != widget.route.length ||
        old.restaurantPoint != widget.restaurantPoint ||
        old.deliveryPoint != widget.deliveryPoint ||
        old.following != widget.following ||
        old.recenterTick != widget.recenterTick;
    if (changed) _applyCamera();
  }

  @override
  void dispose() {
    _loadTimeout?.cancel();
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  List<GeoPoint> get _allPoints => [
        widget.restaurantPoint,
        widget.deliveryPoint,
        ...widget.route,
        if (widget.riderPoint != null) widget.riderPoint!,
      ];

  Future<void> _applyCamera() async {
    final controller = _controller;
    if (controller == null) return;
    // A recenter tap always re-frames every point once, even if auto-follow
    // is on; afterwards normal follow rules take over again.
    final isRecenterTap = widget.recenterTick != _handledRecenterTick;
    _handledRecenterTick = widget.recenterTick;
    final mode = isRecenterTap
        ? MapCameraMode.fit
        : resolveCameraMode(
            following: widget.following,
            hasFramedOnce: _framedOnce,
            riderPoint: widget.riderPoint,
            points: _allPoints,
          );
    if (mode == MapCameraMode.none) return;

    _programmaticMove = true;
    try {
      if (mode == MapCameraMode.follow) {
        final rider = widget.riderPoint!;
        await controller.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(rider.lat, rider.lng),
          kFollowZoom,
        ));
      } else {
        final bounds = GeoBounds.of(_allPoints);
        if (bounds == null) return;
        await controller.animateCamera(CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(bounds.south, bounds.west),
            northeast: LatLng(bounds.north, bounds.east),
          ),
          64,
        ));
      }
      _framedOnce = true;
    } catch (_) {
      // The platform view may be gone (screen closed mid-animation).
    } finally {
      _programmaticMove = false;
    }
  }

  Set<Marker> _markers() {
    final rider = widget.riderPoint;
    return {
      Marker(
        markerId: const MarkerId('restaurant'),
        position: LatLng(widget.restaurantPoint.lat, widget.restaurantPoint.lng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        infoWindow: const InfoWindow(title: 'Restaurant'),
      ),
      Marker(
        markerId: const MarkerId('delivery'),
        position: LatLng(widget.deliveryPoint.lat, widget.deliveryPoint.lng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: const InfoWindow(title: 'Deliver here'),
      ),
      if (rider != null)
        Marker(
          markerId: const MarkerId('rider'),
          position: LatLng(rider.lat, rider.lng),
          // Grey-ish pin when the fix is stale, matching the STALE badge.
          icon: BitmapDescriptor.defaultMarkerWithHue(
            widget.isStale ? BitmapDescriptor.hueAzure : BitmapDescriptor.hueRed,
          ),
          infoWindow: InfoWindow(
            title: widget.isStale ? 'Rider (last known)' : 'Your rider',
          ),
        ),
    };
  }

  Set<Polyline> _polylines() {
    final trail = [
      ...widget.route,
      if (widget.riderPoint != null) widget.riderPoint!,
    ];
    return {
      // Dashed straight line restaurant → door: shows where the order is
      // heading even before the rider starts reporting.
      Polyline(
        polylineId: const PolylineId('direct'),
        points: [
          LatLng(widget.restaurantPoint.lat, widget.restaurantPoint.lng),
          LatLng(widget.deliveryPoint.lat, widget.deliveryPoint.lng),
        ],
        color: FoodieitTheme.divider,
        width: 4,
        patterns: [PatternItem.dash(18), PatternItem.gap(12)],
      ),
      if (trail.length >= 2)
        Polyline(
          polylineId: const PolylineId('trail'),
          points: [for (final p in trail) LatLng(p.lat, p.lng)],
          color: FoodieitTheme.primary,
          width: 5,
          jointType: JointType.round,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
        ),
    };
  }

  /// Debug-only switch used by widget tests / key-less runs.
  bool get _showMap =>
      MapConfig.mapsEnabled && !_loadFailed && MapConfig.apiKey != null;

  @override
  Widget build(BuildContext context) {
    if (!_showMap) {
      return MapFallback(
        failedToLoad: _loadFailed,
        hasKey: MapConfig.apiKey != null,
        enabled: MapConfig.mapsEnabled,
      );
    }
    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: LatLng(widget.deliveryPoint.lat, widget.deliveryPoint.lng),
        zoom: 13,
      ),
      onMapCreated: (controller) {
        _controller = controller;
        _loadTimeout?.cancel();
        setState(() => _mapReady = true);
        _applyCamera();
      },
      markers: _markers(),
      polylines: _polylines(),
      onCameraIdle: () {
        if (_programmaticMove) return;
        // A finished gesture (drag / pinch) → hand camera control to the user.
        widget.onUserPanned();
      },
      zoomControlsEnabled: false,
      myLocationButtonEnabled: false,
      compassEnabled: true,
      mapToolbarEnabled: false,
    );
  }
}

/// Friendly stand-in when the map cannot render, so the screen is never blank.
class MapFallback extends StatelessWidget {
  final bool failedToLoad;
  final bool hasKey;
  final bool enabled;

  const MapFallback({
    super.key,
    this.failedToLoad = false,
    this.hasKey = true,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final String message;
    if (failedToLoad) {
      message = 'The map could not load. Check your connection and reopen '
          'this screen — rider updates still appear below.';
    } else if (!enabled) {
      message = 'The map is turned off in this build. Rider updates still '
          'appear below.';
    } else if (!hasKey) {
      message = 'Add your Google Maps API key to the Android manifest to see '
          'the live map. Rider updates still appear below.';
    } else {
      message = 'Live map unavailable. Rider updates still appear below.';
    }
    return Container(
      color: const Color(0xFFE8EAED),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            failedToLoad ? Icons.cloud_off : Icons.map_outlined,
            size: 40,
            color: FoodieitTheme.textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            failedToLoad ? 'Map could not load' : 'Map preview unavailable',
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
