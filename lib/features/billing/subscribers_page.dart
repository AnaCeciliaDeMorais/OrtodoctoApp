import 'package:flutter/material.dart';

import '../../core/formatters.dart' as f;
import '../../core/widgets/common.dart';
import 'billing_repository.dart';

/// Painel da dona da Multi Enterprises: todos os gestores, situação da assinatura e
/// liberação manual (cortesia ou até uma data).
class SubscribersPage extends StatefulWidget {
  const SubscribersPage({super.key});

  @override
  State<SubscribersPage> createState() => _SubscribersPageState();
}

class _SubscribersPageState extends State<SubscribersPage> {
  final _repo = BillingRepository();
  late Future<List<SubscriberRow>> _future;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _future = _repo.listAll();
  }

  void _reload() => setState(() => _future = _repo.listAll());

  static String _statusLabel(SubscriberRow r) => switch (r.status) {
        'trial' => r.access ? 'Teste grátis' : 'Teste encerrado',
        'active' => r.access ? 'Ativa' : 'Vencida',
        'overdue' => r.access ? 'Pagamento pendente' : 'Vencida',
        'canceled' => r.access ? 'Cancelada (ainda com acesso)' : 'Cancelada',
        'free' => 'Cortesia',
        _ => r.status,
      };

  bool _matches(SubscriberRow r) => switch (_filter) {
        'paying' => r.status == 'active' && r.access,
        'trial' => r.status == 'trial' && r.access,
        'blocked' => !r.access,
        _ => true,
      };

  Future<void> _actions(SubscriberRow r) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(r.name), subtitle: Text(r.email)),
          if (r.status != 'free')
            ListTile(
              leading: const Icon(Icons.card_giftcard_outlined),
              title: const Text('Liberar por cortesia'),
              subtitle: const Text('Nunca bloqueia e não cobra'),
              onTap: () => Navigator.pop(ctx, 'free'),
            )
          else
            ListTile(
              leading: const Icon(Icons.undo),
              title: const Text('Tirar cortesia'),
              subtitle: const Text('Volta a depender do pagamento'),
              onTap: () => Navigator.pop(ctx, 'unfree'),
            ),
          ListTile(
            leading: const Icon(Icons.event_available_outlined),
            title: const Text('Liberar até uma data'),
            subtitle: const Text('Ex.: pagamento recebido por fora'),
            onTap: () => Navigator.pop(ctx, 'until'),
          ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;

    switch (choice) {
      case 'free':
        final note = await _askNote();
        if (!mounted || note == null) return;
        await runGuarded(context, () => _repo.setAccess(r.ownerId, free: true, note: note),
            success: 'Acesso liberado por cortesia.');
      case 'unfree':
        await runGuarded(context, () => _repo.setAccess(r.ownerId, free: false),
            success: 'Cortesia retirada.');
      case 'until':
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: r.paidUntil != null && r.paidUntil!.isAfter(now)
              ? r.paidUntil!
              : DateTime(now.year, now.month + 1, now.day),
          firstDate: now.subtract(const Duration(days: 365)),
          lastDate: DateTime(now.year + 3),
        );
        if (!mounted || picked == null) return;
        await runGuarded(context, () => _repo.setAccess(r.ownerId, free: false, until: picked),
            success: 'Acesso liberado até ${f.date(picked)}.');
    }
    _reload();
  }

  Future<String?> _askNote() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Liberar por cortesia'),
        content: TextField(
          controller: c,
          decoration: const InputDecoration(labelText: 'Motivo (opcional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Liberar')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Empresas assinantes'),
        actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh))],
      ),
      body: FutureBuilder<List<SubscriberRow>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _reload);
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final rows = all.where(_matches).toList();
          final paying = all.where((r) => r.status == 'active' && r.access).toList();
          final monthly = paying.fold<double>(
              0, (sum, r) => sum + ((r.cycle == 'yearly' ? (r.value ?? 0) / 12 : r.value) ?? 0));

          return ListView(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Wrap(spacing: 12, runSpacing: 8, children: [
                _Stat('Gestores', '${all.length}'),
                _Stat('Pagando', '${paying.length}'),
                _Stat('Em teste', '${all.where((r) => r.status == 'trial' && r.access).length}'),
                _Stat('Bloqueados', '${all.where((r) => !r.access).length}'),
                _Stat('Receita mensal', f.money(monthly)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(spacing: 8, children: [
                for (final e in const {
                  'all': 'Todos',
                  'paying': 'Pagando',
                  'trial': 'Em teste',
                  'blocked': 'Bloqueados',
                }.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _filter == e.key,
                    onSelected: (_) => setState(() => _filter = e.key),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              const EmptyState(icon: Icons.business_outlined, message: 'Nenhum gestor aqui.'),
            for (final r in rows)
              ListTile(
                leading: Icon(
                  r.access ? Icons.check_circle_outline : Icons.block,
                  color: r.access
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                title: Text(r.name.isEmpty ? r.email : r.name),
                subtitle: Text([
                  r.email,
                  '${r.companies} empresa(s) · ${_statusLabel(r)}',
                  if (r.accessUntil != null) 'Acesso até ${f.date(r.accessUntil)}',
                  if (r.value != null)
                    '${f.money(r.value)} ${r.cycle == 'yearly' ? 'por ano' : 'por mês'}',
                  if (r.note != null && r.note!.isNotEmpty) r.note!,
                ].join('\n')),
                isThreeLine: true,
                trailing: const Icon(Icons.more_vert),
                onTap: () => _actions(r),
              ),
          ]);
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: theme.textTheme.labelMedium),
          Text(value, style: theme.textTheme.titleMedium),
        ]),
      ),
    );
  }
}
