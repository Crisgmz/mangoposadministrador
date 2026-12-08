// Pausa del cobro automático en la matriz de cobros (0055).
//
// Lo que protege: la matriz filtra "listos para cobro" con autoChargeReady.
// Un negocio pausado (cliente que todavía paga en el sistema anterior) no
// puede salir ahí, y el tooltip dice por qué.

import 'package:flutter_test/flutter_test.dart';
import 'package:mangopos_administrador/domain/models/billing_matrix.dart';

Map<String, dynamic> _row() => {
  'business_id': 'b1',
  'business_name': 'Negocio',
  'domain': 'negocio',
  'environment': 'production',
  'business_status': 'active',
  'membership_id': 'm1',
  'is_billing_anchor': true,
  'billing_status': 'active',
  'plan_code': 'pro',
  'next_billing_date': '2026-12-20',
  'current_attempt_number': 0,
  'cards_count': 1,
  'card': {'status': 'verified'},
  'months': <dynamic>[],
};

void main() {
  test('sin pausa: listo para cobro', () {
    final r = BillingMatrixRow.fromJson(_row());

    expect(r.autoChargePaused, isFalse);
    expect(r.autoChargeReady, isTrue);
  });

  test('pausado: no listo y lo dice', () {
    final r = BillingMatrixRow.fromJson({
      ..._row(),
      'auto_charge_paused_at': '2026-12-07T14:00:00Z',
    });

    expect(r.autoChargePaused, isTrue);
    expect(r.autoChargeReady, isFalse);
    expect(r.autoChargeBlockers, ['Cobro automático pausado']);
  });
}
