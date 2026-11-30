import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/session.dart';
import '../../core/formatters.dart' as f;
import '../../core/widgets/common.dart';
import '../../shared/models/models.dart';
import 'bar_chart.dart';
import 'dashboard_data.dart';
import 'dashboard_repository.dart';

enum _Period { last6, last12, thisYear }

/// Cores das empresas no modo "separadas" (boas no tema claro e no escuro).
const companyColors = [
  Color(0xFF1E88E5),
  Color(0xFFF4511E),
  Color(0xFF8E24AA),
  Color(0xFF00897B),
  Color(0xFFD81B60),
  Color(0xFF6D4C41),
  Color(0xFF3949AB),
  Color(0xFF7CB342),
];

final _monthShort = DateFormat('MMM/yy', 'pt_BR');
String monthLabel(DateTime m) => _monthShort.format(m).replaceAll('.', '');

/// Dashboard do chefe: gráficos de lucro e de atendimentos, por empresa,
/// de todas juntas ou comparando as empresas lado a lado.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final _repo = DashboardRepository();
  String? _companyId;
  bool _separate = false;
  _Period _period = _Period.last6;
  int? _selected;

  static const _inColor = Color(0xFF2E7D32);
  static const _outColor = Color(0xFFC62828);

  List<DateTime> get _months {
    final now = DateTime.now();
    final last = DateTime(now.year, now.month);
    return switch (_period) {
      _Period.last6 => monthsBetween(DateTime(now.year, now.month - 5), last),
      _Period.last12 => monthsBetween(DateTime(now.year, now.month - 11), last),
      _Period.thisYear => monthsBetween(DateTime(now.year), last),
    };
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final companies = session.companies;
    final names = _companyId == null
        ? [for (final c in companies) c.name]
        : [for (final c in companies.where((c) => c.id == _companyId)) c.name];
    final canSeparate = _companyId == null && companies.length > 1;
    final months = _months;

    return Scaffold(
      appBar: AppBar(title: const Text('Dashboard')),
      body: ContentWidth(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: DropdownButtonFormField<String?>(
              initialValue: _companyId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Empresa'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Todas as empresas')),
                for (final c in companies) DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _companyId = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              if (canSeparate) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Juntas')),
                    ButtonSegment(value: true, label: Text('Separadas')),
                  ],
                  selected: {_separate},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _separate = s.first),
                ),
                const SizedBox(width: 12),
              ],
              for (final p in _Period.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(switch (p) {
                      _Period.last6 => 'Últimos 6 meses',
                      _Period.last12 => 'Últimos 12 meses',
                      _Period.thisYear => 'Este ano',
                    }),
                    selected: _period == p,
                    onSelected: (_) => setState(() {
                      _period = p;
                      _selected = null;
                    }),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: AsyncLoader<DashboardData>(
              reloadKey: '$_companyId|$_period|${names.join(',')}',
              load: () => _repo.load(companyId: _companyId, companyNames: names, months: months),
              builder: (context, data, _) => _content(context, data, canSeparate && _separate),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _content(BuildContext context, DashboardData d, bool separate) {
    final scheme = Theme.of(context).colorScheme;
    final t = d.totals;
    final sel = (_selected ?? d.months.length - 1).clamp(0, d.months.length - 1);
    final companies = d.companies;
    Color colorOf(String c) => companyColors[companies.indexOf(c) % companyColors.length];
    void select(int i) => setState(() => _selected = i);
    final wide = MediaQuery.sizeOf(context).width > 700;

    // Gráfico de lucro.
    final profitGroups = [
      for (var i = 0; i < d.months.length; i++)
        ChartGroup(monthLabel(d.months[i]), [
          if (separate)
            for (final c in companies) ChartBar.single(d.byCompany[c]![i].profit, colorOf(c))
          else
            ChartBar.single(d.combined[i].profit, d.combined[i].profit < 0 ? _outColor : _inColor),
        ]),
    ];

    // Entradas x saídas (só juntas).
    final inOutGroups = [
      for (final p in d.combined)
        ChartGroup(monthLabel(p.month), [
          ChartBar.single(p.totalIn, _inColor),
          ChartBar.single(p.totalOut, _outColor),
        ]),
    ];

    // Atendimentos: juntas = empilhado por situação; separadas = atendidos por empresa.
    const stacked = [
      AppointmentStatus.done,
      AppointmentStatus.missed,
      AppointmentStatus.confirmed,
      AppointmentStatus.scheduled,
      AppointmentStatus.canceled,
    ];
    final apptGroups = [
      for (var i = 0; i < d.months.length; i++)
        ChartGroup(monthLabel(d.months[i]), [
          if (separate)
            for (final c in companies) ChartBar.single(d.byCompany[c]![i].done.toDouble(), colorOf(c))
          else
            ChartBar([
              for (final s in stacked) ChartSegment(d.combined[i].count(s.name).toDouble(), s.color),
            ]),
        ]),
    ];

    final selMonth = f.monthYear(d.months[sel]);
    final selPoint = d.combined[sel];

    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: GridView.count(
          crossAxisCount: wide ? 3 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 2.2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            SummaryTile(
                label: 'Lucro no período', value: f.money(t.profit), color: t.profit < 0 ? scheme.error : _inColor),
            SummaryTile(label: 'Entradas', value: f.money(t.totalIn)),
            SummaryTile(label: 'Saídas', value: f.money(t.totalOut)),
            SummaryTile(label: 'Atendimentos realizados', value: '${t.done}'),
            SummaryTile(
                label: 'Faltas',
                value: t.missedRate == null ? '0' : '${t.missed} (${(t.missedRate! * 100).round()}%)'),
            SummaryTile(
                label: 'Entrada por atendimento',
                value: t.perAppointment == null ? '—' : f.money(t.perAppointment)),
          ],
        ),
      ),

      SectionTitle(separate ? 'Lucro por mês, por empresa' : 'Lucro por mês'),
      _chartCard(context, [
        BarChart(groups: profitGroups, formatY: compactMoney, selected: sel, onSelect: select),
        if (separate) ChartLegend([for (final c in companies) (c, colorOf(c))]),
        _detail(context, selMonth, [
          if (separate)
            for (final c in companies) (c, f.money(d.byCompany[c]![sel].profit), colorOf(c))
          else ...[
            ('Entradas', f.money(selPoint.totalIn), _inColor),
            ('Saídas', f.money(selPoint.totalOut), _outColor),
            ('Lucro', f.money(selPoint.profit), selPoint.profit < 0 ? _outColor : _inColor),
          ],
        ]),
      ]),

      if (!separate) ...[
        const SectionTitle('Entradas e saídas'),
        _chartCard(context, [
          BarChart(groups: inOutGroups, formatY: compactMoney, selected: sel, onSelect: select),
          const ChartLegend([('Entradas', _inColor), ('Saídas', _outColor)]),
        ]),
      ],

      SectionTitle(separate ? 'Atendimentos realizados por empresa' : 'Atendimentos por mês'),
      _chartCard(context, [
        BarChart(groups: apptGroups, formatY: (v) => v.toStringAsFixed(0), selected: sel, onSelect: select),
        if (separate)
          ChartLegend([for (final c in companies) (c, colorOf(c))])
        else
          ChartLegend([for (final s in stacked) (s.label, s.color)]),
        _detail(context, selMonth, [
          if (separate)
            for (final c in companies) (c, '${d.byCompany[c]![sel].done} atendidos', colorOf(c))
          else
            for (final s in stacked) (s.label, '${selPoint.count(s.name)}', s.color),
        ]),
      ]),

      if (separate) ...[
        const SectionTitle('Comparativo no período'),
        for (final c in companies) _companyTile(context, d, c, colorOf(c)),
      ],

      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          'Lucro = entradas − saídas do caixa. Toque em um mês do gráfico para ver os valores. '
          'Para listas detalhadas, use Relatórios.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    ]);
  }

  Widget _chartCard(BuildContext context, List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, w) in children.indexed) ...[
                if (i > 0) const SizedBox(height: 12),
                if (i > 0) Padding(padding: const EdgeInsets.only(left: 8), child: w) else w,
              ],
            ]),
          ),
        ),
      );

  Widget _detail(BuildContext context, String title, List<(String, String, Color)> rows) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: t.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      for (final (label, value, color) in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Container(
                width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: t.bodyMedium, overflow: TextOverflow.ellipsis)),
            Text(value, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          ]),
        ),
    ]);
  }

  Widget _companyTile(BuildContext context, DashboardData d, String c, Color color) {
    final ct = d.totalsOf(c);
    final best = d.companies.fold<double>(0, (a, x) {
      final p = d.totalsOf(x).profit;
      return p > a ? p : a;
    });
    return ListTile(
      leading: CircleAvatar(radius: 8, backgroundColor: color),
      title: Text(c),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: best <= 0 || ct.profit <= 0 ? 0 : ct.profit / best,
          color: color,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(height: 4),
        Text('Entradas ${f.money(ct.totalIn)} · Saídas ${f.money(ct.totalOut)} · ${ct.done} atendidos'),
      ]),
      trailing: Text(f.money(ct.profit),
          style: TextStyle(fontWeight: FontWeight.bold, color: ct.profit < 0 ? Theme.of(context).colorScheme.error : null)),
    );
  }
}
