import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/session.dart';
import '../../core/errors.dart';
import '../../core/formatters.dart' as f;
import '../../core/widgets/common.dart';
import 'billing_repository.dart';

/// Pagamento só na versão web. Os apps das lojas (Apple e Google) não podem
/// mostrar preço nem botão de pagamento fora do sistema de compras deles.
const bool billingUiAvailable = kIsWeb;

Future<void> _openInvoice(BuildContext context, String? url) async {
  if (url == null || url.isEmpty) {
    showSnack(context, 'A fatura ainda está sendo gerada. Tente de novo em instantes.');
    return;
  }
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

/// Assinatura do gestor: situação, plano, CPF/CNPJ e link de pagamento.
class SubscriptionPage extends StatelessWidget {
  const SubscriptionPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Assinatura')),
      body: const SubscriptionPanel(),
    );
  }
}

/// Tela no lugar do app quando a assinatura não está em dia.
class SubscriptionBlockedPage extends StatelessWidget {
  const SubscriptionBlockedPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ownerCanPay = session.isOwner && billingUiAvailable;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Assinatura'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh),
            onPressed: () => runGuarded(context, () => session.refreshSubscription()),
          ),
          TextButton(onPressed: session.signOut, child: const Text('Sair')),
          const SizedBox(width: 8),
        ],
      ),
      body: ownerCanPay
          ? const SubscriptionPanel(blocked: true)
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.lock_clock_outlined, size: 56, color: scheme.primary),
                  const SizedBox(height: 16),
                  Text('Assinatura não está em dia',
                      style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    session.isOwner
                        ? 'O acesso da equipe está pausado até a assinatura ser regularizada. '
                            'Depois disso, toque em Atualizar.'
                        : 'O acesso da equipe está pausado. Fale com o gestor da clínica.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('Atualizar'),
                    onPressed: () => runGuarded(context, () => session.refreshSubscription()),
                  ),
                ]),
              ),
            ),
    );
  }
}

class SubscriptionPanel extends StatefulWidget {
  const SubscriptionPanel({super.key, this.blocked = false});
  final bool blocked;

  @override
  State<SubscriptionPanel> createState() => _SubscriptionPanelState();
}

class _SubscriptionPanelState extends State<SubscriptionPanel> {
  final _repo = BillingRepository();
  final _doc = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _yearly = false;
  bool _busy = false;
  bool _filled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = SessionScope.of(context).subscription;
    if (!_filled && s != null) {
      _filled = true;
      _doc.text = s.cpfCnpj ?? '';
      _yearly = s.isYearly;
    }
  }

  @override
  void dispose() {
    _doc.dispose();
    super.dispose();
  }

  Future<void> _refresh() => SessionScope.read(context).refreshSubscription();

  Future<void> _checkout() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final url = await _repo.checkout(yearly: _yearly, cpfCnpj: _doc.text);
      await _refresh();
      if (mounted) await _openInvoice(context, url);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final ok = await confirm(
      context,
      'Cancelar assinatura?',
      'Não haverá novas cobranças. O acesso continua até o fim do período já pago.',
      ok: 'Cancelar assinatura',
      danger: true,
    );
    if (!ok || !mounted) return;
    await runGuarded(context, () async {
      await _repo.cancel();
      await _refresh();
    }, success: 'Assinatura cancelada.');
  }

  String? _validateDoc(String? v) {
    final d = f.onlyDigits(v);
    if (d.length != 11 && d.length != 14) return 'Informe CPF (11 dígitos) ou CNPJ (14 dígitos)';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final s = session.subscription;
    final theme = Theme.of(context);
    if (s == null) {
      return ErrorView(error: 'Não foi possível carregar a assinatura.', onRetry: _refresh);
    }
    final companies = s.companies < 1 ? 1 : s.companies;
    final monthly = Prices.of(false, companies);
    final yearly = Prices.of(true, companies);
    final active = s.hasSubscription && s.status != 'canceled';

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ContentWidth(
        maxWidth: 560,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (widget.blocked)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'O acesso da sua equipe está pausado. Assine ou pague a fatura em aberto para '
                  'liberar o app. Seus pacientes continuam com acesso aos dados deles.',
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Situação', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(s.statusLabel, style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                if (s.isTrial && s.access)
                  Text('Faltam ${s.trialDaysLeft} dia(s) de teste grátis '
                      '(até ${f.date(s.trialEndsAt)}).'),
                if (s.paidUntil != null) Text('Pago até ${f.date(s.paidUntil)}.'),
                if (s.value != null && active)
                  Text('Plano ${s.isYearly ? 'anual' : 'mensal'}: ${f.money(s.value)}'
                      '${s.isYearly ? ' por ano' : ' por mês'}.'),
                Text('$companies clínica(s) cadastrada(s).'),
              ]),
            ),
          ),
          if (!s.isFree && billingUiAvailable) ...[
            const SizedBox(height: 16),
            if (active && s.invoiceUrl != null)
              FilledButton.icon(
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Abrir fatura em aberto'),
                onPressed: () => _openInvoice(context, s.invoiceUrl),
              ),
            if (!active) ...[
              Text('Escolha o plano', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text('Mensal · ${f.money(monthly)}')),
                  ButtonSegment(value: true, label: Text('Anual · ${f.money(yearly)}')),
                ],
                selected: {_yearly},
                onSelectionChanged: (v) => setState(() => _yearly = v.first),
              ),
              const SizedBox(height: 8),
              Text(
                'R\$ ${f.moneyInput(Prices.monthly)} por mês pela primeira clínica e '
                'R\$ ${f.moneyInput(Prices.monthlyExtra)} por clínica a mais. '
                'No plano anual você paga 10 meses e usa 12. '
                'Funcionários e pacientes ilimitados.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Form(
                key: _form,
                child: TextFormField(
                  controller: _doc,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'CPF ou CNPJ para a cobrança',
                  ),
                  validator: _validateDoc,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.lock_outline),
                label: Text(_busy ? 'Gerando fatura...' : 'Assinar e pagar'),
                onPressed: _busy ? null : _checkout,
              ),
              const SizedBox(height: 8),
              Text(
                s.isTrial && s.access
                    ? 'A primeira cobrança vence no fim do teste grátis. Você paga por Pix, boleto '
                        'ou cartão na página da fatura.'
                    : 'Você paga por Pix, boleto ou cartão na página da fatura. O acesso é liberado '
                        'assim que o pagamento for confirmado.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (active) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: _cancel, child: const Text('Cancelar assinatura')),
            ],
          ],
          if (!billingUiAvailable && !s.isFree) ...[
            const SizedBox(height: 16),
            Text(
              'A assinatura é gerenciada na versão web da Multi Enterprises.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ]),
      ),
    );
  }
}

/// Faixa no topo da área do gestor (só na web) durante o teste ou com pagamento pendente.
class SubscriptionBanner extends StatelessWidget {
  const SubscriptionBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final s = session.subscription;
    if (!billingUiAvailable || !session.isOwner || s == null || !s.access) {
      return const SizedBox.shrink();
    }
    final String text;
    if (s.isTrial && !s.hasSubscription) {
      text = 'Teste grátis: faltam ${s.trialDaysLeft} dia(s).';
    } else if (s.status == 'overdue') {
      text = 'Há uma fatura da assinatura em aberto.';
    } else {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            Expanded(child: Text(text, style: TextStyle(color: scheme.onSecondaryContainer))),
            TextButton(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const SubscriptionPage())),
              child: Text(s.status == 'overdue' ? 'Pagar' : 'Assinar'),
            ),
          ]),
        ),
      ),
    );
  }
}
