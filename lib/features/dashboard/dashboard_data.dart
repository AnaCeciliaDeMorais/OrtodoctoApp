import '../reports/reports_repository.dart';

/// Números de uma empresa (ou da soma das empresas) em um mês.
class MonthPoint {
  MonthPoint(this.month);
  final DateTime month;
  double totalIn = 0;
  double totalOut = 0;

  /// Agendamentos do mês por situação (scheduled, confirmed, done, missed, canceled).
  final Map<String, int> appointments = {};

  /// Lucro = entradas − saídas do caixa no mês.
  double get profit => totalIn - totalOut;
  int get done => appointments['done'] ?? 0;
  int get missed => appointments['missed'] ?? 0;
  int count(String status) => appointments[status] ?? 0;

  void add(MonthPoint o) {
    totalIn += o.totalIn;
    totalOut += o.totalOut;
    o.appointments.forEach((k, v) => appointments[k] = (appointments[k] ?? 0) + v);
  }
}

/// Totais de um período (vários meses).
class PeriodTotals {
  PeriodTotals(Iterable<MonthPoint> points) {
    for (final p in points) {
      totalIn += p.totalIn;
      totalOut += p.totalOut;
      done += p.done;
      missed += p.missed;
    }
  }
  double totalIn = 0;
  double totalOut = 0;
  int done = 0;
  int missed = 0;
  double get profit => totalIn - totalOut;

  /// Faltas sobre (atendidos + faltas); null se não houve nenhum dos dois.
  double? get missedRate => done + missed == 0 ? null : missed / (done + missed);

  /// Entradas por atendimento realizado; null se não houve atendimento.
  double? get perAppointment => done == 0 ? null : totalIn / done;
}

/// Dados do dashboard: meses do período × empresas.
class DashboardData {
  DashboardData(this.months, this.byCompany);

  final List<DateTime> months;

  /// Nome da empresa -> um ponto por mês, na ordem de [months].
  final Map<String, List<MonthPoint>> byCompany;

  List<String> get companies => byCompany.keys.toList();

  /// Soma de todas as empresas, mês a mês.
  late final List<MonthPoint> combined = [
    for (var i = 0; i < months.length; i++) _sumAt(i),
  ];

  MonthPoint _sumAt(int i) {
    final p = MonthPoint(months[i]);
    for (final l in byCompany.values) {
      p.add(l[i]);
    }
    return p;
  }

  PeriodTotals totalsOf(String company) => PeriodTotals(byCompany[company]!);
  late final PeriodTotals totals = PeriodTotals(combined);

  /// Monta a partir das linhas dos relatórios.
  /// [companyNames] garante que empresas sem movimento também apareçam.
  /// [appointmentsByMonth] tem uma lista para cada mês de [months] (mesma ordem).
  factory DashboardData.build({
    required List<DateTime> months,
    required List<String> companyNames,
    required List<RevenueRow> revenue,
    required List<List<AppointmentsRow>> appointmentsByMonth,
  }) {
    final map = <String, List<MonthPoint>>{};
    List<MonthPoint> of(String c) => map.putIfAbsent(c, () => [for (final m in months) MonthPoint(m)]);
    for (final c in companyNames) {
      of(c);
    }
    for (final r in revenue) {
      final i = months.indexWhere((m) => m.year == r.month.year && m.month == r.month.month);
      if (i < 0) continue;
      final p = of(r.companyName)[i];
      p.totalIn += r.totalIn;
      p.totalOut += r.totalOut;
    }
    for (var i = 0; i < months.length && i < appointmentsByMonth.length; i++) {
      for (final a in appointmentsByMonth[i]) {
        final p = of(a.companyName)[i];
        p.appointments[a.status] = (p.appointments[a.status] ?? 0) + a.total;
      }
    }
    return DashboardData(months, map);
  }
}

/// Meses (dia 1) de [first] até [last], inclusive.
List<DateTime> monthsBetween(DateTime first, DateTime last) {
  final out = <DateTime>[];
  var m = DateTime(first.year, first.month);
  final end = DateTime(last.year, last.month);
  while (!m.isAfter(end)) {
    out.add(m);
    m = DateTime(m.year, m.month + 1);
  }
  return out;
}

/// Valor curto para eixos: "R$ 950", "R$ 12 mil", "R$ 1,5 mi".
String compactMoney(double v) {
  final neg = v < 0;
  final a = v.abs();
  String num1(double x) {
    final s = x.toStringAsFixed(x >= 10 || x == x.roundToDouble() ? 0 : 1);
    return s.replaceAll('.', ',');
  }

  final s = a >= 1e6
      ? '${num1(a / 1e6)} mi'
      : a >= 1e3
          ? '${num1(a / 1e3)} mil'
          : a.toStringAsFixed(0);
  return '${neg ? '-' : ''}R\$ $s';
}

/// Passo "redondo" (1, 2, 2,5, 5 × 10^n) para dividir [range] em ~[ticks] partes.
double niceStep(double range, {int ticks = 4}) {
  if (range <= 0) return 1;
  final raw = range / ticks;
  var mag = 1.0;
  while (mag * 10 <= raw) {
    mag *= 10;
  }
  while (mag > raw) {
    mag /= 10;
  }
  for (final m in [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (m * mag >= raw) return m * mag;
  }
  return 10 * mag;
}
