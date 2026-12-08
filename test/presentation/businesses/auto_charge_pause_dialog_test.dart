// Diálogo para pausar / reanudar el cobro automático (0055).
//
// Lo que protege: pausar pide razón; reanudar además pide la fecha del
// próximo cobro y no acepta una pasada (el cron cobraría de una vez el mes que
// el cliente ya pagó en el sistema anterior).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangopos_administrador/domain/models/subscription_billing.dart';
import 'package:mangopos_administrador/presentation/businesses/subscription_billing_section.dart';

SubscriptionBilling _billing({String? pausedAt, String? next}) =>
    SubscriptionBilling.fromJson({
      'membership_id': 'm1',
      'business_id': 'b1',
      'billing_status': 'active',
      'current_attempt_number': 0,
      'plan_code': 'pro',
      'next_billing_date': next,
      'auto_charge_paused_at': pausedAt,
    });

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Lo que devolvió el diálogo al cerrarse.
class _Closed {
  AutoChargePauseResult? result;
}

Future<_Closed> _open(WidgetTester tester, SubscriptionBilling billing) async {
  final closed = _Closed();
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          closed.result = await showDialog<AutoChargePauseResult>(
            context: context,
            builder: (_) => AutoChargePauseDialog(
              businessName: 'Negocio',
              billing: billing,
            ),
          );
        },
        child: const Text('abrir'),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return closed;
}

FilledButton _submit(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

void main() {
  testWidgets('pausar: solo pide la razón', (tester) async {
    final closed = await _open(tester, _billing(next: '2026-12-20'));

    expect(find.text('Próximo cobro'), findsNothing);
    expect(_submit(tester, 'Pausar cobro').onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'migración');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Pausar cobro'));
    await tester.pumpAndSettle();

    expect(closed.result?.reason, 'migración');
    expect(closed.result?.nextBillingDate, isNull);
  });

  testWidgets('reanudar: no acepta un próximo cobro pasado', (tester) async {
    final past = DateTime.now().subtract(const Duration(days: 10));
    await _open(
      tester,
      _billing(pausedAt: '2026-11-01T12:00:00Z', next: _iso(past)),
    );

    // La fecha vieja no se precarga: hay que elegirla.
    expect(find.text('Elige la fecha del próximo cobro'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ya canceló el sistema viejo');
    await tester.pump();
    expect(_submit(tester, 'Reanudar cobro').onPressed, isNull);
  });

  testWidgets('reanudar: con fecha futura devuelve la fecha', (tester) async {
    final future = DateTime.now().add(const Duration(days: 15));
    final day = DateTime(future.year, future.month, future.day);
    final closed = await _open(
      tester,
      _billing(pausedAt: '2026-11-01T12:00:00Z', next: _iso(day)),
    );

    await tester.enterText(find.byType(TextField), 'ya canceló el sistema viejo');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Reanudar cobro'));
    await tester.pumpAndSettle();

    expect(closed.result?.reason, 'ya canceló el sistema viejo');
    expect(closed.result?.nextBillingDate, day);
  });
}
