// Keep the Material import compatible with Flutter 3.22+; material_ui is not a dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodieit/models/entities.dart';
import 'package:foodieit/services/app_store.dart';
import 'package:foodieit/widgets/payment_picker.dart';
import 'package:foodieit/services/app_scope.dart';
import 'package:foodieit/screens/customer_home_screen.dart';
import 'package:foodieit/screens/checkout_screen.dart';
import 'package:foodieit/theme/app_theme.dart';

void main() {
  for (final method in PaymentMethod.values) {
    test('${method.name} records method and honest payment status', () {
      final store = AppStore()..login('customer@example.com', 'Customer123!');
      final order = store.placeOrder(
        restaurantId: 'r1',
        quantities: {'f1': 1},
        address: 'TAR UMT',
        idempotencyKey: method.name,
        paymentMethod: method,
      );
      expect(order.paymentMethod, method);
      expect(
          order.paymentStatus,
          method == PaymentMethod.cash
              ? PaymentStatus.dueOnDelivery
              : PaymentStatus.simulated);
      expect(order.totalCents, order.foodSubtotalCents + 500);
    });
  }

  test('draft retains payment selection when edited', () {
    final store = AppStore()..login('customer@example.com', 'Customer123!');
    final draft = store.saveOrder(
        restaurantId: 'r1',
        quantities: {'f1': 1},
        address: 'TAR UMT',
        draft: true,
        paymentMethod: PaymentMethod.wallet);
    expect(draft.paymentStatus, PaymentStatus.unpaid);
    final count = store.orders.length;
    final updated = store.saveOrder(
        id: draft.id,
        revision: draft.revision,
        restaurantId: 'r1',
        quantities: {'f1': 2},
        address: 'TAR UMT');
    expect(updated.id, draft.id);
    expect(store.orders.length, count);
    expect(updated.paymentMethod, PaymentMethod.wallet);
    expect(updated.paymentStatus, PaymentStatus.simulated);
    expect(updated.financials, isNotNull);
    expect(updated.totalCents, updated.foodSubtotalCents + 500);
  });

  testWidgets('home and cash checkout fit a narrow phone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = AppStore()..login('customer@example.com', 'Customer123!');
    Widget app(Widget screen) => AppScope(
        store: store,
        child: MaterialApp(
          theme: FoodieitTheme.light,
          home: screen,
        ));
    await tester.pumpWidget(app(const CustomerHomeScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(app(const CheckoutScreen(
      restaurantId: 'r1',
      initialCart: {'f1': 1},
      initialAddress: 'TAR UMT',
    )));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Place order'));
    await tester.pumpAndSettle();
    expect(find.text('Order placed!'), findsOneWidget);
    expect(find.text('Order total'), findsOneWidget);
    expect(find.text('Total paid'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets('payment sheet returns the selected option', (tester) async {
    PaymentMethod? result;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
          onPressed: () async {
            result = await showPaymentPicker(context, PaymentMethod.cash);
          },
          child: const Text('Choose payment')),
    ))));
    await tester.tap(find.text('Choose payment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No money is collected'), findsOneWidget);
    await tester.tap(find.text(PaymentMethod.card.label));
    await tester.pumpAndSettle();
    expect(result, PaymentMethod.card);
  });
}
