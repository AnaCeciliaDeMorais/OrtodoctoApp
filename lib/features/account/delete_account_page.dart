import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../core/functions.dart';
import '../../core/widgets/common.dart';

/// Excluir a própria conta (exigência do Google Play e da App Store).
/// Quem apaga de verdade é a Edge Function admin-users (delete_my_account).
class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key});

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  final _confirm = TextEditingController();
  bool _deleting = false;

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  bool get _typed => _confirm.text.trim().toUpperCase() == 'EXCLUIR';

  Future<void> _delete() async {
    final session = SessionScope.read(context);
    final sure = await confirm(
      context,
      'Excluir conta de vez?',
      'Isso não pode ser desfeito.',
      ok: 'Excluir',
      danger: true,
    );
    if (!sure || !mounted) return;
    setState(() => _deleting = true);
    final ok = await runGuarded(context, () async {
      await callFunction('admin-users', {'action': 'delete_my_account', 'confirm': 'EXCLUIR'});
    });
    if (!mounted) return;
    if (!ok) {
      setState(() => _deleting = false);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).popUntil((r) => r.isFirst);
    await session.signOut();
    messenger.showSnackBar(const SnackBar(content: Text('Sua conta foi excluída.')));
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final List<String> what;
    if (session.isOwner) {
      what = [
        'Seu login e seus dados pessoais.',
        'TODAS as suas empresas e tudo o que está nelas: pacientes, agenda, cobranças, caixa, produtos, dúvidas e arquivos.',
        'Os logins dos seus funcionários e dos pacientes que só são atendidos nas suas empresas.',
        'A assinatura do app é cancelada.',
      ];
    } else if (session.isStaff) {
      what = [
        'Seu login e seus dados pessoais (nome, e-mail e telefone).',
        'Os lançamentos de caixa que você fez continuam com a clínica, sem o seu nome, porque ela precisa guardar o histórico financeiro.',
      ];
    } else {
      what = [
        'Seu login no app e seu acesso às suas informações.',
        'Sua ficha, consultas e pagamentos continuam com a clínica, que é a responsável pelo seu prontuário e precisa guardá-lo por lei. Para apagar a ficha, fale com a clínica.',
      ];
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Excluir minha conta')),
      body: ContentWidth(
        maxWidth: 560,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Icon(Icons.warning_amber_rounded, size: 48, color: scheme.error),
          const SizedBox(height: 12),
          Text('O que acontece ao excluir', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final w in what)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  '),
                Expanded(child: Text(w)),
              ]),
            ),
          const SizedBox(height: 8),
          const Text('A exclusão é imediata e não pode ser desfeita.'),
          const SizedBox(height: 20),
          TextField(
            controller: _confirm,
            enabled: !_deleting,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Digite EXCLUIR para confirmar',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
            onPressed: _typed && !_deleting ? _delete : null,
            icon: _deleting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.delete_forever_outlined),
            label: Text(_deleting ? 'Excluindo...' : 'Excluir minha conta'),
          ),
        ]),
      ),
    );
  }
}

/// Linha "Excluir minha conta" para as telas de perfil.
class DeleteAccountTile extends StatelessWidget {
  const DeleteAccountTile({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.delete_forever_outlined, color: color),
      title: Text('Excluir minha conta', style: TextStyle(color: color)),
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => const DeleteAccountPage())),
    );
  }
}
