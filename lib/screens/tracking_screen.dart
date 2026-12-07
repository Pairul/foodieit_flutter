import 'dart:async';

// Keep the Material import compatible with Flutter 3.22+; material_ui is not a dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/entities.dart';
import '../services/app_scope.dart';
import '../services/app_store.dart';
import '../services/rider_gps_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'tracking_map.dart';

/// Customer order tracking screen showing the rider approaching on Google Maps.
///
/// The map is [RiderTrackingMap]; everything around it (ETA card, LIVE/STALE
/// badge, stale warning, "rider is nearby" banner) works with or without the
/// map, so the screen degrades gracefully when no API key is configured.
class CustomerTrackingScreen extends StatefulWidget {
  final String orderId;
  const CustomerTrackingScreen({super.key, required this.orderId});
  @override
  State<CustomerTrackingScreen> createState() => _CustomerTrackingScreenState();
}

class _CustomerTrackingScreenState extends State<CustomerTrackingScreen> {
  Timer? _refreshTimer;

  /// Auto-follow the rider until the customer drags the map.
  bool _following = true;

  /// Bumped by the recenter button; tells the map to re-frame all points.
  int _recenterTick = 0;

  /// Fires the "rider is nearby" banner at most once per approach.
  final NearbyLatch _nearby = NearbyLatch();

  /// Set once a fix has been received, so "no rider yet" and "rider hasn't
  /// reported yet" can be told apart, and so a fix that is *already* inside
  /// 300 m on open does not trigger the banner.
  bool _sawFix = false;

  @override
  void initState() {
    super.initState();
    // Refresh every 3 seconds to pick up new location updates.
    _refreshTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _recenter() {
    setState(() {
      _following = true;
      _recenterTick++;
    });
  }

  /// One-shot snackbar. Post-frame so it never runs during build.
  void _announceNearby() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: FoodieitTheme.success,
          content: Row(
            children: [
              Icon(Icons.directions_bike, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text('Your rider is nearby — please be ready at the door.',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ));
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final order = store.order(widget.orderId);

    // Permission check: only the order owner can track.
    final user = store.current!;
    if (order.customerId != user.id) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tracking')),
        body: const EmptyState('You can only track your own orders.', icon: Icons.lock),
      );
    }

    // Tracking ends once the order is delivered or cancelled.
    if (!order.status.trackingVisible) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tracking')),
        body: PageBody(children: [
          BrandedCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Icon(order.status == OrderStatus.delivered
                    ? Icons.check_circle
                    : Icons.cancel,
                    size: 48,
                    color: order.status == OrderStatus.delivered
                        ? FoodieitTheme.success
                        : FoodieitTheme.danger),
                const SizedBox(height: 12),
                Text(order.status == OrderStatus.delivered
                    ? 'Order delivered'
                    : 'Order cancelled',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text('Live tracking is no longer available for this order.',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ]),
      );
    }

    final restaurant = store.restaurant(order.restaurantId);
    final location = store.getRiderLocationForOrder(widget.orderId);
    final route = store.getRiderRouteForOrder(widget.orderId);
    final isStale = location?.isStale() ?? false;

    final restaurantPoint = restaurant.location ??
        order.financials?.restaurantPoint ??
        const GeoPoint(3.2150, 101.7300);
    final deliveryPoint = order.deliveryPoint ??
        order.financials?.deliveryPoint ??
        restaurantPoint;

    // One-shot "rider is nearby" banner (300 m) with hysteresis, so the 3 s
    // refresh loop cannot repeat it.
    final remainingKm = riderDistanceKm(location?.point, deliveryPoint);
    final alreadySeenFix = _sawFix;
    if (location != null) _sawFix = true;
    final crossedIn = _nearby.update(isStale ? null : remainingKm);
    if (crossedIn && alreadySeenFix) _announceNearby();

    // ETA: ~18 km/h average rider speed.
    String etaText;
    if (location == null) {
      etaText = 'Waiting for rider location...';
    } else if (isStale) {
      etaText = 'Location update delayed';
    } else {
      final etaMin = ((remainingKm ?? 0) / 0.3).round();
      etaText = 'ETA ~$etaMin min (${(remainingKm ?? 0).toStringAsFixed(1)} km)';
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Track your order'),
        actions: [
          if (location != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isStale ? FoodieitTheme.dangerBg : FoodieitTheme.successBg,
                    borderRadius: BorderRadius.circular(FoodieitTheme.radiusXs),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(isStale ? Icons.warning : Icons.gps_fixed,
                          size: 14,
                          color: isStale ? FoodieitTheme.danger : FoodieitTheme.success),
                      const SizedBox(width: 4),
                      Text(isStale ? 'STALE' : 'LIVE',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                              color: isStale ? FoodieitTheme.danger : FoodieitTheme.success)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // ── Live map ────────────────────────────────────────────────
          Expanded(
            flex: 3,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(FoodieitTheme.radiusMd)),
                    child: RiderTrackingMap(
                      restaurantPoint: restaurantPoint,
                      deliveryPoint: deliveryPoint,
                      riderPoint: location?.point,
                      route: route.map((r) => r.point).toList(),
                      isStale: isStale,
                      following: _following,
                      recenterTick: _recenterTick,
                      onUserPanned: () {
                        if (_following) setState(() => _following = false);
                      },
                    ),
                  ),
                ),

                // Persistent banner after the rider comes within 300 m.
                if (_nearby.fired)
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: _NearbyBanner(distanceKm: remainingKm, isStale: isStale),
                  ),

                // Recenter button + follow indicator.
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: FloatingActionButton.small(
                    heroTag: 'tracking_recenter',
                    tooltip: 'Re-centre on rider',
                    backgroundColor:
                        _following ? FoodieitTheme.primary : FoodieitTheme.surface,
                    foregroundColor:
                        _following ? Colors.white : FoodieitTheme.textPrimary,
                    onPressed: _recenter,
                    child: Icon(_following ? Icons.gps_fixed : Icons.gps_not_fixed),
                  ),
                ),
              ],
            ),
          ),

          // ── Info panel ──────────────────────────────────────────────
          Expanded(
            flex: 2,
            child: PageBody(
              padding: const EdgeInsets.all(16),
              children: [
                // ETA card
                BrandedCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isStale ? FoodieitTheme.dangerBg : FoodieitTheme.primaryLight,
                          borderRadius: BorderRadius.circular(FoodieitTheme.radiusSm),
                        ),
                        child: Icon(
                          isStale ? Icons.warning_amber : Icons.delivery_dining,
                          size: 28,
                          color: isStale ? FoodieitTheme.danger : FoodieitTheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(etaText, style: Theme.of(context).textTheme.titleMedium),
                            if (location != null)
                              Text('Last updated: ${location.timestamp.toLocal().toString().substring(11, 19)}',
                                  style: Theme.of(context).textTheme.bodySmall),
                            if (location == null && order.riderId == null)
                              Text('A rider has not been assigned yet.',
                                  style: Theme.of(context).textTheme.bodySmall),
                            if (location == null && order.riderId != null)
                              Text('Your rider is on the way — waiting for the first GPS update.',
                                  style: Theme.of(context).textTheme.bodySmall),
                            if (location?.simulated == true)
                              Text('SIMULATED TRACKING MODE',
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: FoodieitTheme.warning)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Order info
                BrandedCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Order #${order.id}', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      InfoRow(icon: Icons.storefront, label: 'From', value: restaurant.name),
                      InfoRow(icon: Icons.location_on_outlined, label: 'To', value: order.address),
                      if (order.riderId != null) ...[
                        InfoRow(icon: Icons.delivery_dining, label: 'Rider', value: store.user(order.riderId!).name),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          StatusBadge(order.status),
                          const Spacer(),
                          Text(money(order.totalCents), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: FoodieitTheme.primary)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Stale warning
                if (isStale)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: FoodieitTheme.warningBg,
                      borderRadius: BorderRadius.circular(FoodieitTheme.radiusSm),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.warning, size: 16, color: FoodieitTheme.warning),
                        const SizedBox(width: 8),
                        Expanded(child: Text(
                          'The rider\'s location has not updated recently. This may be due to poor connectivity or GPS being disabled. The last known position is shown.',
                          style: TextStyle(fontSize: 12, color: FoodieitTheme.warning, fontWeight: FontWeight.w600),
                        )),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact banner pinned over the map once the rider is within 300 m.
class _NearbyBanner extends StatelessWidget {
  final double? distanceKm;
  final bool isStale;
  const _NearbyBanner({required this.distanceKm, required this.isStale});

  @override
  Widget build(BuildContext context) {
    final metres = ((distanceKm ?? 0) * 1000).round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: FoodieitTheme.successBg,
        borderRadius: BorderRadius.circular(FoodieitTheme.radiusSm),
        boxShadow: FoodieitTheme.shadowSm,
      ),
      child: Row(
        children: [
          const Icon(Icons.directions_bike, size: 18, color: FoodieitTheme.success),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Rider is nearby',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: FoodieitTheme.success)),
                Text(
                  isStale
                      ? 'Last known: ${metres}m away'
                      : 'About ${metres}m away — be ready at the door.',
                  style: const TextStyle(fontSize: 11, color: FoodieitTheme.success),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// RIDER ACTIVE DELIVERY SCREEN
// ═════════════════════════════════════════════════════════════════════════

/// Rider active delivery screen with tracking controls and earnings.
class RiderDeliveryScreen extends StatefulWidget {
  const RiderDeliveryScreen({super.key});
  @override
  State<RiderDeliveryScreen> createState() => _RiderDeliveryScreenState();
}

class _RiderDeliveryScreenState extends State<RiderDeliveryScreen> {
  Timer? _simTimer;

  /// Real GPS broadcast for whichever order is currently picked up.
  final RiderGpsService _gps = RiderGpsService();
  String? _gpsOrderId;
  GpsIssue? _gpsIssue;
  bool _gpsStarting = false;

  /// The order this screen currently broadcasts for, if any.
  FoodOrder? _pickedUpOrder(AppStore store) {
    final rider = store.current;
    if (rider == null || rider.role != Role.rider) return null;
    return store.orders
        .where((o) =>
            o.riderId == rider.id && shouldReportLocationFor(o.status))
        .firstOrNull;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Re-evaluate after every store notification (pickup, delivered, cancel)
    // and whenever the tab shell rebuilds. Post-frame: never call setState or
    // mutate the store during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncGps();
    });
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    _gps.stop();
    super.dispose();
  }

  /// Start / stop the GPS stream so it exactly tracks the picked-up order.
  void _syncGps() {
    final store = AppScope.of(context);
    final order = _pickedUpOrder(store);

    if (order == null) {
      // Delivered, cancelled, not yet picked up, or the rider signed out.
      if (_gpsOrderId != null || _gps.isRunning || _gpsIssue != null) {
        _gps.stop();
        setState(() {
          _gpsOrderId = null;
          _gpsIssue = null;
          _gpsStarting = false;
        });
      }
      return;
    }

    // Same order and stream alive: nothing to do.
    if (_gpsOrderId == order.id && (_gps.isRunning || _gpsStarting)) return;

    // New order (first pickup, or a second delivery in one session).
    _gps.stop();
    _gpsOrderId = order.id;
    _gpsIssue = null;
    _gpsStarting = false; // a new order may start while a retry was pending
    _startGps(store, order.id);
  }

  Future<void> _startGps(AppStore store, String orderId) async {
    if (_gpsStarting) return;
    setState(() {
      _gpsStarting = true;
      _gpsIssue = null;
    });
    await _gps.start(
      onLocation: (point) {
        // Guard: the order may have ended between fix and callback.
        final order = store.orders.where((o) => o.id == orderId).firstOrNull;
        if (order == null || !shouldReportLocationFor(order.status)) {
          _stopGps();
          return;
        }
        try {
          store.updateRiderLocation(orderId, point);
        } on StateError {
          // No longer authorised (delivered / reassigned): stop quietly.
          _stopGps();
          return;
        }
        if (mounted) setState(() {}); // refresh "Last sent".
      },
      onIssue: (issue, _) {
        if (!mounted || _gpsOrderId != orderId) return;
        setState(() {
          _gpsIssue = issue;
          _gpsStarting = false;
        });
      },
    );
    if (mounted) setState(() => _gpsStarting = false);
  }

  void _stopGps() {
    _gps.stop();
    if (mounted && _gpsOrderId != null) setState(() => _gpsOrderId = null);
  }

  void _retryGps() {
    final store = AppScope.of(context);
    final order = _pickedUpOrder(store);
    if (order == null) return;
    _gpsIssue = null;
    _startGps(store, order.id);
  }

  /// Simulated auto-walk: one hop per second towards the delivery point.
  /// Kept for emulator testing; the "SIM" toggle still gates the buttons.
  void _toggleSimulation(String? pickedUpId) {
    if (_simTimer != null) {
      _simTimer?.cancel();
      _simTimer = null;
      setState(() {});
      return;
    }
    if (pickedUpId == null) return;
    _simTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final store = AppScope.of(context);
      final order = store.orders.where((o) => o.id == pickedUpId).firstOrNull;
      if (order == null || !shouldReportLocationFor(order.status)) {
        timer.cancel();
        _simTimer = null;
        return;
      }
      store.generateSimulatedLocation(pickedUpId);
      setState(() {});
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final rider = store.current!;

    if (rider.role != Role.rider) {
      return Scaffold(
        appBar: AppBar(title: const Text('Deliveries')),
        body: const EmptyState('Rider access only.', icon: Icons.lock),
      );
    }

    // Check approval status
    if (rider.riderApprovalStatus != RiderApprovalStatus.approved) {
      return Scaffold(
        appBar: AppBar(title: const Text('Deliveries')),
        body: PageBody(children: [
          BrandedCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Icon(Icons.pending_actions, size: 48, color: FoodieitTheme.warning),
                const SizedBox(height: 12),
                Text('Approval Required', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text('Your rider application status: ${rider.riderApprovalStatus.label}',
                    style: Theme.of(context).textTheme.bodyMedium),
                if (rider.rejectionReason != null) ...[
                  const SizedBox(height: 8),
                  Text('Reason: ${rider.rejectionReason}',
                      style: TextStyle(color: FoodieitTheme.danger, fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 16),
                if (rider.riderApprovalStatus == RiderApprovalStatus.rejected)
                  FilledButton(
                    onPressed: () => store.resubmitRiderApplication(),
                    child: const Text('Resubmit application'),
                  ),
              ],
            ),
          ),
        ]),
      );
    }

    // Check expired documents
    final expiredDocs = store.expiredOrExpiringDocuments(rider.id);
    if (expiredDocs.isNotEmpty) {
      // Show warning but still allow current delivery if in progress
      final hasActive = store.ordersForRider(rider.id).any((o) =>
          o.status == OrderStatus.assigned || o.status == OrderStatus.pickedUp);
      if (!hasActive) {
        return Scaffold(
          appBar: AppBar(title: const Text('Deliveries')),
          body: PageBody(children: [
            BrandedCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(Icons.warning, size: 48, color: FoodieitTheme.danger),
                  const SizedBox(height: 12),
                  Text('Document Action Required', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text('Some of your documents have expired or are expiring soon. '
                      'You cannot accept new delivery jobs until they are updated.',
                      style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  for (final d in expiredDocs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Icon(d.isExpired ? Icons.error : Icons.warning, size: 16,
                              color: d.isExpired ? FoodieitTheme.danger : FoodieitTheme.warning),
                          const SizedBox(width: 8),
                          Expanded(child: Text('${d.type.label} ${d.isExpired ? '(expired)' : '(expiring soon)'}',
                              style: Theme.of(context).textTheme.bodySmall)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ]),
        );
      }
    }

    // Get rider's active and available orders
    final activeOrders = store.orders.where((o) =>
        o.riderId == rider.id && (o.status == OrderStatus.assigned || o.status == OrderStatus.pickedUp)).toList();
    final availableOrders = store.orders.where((o) =>
        [OrderStatus.placed, OrderStatus.updated].contains(o.status) && o.riderId == null).toList();
    final completedDeliveries = store.ordersForRider(rider.id)
        .where((o) => o.status == OrderStatus.delivered).toList();
    final totalEarnings = completedDeliveries.fold<int>(0, (s, o) =>
        s + (o.financials?.riderPayoutCents ?? 0));

    final pickedUp = _pickedUpOrder(store);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Deliveries'),
        actions: [
          // Simulated tracking toggle
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: GestureDetector(
                onTap: () => store.toggleSimulatedTracking(),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: store.simulatedTrackingEnabled ? FoodieitTheme.warningBg : FoodieitTheme.divider,
                    borderRadius: BorderRadius.circular(FoodieitTheme.radiusXs),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.science_outlined, size: 14,
                          color: store.simulatedTrackingEnabled ? FoodieitTheme.warning : FoodieitTheme.textHint),
                      const SizedBox(width: 4),
                      Text('SIM', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                          color: store.simulatedTrackingEnabled ? FoodieitTheme.warning : FoodieitTheme.textHint)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: PageBody(
        children: [
          // Earnings summary
          BrandedCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: FoodieitTheme.successBg,
                    borderRadius: BorderRadius.circular(FoodieitTheme.radiusSm),
                  ),
                  child: const Icon(Icons.payments, size: 24, color: FoodieitTheme.success),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total earnings', style: Theme.of(context).textTheme.bodySmall),
                      Text(money(totalEarnings), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: FoodieitTheme.success)),
                      Text('${completedDeliveries.length} completed deliveries', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Active delivery
          if (activeOrders.isNotEmpty) ...[
            SectionHeader('Active delivery'),
            for (final o in activeOrders) ...[
              _ActiveDeliveryCard(
                order: o,
                store: store,
                gpsActive: _gpsOrderId == o.id && _gps.isRunning,
                gpsIssue: _gpsOrderId == o.id ? _gpsIssue : null,
                gpsStarting: _gpsStarting && _gpsOrderId == o.id,
                simulating: _simTimer != null,
                pickedUpOrderId: pickedUp?.id,
                onSimulate: () {
                  if (o.status == OrderStatus.pickedUp) {
                    store.generateSimulatedLocation(o.id);
                    setState(() {});
                  }
                },
                onToggleSimulation: () => _toggleSimulation(pickedUp?.id),
                onRetryGps: _retryGps,
                onStatusChange: () {
                  // Stop the simulated walk as soon as it ends.
                  if (o.status == OrderStatus.delivered) {
                    _simTimer?.cancel();
                    _simTimer = null;
                  }
                  setState(() {});
                },
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 16),
          ],

          // Available orders
          SectionHeader('Available deliveries', subtitle: '${availableOrders.length} orders waiting'),
          if (availableOrders.isEmpty)
            const EmptyState('No deliveries available right now.', icon: Icons.inbox_outlined),
          for (final o in availableOrders) ...[
            _AvailableOrderCard(order: o, store: store),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _ActiveDeliveryCard extends StatelessWidget {
  final FoodOrder order;
  final AppStore store;
  final VoidCallback onSimulate;
  final VoidCallback onToggleSimulation;
  final VoidCallback onRetryGps;
  final VoidCallback onStatusChange;

  /// Live GPS state for this order.
  final bool gpsActive;
  final bool gpsStarting;
  final GpsIssue? gpsIssue;
  final bool simulating;

  /// The order the rider is broadcasting for (drives the SIM buttons).
  final String? pickedUpOrderId;

  const _ActiveDeliveryCard({
    required this.order,
    required this.store,
    required this.onSimulate,
    required this.onToggleSimulation,
    required this.onRetryGps,
    required this.onStatusChange,
    this.gpsActive = false,
    this.gpsStarting = false,
    this.gpsIssue,
    this.simulating = false,
    this.pickedUpOrderId,
  });

  @override
  Widget build(BuildContext context) {
    final restaurant = store.restaurant(order.restaurantId);
    final customer = store.user(order.customerId);
    final payout = order.financials?.riderPayoutCents ?? 0;
    final last = store.lastLocationFor(store.current!.id);

    return BrandedCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('#${order.id}', style: Theme.of(context).textTheme.titleLarge)),
              StatusBadge(order.status),
            ],
          ),
          const SizedBox(height: 12),
          InfoRow(icon: Icons.storefront, label: 'Pickup', value: restaurant.name),
          InfoRow(icon: Icons.location_on_outlined, label: 'Drop-off', value: order.address),
          InfoRow(icon: Icons.person, label: 'Customer', value: customer.name),
          InfoRow(icon: Icons.payments, label: 'Your earnings', value: money(payout)),
          if (order.financials != null)
            InfoRow(icon: Icons.route, label: 'Distance', value: '${order.financials!.distanceKm.toStringAsFixed(1)} km'),
          const SizedBox(height: 16),

          // Actions based on status
          if (order.status == OrderStatus.assigned)
            FilledButton.icon(
              onPressed: () {
                perform(context, () => store.deliveryStatus(order.id, OrderStatus.pickedUp));
                onStatusChange();
              },
              icon: const Icon(Icons.shopping_bag),
              label: const Text('Mark picked up'),
            ),
          if (order.status == OrderStatus.pickedUp) ...[
            // ── GPS broadcast status ─────────────────────────────────
            _GpsStatusBox(
              active: gpsActive,
              starting: gpsStarting,
              issue: gpsIssue,
              lastSeen: last?.timestamp,
              onRetry: onRetryGps,
            ),
            const SizedBox(height: 12),

            // Simulated mode (emulator testing) — unchanged behaviour.
            if (store.simulatedTrackingEnabled) ...[
              OutlinedButton.icon(
                onPressed: order.id == pickedUpOrderId ? onToggleSimulation : null,
                icon: Icon(simulating ? Icons.pause : Icons.play_arrow),
                label: Text(simulating ? 'Stop auto-simulation' : 'Start auto-simulation'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onSimulate,
                icon: const Icon(Icons.my_location),
                label: const Text('Send simulated location'),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton.icon(
              onPressed: () {
                perform(context, () => store.deliveryStatus(order.id, OrderStatus.delivered));
                onStatusChange();
              },
              icon: const Icon(Icons.check_circle),
              label: const Text('Mark delivered'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows whether the rider's real GPS is broadcasting, or why it is not.
class _GpsStatusBox extends StatelessWidget {
  final bool active;
  final bool starting;
  final GpsIssue? issue;
  final DateTime? lastSeen;
  final VoidCallback onRetry;

  const _GpsStatusBox({
    required this.active,
    required this.starting,
    required this.issue,
    required this.lastSeen,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final hasIssue = issue != null;
    final bg = hasIssue ? FoodieitTheme.warningBg : FoodieitTheme.infoBg;
    final fg = hasIssue ? FoodieitTheme.warning : FoodieitTheme.info;
    final icon = hasIssue
        ? (issue == GpsIssue.serviceDisabled ? Icons.location_disabled : Icons.gps_off)
        : Icons.gps_fixed;

    final text = starting
        ? 'Starting live GPS...'
        : hasIssue
            ? issue!.message
            : 'Live GPS is on. The customer can see you move.';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(FoodieitTheme.radiusSm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text,
                    style: TextStyle(fontSize: 12, color: fg, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          if (hasIssue) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (issue!.canRetry)
                  OutlinedButton(
                    onPressed: onRetry,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: fg,
                      side: BorderSide(color: fg),
                      minimumSize: const Size(0, 36),
                    ),
                    child: const Text('Retry GPS'),
                  ),
                if (issue!.canRetry) const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    issue == GpsIssue.permissionDeniedForever
                        ? 'Settings › Apps › Foodieit › Permissions › Location'
                        : 'Or keep testing with simulated mode (SIM).',
                    style: TextStyle(fontSize: 11, color: fg),
                  ),
                ),
              ],
            ),
          ] else if (!starting && active && lastSeen != null) ...[
            const SizedBox(height: 4),
            Text('Last sent: ${lastSeen!.toLocal().toString().substring(11, 19)}',
                style: TextStyle(fontSize: 11, color: fg)),
          ],
        ],
      ),
    );
  }
}

class _AvailableOrderCard extends StatelessWidget {
  final FoodOrder order;
  final AppStore store;
  const _AvailableOrderCard({required this.order, required this.store});

  @override
  Widget build(BuildContext context) {
    final restaurant = store.restaurant(order.restaurantId);
    final rider = store.current!;
    final payout = order.financials?.riderPayoutCents ?? 0;
    final distance = order.financials?.distanceKm ?? 0.0;

    // Check if rider can accept
    final canAccept = store.riderCanAcceptJobs(rider.id);

    return BrandedCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('#${order.id}', style: Theme.of(context).textTheme.titleMedium)),
              Text(money(order.totalCents), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: FoodieitTheme.primary)),
            ],
          ),
          const SizedBox(height: 8),
          InfoRow(icon: Icons.storefront, label: 'Restaurant', value: restaurant.name),
          InfoRow(icon: Icons.location_on_outlined, label: 'Deliver to', value: order.address),
          if (distance > 0) InfoRow(icon: Icons.route, label: 'Distance', value: '${distance.toStringAsFixed(1)} km'),
          if (payout > 0)
            InfoRow(icon: Icons.payments, label: 'Earnings', value: money(payout)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: canAccept
                ? () => perform(context, () => store.assignRider(order.id, rider.id))
                : null,
            child: Text(canAccept ? 'Accept delivery' : 'Cannot accept (check approval/documents)'),
          ),
        ],
      ),
    );
  }
}
