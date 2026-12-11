// Keep the Material import compatible with Flutter 3.22+.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodieit/models/entities.dart';
import 'package:foodieit/services/app_store.dart';
import 'package:foodieit/services/app_scope.dart';
import 'package:foodieit/screens/admin_features_screen.dart';

void main() {
  test('invalid commission cannot partially save delivery settings', () {
    final store = AppStore()..login('admin 123', 'admin@example');
    final oldDelivery = store.deliveryPricing;
    expect(() => store.updatePricingSettings(
      DeliveryPricingConfig(baseFeeCents: 900),
      CommissionConfig(commissionRatePercent: 101)), throwsStateError);
    expect(store.deliveryPricing, same(oldDelivery));
    expect(() => store.updateDeliveryPricing(
      DeliveryPricingConfig(baseFeeCents: -1)), throwsStateError);
    expect(() => store.updateDeliveryPricing(
      DeliveryPricingConfig(roundingUnitCents: 0)), throwsStateError);
    expect(() => store.updateDeliveryPricing(
      DeliveryPricingConfig(maxServiceRangeKm: double.nan)), throwsStateError);
    store.dispose();
  });

  test('rounding never reduces delivery below configured minimum', () {
    final pricing = DeliveryPricingConfig(baseFeeCents: 0,
      perKmRateCents: 0, minFeeCents: 204, roundingUnitCents: 10);
    expect(pricing.calculateFee(1), 204);
  });

  test('new orders retain decimal commission and delivery pricing', () {
    final store = AppStore()..login('admin 123', 'admin@example');
    store.updatePricingSettings(DeliveryPricingConfig(baseFeeCents: 500,
      perKmRateCents: 100), CommissionConfig(commissionRatePercent: 12.5));
    store.login('customer@example.com', 'Customer123!');
    final order = store.placeOrder(restaurantId: 'r1', quantities: {'f1': 1},
      address: 'TAR UMT', deliveryPoint: const GeoPoint(3.21, 101.73),
      idempotencyKey: 'admin-pricing');
    expect(order.financials!.commissionRatePercent, 12.5);
    expect(order.financials!.commissionCents, 161);
    expect(order.financials!.pricingSnapshot.baseFeeCents, 500);
    store.dispose();
  });

  testWidgets('admin pricing initializes and saves without lifecycle errors', (tester) async {
    final store = AppStore()..login('admin 123', 'admin@example');
    await tester.pumpWidget(AppScope(store: store, child: const MaterialApp(
      home: Scaffold(body: AdminPricingScreen()),
    )));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final baseField = find.byWidgetPredicate((w) => w is TextField &&
      w.decoration?.labelText == 'Base fee (RM)');
    await tester.enterText(baseField, '3.25');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Save settings'), 300,
      scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    expect(store.deliveryPricing.baseFeeCents, 325);
    expect(find.text('Pricing settings saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
}
