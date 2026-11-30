import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../core/widgets/common.dart';
import '../../shared/models/models.dart';
import '../home/company_switcher.dart';
import 'labels_repository.dart';

/// Chefe e funcionários: adicionam, renomeiam, reordenam e excluem as etiquetas
/// de agendamento da empresa em uso (Consulta, Avaliação, Retorno...).
class LabelsPage extends StatefulWidget {
  const LabelsPage({super.key});

  @override
  State<LabelsPage> createState() => _LabelsPageState();
}

class _LabelsPageState extends State<LabelsPage> {
  final _repo = LabelsRepository();
  final _loader = GlobalKey<AsyncLoaderState<List<AppointmentLabel>>>();

  /// Última lista carregada (usada pelo botão "Nova etiqueta").
  List<AppointmentLabel> _labels = const [];

  Future<List<AppointmentLabel>> _load(String companyId) async {
    final list = await _repo.list(companyId);
    _labels = list;
    return list;
  }

  /// Nome digitado (ou null se cancelou). Avisa se já existir outra igual.
  Future<String?> _askName(List<AppointmentLabel> all, {AppointmentLabel? editing}) async {
    final ctrl = TextEditingController(text: editing?.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) {
        void submit() => Navigator.pop(ctx, ctrl.text.trim());
        return AlertDialog(
          title: Text(editing == null ? 'Nova etiqueta' : 'Renomear etiqueta'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nome da etiqueta'),
                onSubmitted: (_) => submit(),
              ),
              if (editing != null) const Text('Os agendamentos com esta etiqueta passam a mostrar o nome novo.'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(onPressed: submit, child: const Text('Salvar')),
          ],
        );
      },
    );
    if (name == null || !mounted) return null;
    if (name.isEmpty) {
      showSnack(context, 'Informe o nome da etiqueta.', error: true);
      return null;
    }
    final dup = all.any((l) => l.id != editing?.id && l.name.toLowerCase() == name.toLowerCase());
    if (dup) {
      showSnack(context, 'Já existe a etiqueta "$name".', error: true);
      return null;
    }
    return name;
  }

  Future<void> _add(Company company, List<AppointmentLabel> all) async {
    final name = await _askName(all);
    if (name == null || !mounted) return;
    final pos = all.isEmpty ? 0 : all.map((l) => l.position).reduce((a, b) => a > b ? a : b) + 1;
    if (await runGuarded(context, () => _repo.add(company.id, name, pos), success: 'Etiqueta adicionada.')) {
      _loader.currentState?.reload();
    }
  }

  Future<void> _rename(AppointmentLabel label, List<AppointmentLabel> all) async {
    final name = await _askName(all, editing: label);
    if (name == null || name == label.name || !mounted) return;
    if (await runGuarded(context, () => _repo.rename(label.id, name), success: 'Etiqueta renomeada.')) {
      _loader.currentState?.reload();
    }
  }

  Future<void> _delete(AppointmentLabel label) async {
    final ok = await confirm(
      context,
      'Excluir etiqueta',
      'A etiqueta "${label.name}" deixa de aparecer nos novos agendamentos. '
          'Os agendamentos que já a usam continuam com ela.',
      ok: 'Excluir',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (await runGuarded(context, () => _repo.delete(label.id), success: 'Etiqueta excluída.')) {
      _loader.currentState?.reload();
    }
  }

  Future<void> _move(List<AppointmentLabel> labels, int from, int to) async {
    final ordered = [...labels];
    ordered.insert(to, ordered.removeAt(from));
    if (await runGuarded(context, () => _repo.reorder(ordered))) {
      _loader.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return RequireCompany(
      title: 'Etiquetas de agendamento',
      child: Builder(
        builder: (context) {
          final company = SessionScope.of(context).current!;
          return Scaffold(
            appBar: AppBar(title: const CompanyTitle('Etiquetas de agendamento')),
            floatingActionButton: FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('Nova etiqueta'),
              onPressed: () => _add(company, _labels),
            ),
            body: ContentWidth(
              child: AsyncLoader<List<AppointmentLabel>>(
                key: _loader,
                reloadKey: company.id,
                load: () => _load(company.id),
                builder: (context, labels, reload) => labels.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 60),
                          EmptyState(
                            icon: Icons.label_outline,
                            message: 'Nenhuma etiqueta cadastrada.\nToque em "Nova etiqueta" para criar.',
                          ),
                        ],
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.only(bottom: 96),
                        header: const Padding(
                          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Text('Arraste para mudar a ordem em que aparecem no agendamento.'),
                        ),
                        buildDefaultDragHandles: false,
                        itemCount: labels.length,
                        onReorderItem: (from, to) => _move(labels, from, to),
                        itemBuilder: (context, i) {
                          final l = labels[i];
                          return ListTile(
                            key: ValueKey(l.id),
                            leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator)),
                            title: Text(l.name),
                            onTap: () => _rename(l, labels),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Renomear',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => _rename(l, labels),
                                ),
                                IconButton(
                                  tooltip: 'Excluir',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => _delete(l),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}
