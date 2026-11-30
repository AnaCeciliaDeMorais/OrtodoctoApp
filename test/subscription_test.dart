import 'package:flutter_test/flutter_test.dart';
import 'package:ortodoctor/features/billing/billing_repository.dart';

void main() {
  test('preço: primeira clínica + clínicas a mais', () {
    expect(Prices.of(false, 1), 129);
    expect(Prices.of(false, 3), 129 + 2 * 79);
    expect(Prices.of(true, 0), 1290);
    expect(Prices.of(true, 2), 1290 + 790);
  });

  test('lê a situação da assinatura', () {
    final s = SubscriptionInfo.fromMap({
      'access': true,
      'status': 'trial',
      'trial_ends_at': DateTime.now().toUtc().add(const Duration(days: 3, hours: 2)).toIso8601String(),
      'paid_until': null,
      'companies': 2,
      'has_subscription': false,
    });
    expect(s.isTrial, isTrue);
    expect(s.trialDaysLeft, 4);
    expect(s.statusLabel, 'Teste grátis');
    expect(s.companies, 2);

    final blocked = SubscriptionInfo.fromMap({'staff': true, 'access': false});
    expect(blocked.access, isFalse);
    expect(blocked.staff, isTrue);
  });
}
