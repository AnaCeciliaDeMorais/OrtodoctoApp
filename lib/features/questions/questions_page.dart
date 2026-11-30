import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../core/formatters.dart' as f;
import '../../core/supabase.dart';
import '../../core/widgets/common.dart';
import '../../shared/models/models.dart';
import '../home/company_switcher.dart';

class QuestionsRepository {
  Future<List<Question>> list({String? companyId}) async {
    var q = sb.from('questions').select('*, patients(full_name), companies(name)');
    if (companyId != null) q = q.eq('company_id', companyId);
    final rows = await q.order('created_at', ascending: false).limit(300);
    final items = rows.map(Question.fromMap).toList();
    // Conversa com mensagem mais recente primeiro.
    items.sort((a, b) => b.lastActivity.compareTo(a.lastActivity));
    return items;
  }

  Future<Question?> get(String id) async {
    final row = await sb
        .from('questions')
        .select('*, patients(full_name), companies(name)')
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : Question.fromMap(row);
  }

  Future<List<QuestionMessage>> messages(String questionId) async {
    final rows = await sb
        .from('question_messages')
        .select('*, profiles(full_name)')
        .eq('question_id', questionId)
        .order('created_at', ascending: true);
    return rows.map(QuestionMessage.fromMap).toList();
  }

  Future<void> ask(Patient patient, String message) => sb.from('questions').insert({
        'company_id': patient.companyId,
        'patient_id': patient.id,
        'message': message,
      });

  Future<void> send(String questionId, String body) =>
      sb.rpc('send_question_message', params: {'p_question_id': questionId, 'p_body': body});

  Future<void> setClosed(String questionId, bool closed) =>
      sb.rpc('set_question_closed', params: {'p_question_id': questionId, 'p_closed': closed});

  Future<void> delete(String id) => sb.from('questions').delete().eq('id', id);
}

/// Situação da dúvida, do ponto de vista de quem está olhando.
({String label, Color color, IconData icon}) questionStatus(Question q, {required bool manager}) {
  if (q.closed) {
    return (label: 'Finalizada', color: Colors.blueGrey.shade600, icon: Icons.check_circle_outline);
  }
  if (q.waitingPatient) {
    return manager
        ? (label: 'Respondida', color: Colors.green.shade700, icon: Icons.mark_chat_read_outlined)
        : (label: 'Empresa respondeu', color: Colors.green.shade700, icon: Icons.mark_chat_unread_outlined);
  }
  return manager
      ? (label: 'Aguardando resposta', color: Colors.orange.shade800, icon: Icons.schedule)
      : (label: 'Aguardando a empresa', color: Colors.orange.shade800, icon: Icons.schedule);
}

enum _Filter { open, waiting, closed, all }

/// Dúvidas (RF.16): o paciente pergunta e a conversa continua até a empresa
/// finalizar. Tocar numa dúvida abre a conversa.
class QuestionsPage extends StatefulWidget {
  const QuestionsPage({super.key});

  @override
  State<QuestionsPage> createState() => _QuestionsPageState();
}

class _QuestionsPageState extends State<QuestionsPage> {
  final _repo = QuestionsRepository();
  final _loader = GlobalKey<AsyncLoaderState<List<Question>>>();
  _Filter _filter = _Filter.open;

  Future<void> _ask(Patient patient) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nova dúvida'),
        content: TextField(
          controller: controller,
          maxLines: 5,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Escreva a sua pergunta para a empresa'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Enviar')),
        ],
      ),
    );
    if (text == null || text.isEmpty || !mounted) return;
    if (await runGuarded(context, () => _repo.ask(patient, text), success: 'Pergunta enviada.')) {
      _loader.currentState?.reload();
    }
  }

  Future<void> _open(Question q) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuestionChatPage(question: q)));
    _loader.currentState?.reload();
  }

  List<Question> _apply(List<Question> all) => switch (_filter) {
        _Filter.open => all.where((q) => !q.closed).toList(),
        _Filter.waiting => all.where((q) => !q.closed && !q.waitingPatient).toList(),
        _Filter.closed => all.where((q) => q.closed).toList(),
        _Filter.all => all,
      };

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final manager = session.isManager;
    final myPatient = session.myPatientInCurrent;
    return RequireCompany(
      title: 'Dúvidas',
      child: Scaffold(
        appBar: AppBar(title: CompanyTitle(manager ? 'Dúvidas dos clientes' : 'Tirar dúvidas')),
        floatingActionButton: !manager && myPatient != null
            ? FloatingActionButton.extended(
                onPressed: () => _ask(myPatient),
                icon: const Icon(Icons.add_comment_outlined),
                label: const Text('Perguntar'),
              )
            : null,
        body: ContentWidth(
          child: Column(children: [
            if (manager)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Wrap(spacing: 8, children: [
                  for (final (filter, label) in const [
                    (_Filter.open, 'Abertas'),
                    (_Filter.waiting, 'Sem resposta'),
                    (_Filter.closed, 'Finalizadas'),
                    (_Filter.all, 'Todas'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _filter == filter,
                      onSelected: (_) => setState(() => _filter = filter),
                    ),
                ]),
              ),
            Expanded(
              child: AsyncLoader<List<Question>>(
                key: _loader,
                load: () => _repo.list(companyId: session.current?.id),
                builder: (context, all, reload) {
                  final items = manager ? _apply(all) : all;
                  if (items.isEmpty) {
                    return ListView(children: [
                      const SizedBox(height: 60),
                      EmptyState(
                        icon: Icons.forum_outlined,
                        message: manager
                            ? (_filter == _Filter.closed ? 'Nenhuma dúvida finalizada.' : 'Nenhuma dúvida aqui.')
                            : 'Envie sua dúvida e a empresa responde aqui.',
                      ),
                    ]);
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                    itemCount: items.length,
                    itemBuilder: (context, i) => _QuestionCard(
                      question: items[i],
                      manager: manager,
                      onTap: () => _open(items[i]),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.question, required this.manager, required this.onTap});
  final Question question;
  final bool manager;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final q = question;
    final status = questionStatus(q, manager: manager);
    // Destaque quando a vez de responder é de quem está olhando.
    final myTurn = !q.closed && (manager ? !q.waitingPatient : q.waitingPatient);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(manager ? (q.patientName ?? '') : 'Sua dúvida',
                        style: TextStyle(fontWeight: myTurn ? FontWeight.w800 : FontWeight.bold)),
                  ),
                  Text(f.dateTime(q.lastActivity), style: Theme.of(context).textTheme.bodySmall),
                ]),
                const SizedBox(height: 4),
                Text(q.message, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 8),
                StatusChip(status.label, status.color),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

/// Conversa de uma dúvida: mensagens do paciente e da empresa, campo para
/// responder e, para a empresa, finalizar ou reabrir.
class QuestionChatPage extends StatefulWidget {
  const QuestionChatPage({super.key, required this.question});
  final Question question;

  @override
  State<QuestionChatPage> createState() => _QuestionChatPageState();
}

class _QuestionChatPageState extends State<QuestionChatPage> {
  final _repo = QuestionsRepository();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late Question _q = widget.question;
  List<QuestionMessage>? _messages;
  Object? _error;
  bool _sending = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load(scrollToEnd: true);
    // Busca mensagens novas enquanto a conversa está aberta.
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool scrollToEnd = false}) async {
    try {
      final results = await Future.wait([_repo.get(_q.id), _repo.messages(_q.id)]);
      if (!mounted) return;
      final before = _messages?.length;
      setState(() {
        _q = (results[0] as Question?) ?? _q;
        _messages = results[1] as List<QuestionMessage>;
        _error = null;
      });
      if (scrollToEnd || before != _messages!.length) _scrollToEnd();
    } catch (e) {
      if (mounted && _messages == null) setState(() => _error = e);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final ok = await runGuarded(context, () => _repo.send(_q.id, text));
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _input.clear();
      await _load(scrollToEnd: true);
    }
  }

  Future<void> _toggleClosed() async {
    final closing = !_q.closed;
    if (closing &&
        !await confirm(context, 'Finalizar dúvida',
            'O paciente verá a dúvida como finalizada e não poderá mais escrever nela. Você pode reabrir depois.',
            ok: 'Finalizar')) {
      return;
    }
    if (!mounted) return;
    if (await runGuarded(context, () => _repo.setClosed(_q.id, closing),
        success: closing ? 'Dúvida finalizada.' : 'Dúvida reaberta.')) {
      await _load();
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Apagar pergunta', 'Apagar esta pergunta?', ok: 'Apagar', danger: true)) return;
    if (!mounted) return;
    if (await runGuarded(context, () => _repo.delete(_q.id), success: 'Pergunta apagada.') && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = SessionScope.of(context).isManager;
    final status = questionStatus(_q, manager: manager);
    final canDelete = !manager && !_q.answered && _q.authorId == currentUserId;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(manager ? (_q.patientName ?? 'Dúvida') : 'Sua dúvida'),
          Text(status.label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: status.color)),
        ]),
        actions: [
          if (manager)
            TextButton.icon(
              onPressed: _messages == null ? null : _toggleClosed,
              icon: Icon(_q.closed ? Icons.replay : Icons.check_circle_outline),
              label: Text(_q.closed ? 'Reabrir' : 'Finalizar'),
            ),
          if (canDelete)
            IconButton(tooltip: 'Apagar pergunta', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: ContentWidth(
        child: Column(children: [
          Expanded(child: _body(manager)),
          if (_q.closed) _closedBanner(manager) else _composer(manager),
        ]),
      ),
    );
  }

  Widget _body(bool manager) {
    if (_error != null) {
      return ErrorView(error: _error!, onRetry: () {
        setState(() => _error = null);
        _load(scrollToEnd: true);
      });
    }
    final messages = _messages;
    if (messages == null) return const Center(child: CircularProgressIndicator());
    final bubbles = <Widget>[
      _Bubble(
        text: _q.message,
        time: _q.createdAt,
        author: manager ? (_q.patientName ?? 'Paciente') : 'Você',
        mine: !manager,
      ),
      for (final m in messages)
        _Bubble(
          text: m.body,
          time: m.createdAt,
          author: m.fromClinic
              ? (manager ? (m.authorName ?? 'Empresa') : 'Empresa')
              : (manager ? (_q.patientName ?? 'Paciente') : 'Você'),
          mine: m.fromClinic == manager,
        ),
      if (!_q.closed && !_q.waitingPatient && !manager)
        const _Note('A empresa ainda não respondeu. Você será respondido aqui.'),
    ];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        children: bubbles,
      ),
    );
  }

  Widget _composer(bool manager) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 5,
              maxLength: 4000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: manager ? 'Responder ao paciente' : 'Escreva para a empresa',
                counterText: '',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Enviar',
            onPressed: _sending ? null : _send,
            icon: _sending
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
          ),
        ]),
      ),
    );
  }

  Widget _closedBanner(bool manager) {
    final scheme = Theme.of(context).colorScheme;
    final when = _q.closedAt == null ? '' : ' em ${f.dateTime(_q.closedAt!)}';
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        color: scheme.surfaceContainerHighest,
        child: Text(
          manager
              ? 'Dúvida finalizada$when. Toque em Reabrir para continuar a conversa.'
              : 'A empresa finalizou esta dúvida$when. Se precisar, envie uma nova pergunta.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.time, required this.author, required this.mine});
  final String text;
  final DateTime time;
  final String author;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = mine ? scheme.primaryContainer : scheme.surfaceContainerHighest;
    final fg = mine ? scheme.onPrimaryContainer : scheme.onSurface;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(mine ? 14 : 4),
              bottomRight: Radius.circular(mine ? 4 : 14),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(author, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            SelectableText(text, style: TextStyle(color: fg)),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: Text(f.dateTime(time),
                  style: TextStyle(color: fg.withValues(alpha: 0.7), fontSize: 11)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(text,
            textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
      );
}
