// Keep the Material import compatible with Flutter 3.22+; material_ui is not a dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import '../models/entities.dart';
import '../theme/app_theme.dart';

IconData paymentIcon(PaymentMethod method) => switch (method) {
  PaymentMethod.cash => Icons.payments_outlined,
  PaymentMethod.card => Icons.credit_card,
  PaymentMethod.banking => Icons.account_balance_outlined,
  PaymentMethod.wallet => Icons.account_balance_wallet_outlined,
};

Future<PaymentMethod?> showPaymentPicker(
  BuildContext context, PaymentMethod selected,
) => showModalBottomSheet<PaymentMethod>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How would you like to pay?',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Demo checkout. No money is collected and no bank or card details are needed.'),
          const SizedBox(height: 20),
          for (final method in PaymentMethod.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: selected == method ? FoodieitTheme.primaryLight : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: selected == method
                      ? FoodieitTheme.primary : FoodieitTheme.divider),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  leading: Icon(paymentIcon(method), color: FoodieitTheme.primaryDark),
                  title: Text(method.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(method.description),
                  trailing: Icon(selected == method
                      ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: FoodieitTheme.primaryDark),
                  selected: selected == method,
                  onTap: () => Navigator.pop(context, method),
                ),
              ),
            ),
        ],
      ),
    ),
  ),
);
