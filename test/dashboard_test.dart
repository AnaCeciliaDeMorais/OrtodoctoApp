import 'package:flutter_test/flutter_test.dart';
import 'package:ortodoctor/features/dashboard/dashboard_data.dart';
import 'package:ortodoctor/features/reports/reports_repository.dart';

void main() {
  final months = monthsBetween(DateTime(2026, 10), DateTime(2026, 12, 15));

  test('monthsBetween inclui o primeiro e o último mês', () {
    expect(months, [DateTime(2026, 10), DateTime(2026, 11), DateTime(2026, 12)]);
    expect(monthsBetween(DateTime(2026, 11), DateTime(2027, 2)).length, 4);
  });

  test('monta lucro e atendimentos por empresa e somados', () {
    final d = DashboardData.build(
      months: months,
      companyNames: ['Centro', 'Norte', 'Sem movimento'],
      revenue: [
        RevenueRow('Centro', DateTime(2026, 10), 1000, 300, 700),
        RevenueRow('Norte', DateTime(2026, 10), 500, 800, -300),
        RevenueRow('Centro', DateTime(2026, 12), 200, 0, 200),
        RevenueRow('Centro', DateTime(2025, 1), 999, 0, 999), // fora do período
      ],
      appointmentsByMonth: [
        [AppointmentsRow('Centro', 'done', 4), AppointmentsRow('Norte', 'done', 2), AppointmentsRow('Norte', 'missed', 2)],
        [],
        [AppointmentsRow('Centro', 'canceled', 1)],
      ],
    );
    expect(d.companies, ['Centro', 'Norte', 'Sem movimento']);
    expect(d.byCompany['Norte']![0].profit, -300);
    expect(d.combined[0].profit, 400);
    expect(d.combined[0].done, 6);
    expect(d.combined[2].count('canceled'), 1);
    expect(d.totals.profit, 600);
    expect(d.totals.done, 6);
    expect(d.totals.missedRate, 0.25);
    expect(d.totals.perAppointment, 1700 / 6);
    expect(d.totalsOf('Sem movimento').profit, 0);
    expect(d.totalsOf('Sem movimento').perAppointment, isNull);
  });

  test('compactMoney e niceStep', () {
    expect(compactMoney(950), r'R$ 950');
    expect(compactMoney(1500), r'R$ 1,5 mil');
    expect(compactMoney(12000), r'R$ 12 mil');
    expect(compactMoney(-2500000), r'-R$ 2,5 mi');
    expect(niceStep(1000), 250);
    expect(niceStep(7), 2);
    expect(niceStep(0), 1);
  });
}
