import '../../core/formatters.dart';
import '../../core/supabase.dart';
import '../reports/reports_repository.dart';
import 'dashboard_data.dart';

/// Busca os dados do dashboard usando as mesmas funções dos Relatórios
/// (report_revenue_by_month e report_appointments). Só o chefe tem acesso.
class DashboardRepository {
  Future<DashboardData> load({
    String? companyId,
    required List<String> companyNames,
    required List<DateTime> months,
  }) async {
    final from = months.first;
    final to = DateTime(months.last.year, months.last.month + 1, 0);
    List<Map<String, dynamic>> rows(dynamic v) => (v as List).cast<Map<String, dynamic>>();

    final results = await Future.wait([
      sb.rpc('report_revenue_by_month', params: {'p_company': companyId, 'p_from': isoDate(from), 'p_to': isoDate(to)}),
      for (final m in months)
        sb.rpc('report_appointments', params: {
          'p_company': companyId,
          'p_from': isoDate(m),
          'p_to': isoDate(DateTime(m.year, m.month + 1, 0)),
        }),
    ]);

    final revenue = [
      for (final m in rows(results.first))
        RevenueRow(
          m['company_name'] as String,
          DateTime.parse(m['month'] as String),
          (m['total_in'] as num? ?? 0).toDouble(),
          (m['total_out'] as num? ?? 0).toDouble(),
          (m['balance'] as num? ?? 0).toDouble(),
        ),
    ];
    final appointments = [
      for (final r in results.skip(1))
        [
          for (final m in rows(r))
            AppointmentsRow(m['company_name'] as String, m['status'] as String, (m['total'] as num? ?? 0).toInt()),
        ],
    ];
    return DashboardData.build(
      months: months,
      companyNames: companyNames,
      revenue: revenue,
      appointmentsByMonth: appointments,
    );
  }
}
