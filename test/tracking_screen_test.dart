// Keep the Material import compatible with Flutter 3.22+; material_ui is not a dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodieit/models/entities.dart';
import 'package:foodieit/screens/tracking_map.dart';
import 'package:foodieit/screens/tracking_screen.dart';
import 'package:foodieit/services/app_scope.dart';
import 'package:foodieit/services/app_store.dart';
import 'package:foodieit/services/map_config.dart';
import 'package:foodieit/theme/app_theme.dart';

/// Drives the real store through a full delivery, then renders the customer
/// tracking screen with the map in fallback mode (MapConfig is off under test).
void main() {
  late AppStore store;

  setUp(() {
    store = AppStore();
  });

  tearDown(() {
    store.dispose();
  });

  const customerEmail = 'customer@example.com';
  const customerPassword = 'Customer123!';
  const riderEmail = 'rider@example.com';
  const riderPassword = 'Rider123!';

  void asCustomer() {
    store.logout();
    store.login(customerEmail, customerPassword);
  }

  void asRider() {
    store.logout();
    store.login(riderEmail, riderPassword);
  }

  /// Customer places an order → rider accepts → rider picks up.
  ///
  /// Leaves the store signed in as the rider, which is the actor that owns
  /// every delivery-side call (`assignRider`, `deliveryStatus`,
  /// `updateRiderLocation`).
  Future<FoodOrder> pickedUpOrder() async {
    asCustomer();
    store.saveAddress(
      recipient: 'Aiman',
      phone: '+60123456789',
      addressLine: 'TAR UMT, Jalan Genting Klang',
      coordinates: const GeoPoint(3.17, 101.67),
    );
    store.addToCart('f1');
    final order = store.placeOrder(
      restaurantId: 'r1',
      quantities: {'f1': 1},
      address: 'TAR UMT, Jalan Genting Klang',
      deliveryPoint: store.addressesFor(store.current!.id).first.coordinates,
      idempotencyKey: 'test-key-${DateTime.now().microsecondsSinceEpoch}',
    );
    asRider();
    store.assignRider(order.id, 'rider');
    store.deliveryStatus(order.id, OrderStatus.pickedUp);
    return order;
  }

  /// Places the order *and* sends a rider fix, then hands the session back to
  /// the customer so the tracking screen can be rendered.
  Future<FoodOrder> pickedUpOrderWithFix(GeoPoint fix) async {
    final order = await pickedUpOrder();
    store.updateRiderLocation(order.id, fix);
    asCustomer();
    return order;
  }

  /// A real phone surface (Pixel-ish 411 x 914 dp). The default 800x600 test
  /// window is wider than any phone, which hides tight-layout overflows.
  void usePhoneSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1233, 2742);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpTracking(WidgetTester tester, String orderId) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        theme: FoodieitTheme.light,
        home: CustomerTrackingScreen(orderId: orderId),
      ),
    ));
    // The 3 s refresh timer is periodic: never pumpAndSettle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('map falls back gracefully and the ETA card still renders',
      (tester) async {
    expect(MapConfig.mapsEnabled, isFalse);
    final order = await pickedUpOrder();
    asCustomer();

    await pumpTracking(tester, order.id);

    expect(find.byType(RiderTrackingMap), findsOneWidget);
    expect(find.byType(MapFallback), findsOneWidget);
    expect(find.text('Waiting for rider location...'), findsOneWidget);

    // End the pending refresh timer so the test exits cleanly.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('LIVE badge, ETA and nearby banner appear after a fix in range',
      (tester) async {
    // ~200 m from the door at (3.17, 101.67).
    final order = await pickedUpOrderWithFix(const GeoPoint(3.1718, 101.6700));

    await pumpTracking(tester, order.id);

    expect(find.text('LIVE'), findsOneWidget);
    expect(find.textContaining('ETA ~'), findsOneWidget);
    expect(find.text('Rider is nearby'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rider 2 km away shows the ETA but no nearby banner',
      (tester) async {
    final order = await pickedUpOrderWithFix(const GeoPoint(3.1880, 101.6700));

    await pumpTracking(tester, order.id);

    expect(find.text('LIVE'), findsOneWidget);
    expect(find.textContaining('ETA ~'), findsOneWidget);
    expect(find.text('Rider is nearby'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a fix older than 60 s shows the STALE badge and warning',
      (tester) async {
    // Backdate the rider's only fix instead of waiting 60 real seconds:
    // staleness is computed from the wall clock, which fake time cannot move.
    final order = await pickedUpOrder();
    store.updateRiderLocation(
      order.id,
      const GeoPoint(3.1718, 101.6700),
      timestamp: DateTime.now().subtract(const Duration(seconds: 90)),
    );
    asCustomer();

    await pumpTracking(tester, order.id);

    expect(find.text('STALE'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing);

    // The warning sits below the order card, off-screen on a phone: scroll.
    await tester.scrollUntilVisible(
      find.textContaining('has not updated recently'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('has not updated recently'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('delivered orders no longer show the map', (tester) async {
    final order = await pickedUpOrder();
    store.deliveryStatus(order.id, OrderStatus.delivered);
    asCustomer();

    await pumpTracking(tester, order.id);

    expect(find.text('Order delivered'), findsOneWidget);
    expect(find.byType(RiderTrackingMap), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('another customer cannot open the tracking screen',
      (tester) async {
    final order = await pickedUpOrder();
    // The rider is not the buyer.
    await pumpTracking(tester, order.id);

    expect(find.text('You can only track your own orders.'), findsOneWidget);
    expect(find.byType(RiderTrackingMap), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rider screen renders with live GPS status on a picked-up order',
      (tester) async {
    final order = await pickedUpOrder();
    expect(order.status, OrderStatus.pickedUp);

    usePhoneSurface(tester);
    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        theme: FoodieitTheme.light,
        home: const RiderDeliveryScreen(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // The card must explain GPS state (or offer Retry) rather than be blank.
    expect(
      find.textContaining('GPS'),
      findsWidgets,
      reason: 'rider card should surface live GPS status',
    );
    // Simulated mode stays available for the emulator.
    expect(find.text('Send simulated location'), findsNothing,
        reason: 'SIM controls are hidden until the SIM toggle is on');

    await tester.pumpWidget(const SizedBox());
    // Dispose the rider screen so its GPS service and timers are released.
    await tester.pump();
  });
}
