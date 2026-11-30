import 'package:flutter/material.dart';

import '../../core/formatters.dart' as f;
import '../../core/validators.dart';
import '../../core/widgets/common.dart';
import '../../shared/models/models.dart';
import 'notices_repository.dart';

/// Formulário para criar ou editar um aviso para o cliente.
class NoticeSheet extends StatefulWidget {
  const NoticeSheet({super.key, required this.patient, this.notice});
  final Patient patient;
  final ClientNotice? notice;

  @override
  State<NoticeSheet> createState() => _NoticeSheetState();
}

class _NoticeSheetState extends State<NoticeSheet> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.notice?.title ?? '');
  late final _note = TextEditingController(text: widget.notice?.note ?? '');
  late DateTime _date = widget.notice?.noticeDate ?? f.dayOnly(DateTime.now());
  bool _saving = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final today = f.dayOnly(DateTime.now());
    final ok = await runGuarded(
      context,
      () => NoticesRepository().save(
        widget.notice?.id,
        ClientNotice(
          id: widget.notice?.id ?? '',
          companyId: widget.patient.companyId,
          patientId: widget.patient.id,
          title: _title.text,
          noticeDate: _date,
          note: _note.text,
        ),
      ),
      success: _date.isAfter(today)
          ? 'Aviso salvo. O cliente vê no app a partir de ${f.date(_date)}.'
          : 'Aviso salvo. O cliente já vê no app.',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: FormSheet(
          title: widget.notice == null ? 'Novo aviso' : 'Editar aviso',
          saving: _saving,
          onSave: _save,
          children: [
            TextFormField(
              controller: _title,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nome do aviso', hintText: 'Ex.: Hora do retorno periódico'),
              validator: Validators.required,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text('Data do aviso: ${f.date(_date)}'),
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (d != null) setState(() => _date = d);
              },
            ),
            TextFormField(
              controller: _note,
              maxLength: 1000,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Observação (opcional)',
                hintText: 'Ex.: Fale com a empresa para agendar seu atendimento.',
                alignLabelWithHint: true,
              ),
            ),
            Text(
              widget.patient.hasAccess
                  ? 'O cliente vê o aviso no Início do app a partir da data escolhida, por ${ClientNotice.visibleDays} dias.'
                  : 'O cliente ainda não tem acesso ao app. Crie o acesso na aba Dados para ele ver os avisos.',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      );
}

/// Aba "Avisos" da ficha do cliente.
class NoticesTab extends StatelessWidget {
  const NoticesTab({super.key, required this.patient, required this.notices, required this.onChanged});
  final Patient patient;
  final List<ClientNotice> notices;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    Future<void> open([ClientNotice? n]) async {
      final saved = await showFormSheet<bool>(context, (_) => NoticeSheet(patient: patient, notice: n));
      if (saved == true) onChanged();
    }

    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new-notice',
        onPressed: open,
        icon: const Icon(Icons.add_alert_outlined),
        label: const Text('Novo aviso'),
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 96), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Avisos que o cliente vê no Início do app na data escolhida. '
            'O app ainda não envia notificação com o app fechado.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (notices.isEmpty)
          const EmptyState(icon: Icons.notifications_none, message: 'Nenhum aviso criado.')
        else
          for (final n in notices) ...[
            ListTile(
              leading: Icon(
                n.isScheduled ? Icons.schedule_send_outlined : Icons.notifications_active_outlined,
                color: n.isScheduled ? scheme.primary : null,
              ),
              title: Text(n.title),
              subtitle: Text([
                n.isScheduled
                    ? 'Agendado para ${f.date(n.noticeDate)}'
                    : n.isVisibleNow
                        ? 'Visível desde ${f.date(n.noticeDate)}'
                        : 'Mostrado em ${f.date(n.noticeDate)}',
                if (n.note != null) n.note!,
              ].join('\n')),
              isThreeLine: n.note != null,
              onTap: () => open(n),
              trailing: IconButton(
                tooltip: 'Excluir',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final ok = await confirm(context, 'Excluir aviso', 'Excluir "${n.title}"? O cliente deixa de ver.',
                      ok: 'Excluir', danger: true);
                  if (!ok || !context.mounted) return;
                  if (await runGuarded(context, () => NoticesRepository().delete(n.id), success: 'Aviso excluído.')) {
                    onChanged();
                  }
                },
              ),
            ),
            const Divider(height: 1),
          ],
      ]),
    );
  }
}
